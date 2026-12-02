# 蓝色星原国服反虚化自动更新版公共辅助函数（路径安全、区服校验、进程拦截、引擎调用与着色输出）。
$ErrorActionPreference = 'Stop'

function Get-NoFogRegionConfig([string]$RegionKey = 'cn') {
    if ($RegionKey -ne 'cn') {
        throw "本工具仅支持国服（cn），不支持区服标识：$RegionKey"
    }
    return [pscustomobject]@{
        Key                  = 'cn'
        Id                   = 'cn_game'
        Label                = '国服（AzurPromilia）'
        ExeName              = 'AzurPromilia.exe'
        DataDir              = 'AzurPromilia_Data'
        BackupDir            = '.nofog-auto-cn-backup'
        ProcessNames         = @('AzurPromilia')
        LauncherProcessNames = @('launcher')
    }
}

function Assert-NoReparse([string]$Path) {
    $current = [IO.Path]::GetFullPath($Path)
    if ($current.StartsWith('\\')) { throw '请使用本机磁盘路径。' }
    while ($current) {
        if ([IO.File]::Exists($current) -or [IO.Directory]::Exists($current)) {
            if (([IO.File]::GetAttributes($current) -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw "不支持链接路径：$current"
            }
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ($parent -eq $current) { break }
        $current = $parent
    }
}

function Resolve-SafeChild([string]$Root, [string]$Relative) {
    if (-not $Relative -or [IO.Path]::IsPathRooted($Relative) -or $Relative.Contains(':') -or
        @($Relative -split '[/\\]' | Where-Object { $_ -eq '..' }).Count) {
        throw "非法相对路径：$Relative"
    }
    $base = [IO.Path]::GetFullPath($Root).TrimEnd('\')
    $path = [IO.Path]::GetFullPath((Join-Path $base ($Relative -replace '/', '\')))
    if (-not $path.StartsWith($base + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw "路径超出目录：$Relative"
    }
    Assert-NoReparse $path
    return $path
}

function Write-NoFogJson([string]$Path, $Value) {
    Assert-NoReparse $Path
    [IO.Directory]::CreateDirectory((Split-Path $Path -Parent)) | Out-Null
    $temporary = $Path + '.tmp'
    if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    try {
        [IO.File]::WriteAllText($temporary, ($Value | ConvertTo-Json -Depth 20), (New-Object Text.UTF8Encoding($false)))
        if ([IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, [System.Management.Automation.Language.NullString]::Value) }
        else { [IO.File]::Move($temporary, $Path) }
    } finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Get-ProcessImagePathSafe([Diagnostics.Process]$Process) {
    try { return $Process.MainModule.FileName } catch { return $null }
}

function Assert-NoFogGameStopped($RegionConfig, [string]$GameRoot) {
    foreach ($name in @($RegionConfig.ProcessNames)) {
        if ([string]::IsNullOrWhiteSpace($name)) { continue }
        if (@(Get-Process -Name $name -ErrorAction SilentlyContinue).Count -gt 0) {
            throw "检测到进程正在运行（$name），请完全退出游戏与启动器（含右下角托盘后台）后再操作。"
        }
    }
    if ($RegionConfig.LauncherProcessNames -and @($RegionConfig.LauncherProcessNames).Count -gt 0) {
        $rootFull = [IO.Path]::GetFullPath($GameRoot).TrimEnd('\')
        $parentFull = Split-Path $rootFull -Parent
        foreach ($name in @($RegionConfig.LauncherProcessNames)) {
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            foreach ($proc in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
                try {
                    $img = Get-ProcessImagePathSafe $proc
                    if ($img) {
                        $imgFull = [IO.Path]::GetFullPath($img)
                        if ($imgFull.StartsWith($rootFull + '\', [StringComparison]::OrdinalIgnoreCase) -or
                            ($parentFull -and $imgFull.StartsWith($parentFull + '\', [StringComparison]::OrdinalIgnoreCase))) {
                            throw "检测到游戏启动器正在运行（$name），请完全退出启动器（含右下角托盘后台）后再操作。"
                        }
                    }
                } finally { $proc.Dispose() }
            }
        }
    }
}

function Test-HasCNManifest([string]$DataRoot) {
    foreach ($sub in @('.res\default_package\ManifestFiles', 'StreamingAssets\.res\default_package')) {
        $dir = Join-Path $DataRoot $sub
        if ([IO.Directory]::Exists($dir) -and [IO.Directory]::GetFiles($dir, '00_default_package_*.bytes').Length -gt 0) {
            return $true
        }
    }
    return $false
}

function Get-GameClientRegion([string]$GameRoot) {
    if ([string]::IsNullOrWhiteSpace($GameRoot) -or -not [IO.Directory]::Exists($GameRoot)) { return '' }
    if ([IO.File]::Exists((Join-Path $GameRoot 'AzurPromiliaJP.exe')) -and
        [IO.Directory]::Exists((Join-Path $GameRoot 'AzurPromiliaJP_Data'))) {
        return 'jp'
    }
    $dataDir = Join-Path $GameRoot 'AzurPromilia_Data'
    if ([IO.File]::Exists((Join-Path $GameRoot 'AzurPromilia.exe')) -and
        [IO.Directory]::Exists($dataDir)) {
        if (Test-HasCNManifest $dataDir) { return 'cn' }
        return 'other'
    }
    return ''
}

function Get-DetectedResourceVersion([string]$DataRoot) {
    try {
        $mDir = Resolve-SafeChild $DataRoot '.res/default_package/ManifestFiles'
        if (-not [IO.Directory]::Exists($mDir)) { return $null }
        $versions = @()
        foreach ($f in @(Get-ChildItem -LiteralPath $mDir -Filter '00_default_package_*.bytes' -ErrorAction SilentlyContinue)) {
            if ($f.Name -match '^00_default_package_(\d+)\.bytes$') {
                $versions += [long]$Matches[1]
            }
        }
        if ($versions.Count -gt 0) {
            return [string](($versions | Sort-Object -Descending | Select-Object -First 1))
        }
    } catch {}
    return $null
}

function Get-NoFogEngineCommand([string]$ToolsRoot) {
    $exePath = Join-Path $ToolsRoot 'engine\nofog-engine.exe'
    if ([IO.File]::Exists($exePath)) {
        return [pscustomobject]@{ Mode = 'exe'; FilePath = $exePath; BaseArgs = @() }
    }
    throw "未找到自动反虚化引擎程序（$exePath），请确认压缩包已完整解压且未被杀毒软件隔离。"
}

function Write-EngineLineColored([string]$Line) {
    if ($Line -match '^\[失败\]|^\[错误\]|^\[自动恢复\]|^\[严重提醒\]|^  \[文件缺失\]|^====') {
        Write-Host $Line -ForegroundColor Red
    } elseif ($Line -match '^\[完成\]|^\[放心\]|^  \[已开启\]|^\[结果\] 全部|^\[备份\] (已开启的 \d+ 项均有|当前游戏已是原版)') {
        Write-Host $Line -ForegroundColor Green
    } elseif ($Line -match '^\[提醒\]|^\[说明\]|^\[下一步\]|^  \[未开启\]|^  \[部分开启\]|^  \[需校准\]|^\[结果\] (已开启|已完全就绪|当前为游戏原版)|^\[备份\] (暂无|发现|已开启的 \d+ 项中有|当前已开启的)') {
        Write-Host $Line -ForegroundColor Yellow
    } elseif ($Line -match '^【|^正在|^检查完成') {
        Write-Host $Line -ForegroundColor Cyan
    } else {
        Write-Host $Line
    }
}

function Invoke-NoFogEngine([string]$ToolsRoot, [string]$Action, [string]$RegionKey, [string]$GameRoot) {
    $engine = Get-NoFogEngineCommand $ToolsRoot
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $engine.FilePath
    $argList = @($Action.ToLowerInvariant(), '--game-root', $GameRoot, '--region', $RegionKey)
    $escaped = foreach ($a in $argList) {
        if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a }
    }
    $psi.Arguments = ($escaped -join ' ')
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = New-Object Text.UTF8Encoding($false)
    $psi.StandardErrorEncoding = New-Object Text.UTF8Encoding($false)
    $psi.CreateNoWindow = $true
    $psi.EnvironmentVariables['PYTHONUTF8'] = '1'
    $psi.EnvironmentVariables['PYTHONIOENCODING'] = 'utf-8'

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    $null = $proc.Start()

    $stderrTask = $proc.StandardError.ReadToEndAsync()
    while (-not $proc.StandardOutput.EndOfStream) {
        $line = $proc.StandardOutput.ReadLine()
        if ($null -ne $line) {
            Write-EngineLineColored $line
        }
    }
    $proc.WaitForExit()
    $errText = $stderrTask.GetAwaiter().GetResult()
    if (-not [string]::IsNullOrWhiteSpace($errText)) {
        foreach ($el in ($errText -split "`r?`n")) {
            if (-not [string]::IsNullOrWhiteSpace($el)) {
                Write-Host $el -ForegroundColor Red
            }
        }
    }
    return $proc.ExitCode
}
