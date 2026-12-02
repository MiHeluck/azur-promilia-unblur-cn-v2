# 只读自动查找蓝色星原国服（AzurPromilia）游戏安装目录（完整支持中文路径与自定义文件夹名，按国服清单精准区分非国服客户端）。
if (-not (Get-Command Assert-NoReparse -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot 'NoFog-Common.ps1')
}

function Test-InstallRoot([string]$Id, [string]$Path, [switch]$StrictAuto) {
    if ([string]::IsNullOrWhiteSpace($Path) -or -not [IO.Path]::IsPathRooted($Path)) { return $false }
    Assert-NoReparse $Path
    if ($Id -eq 'cn_game') {
        $dataDir = Join-Path $Path 'AzurPromilia_Data'
        if (-not ([IO.File]::Exists((Join-Path $Path 'AzurPromilia.exe')) -and [IO.Directory]::Exists($dataDir))) {
            return $false
        }
        return (Test-HasCNManifest $dataDir)
    }
    return $false
}

function Add-UniqueRoot([System.Collections.Generic.List[string]]$List, [System.Collections.Generic.HashSet[string]]$Seen, [string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return }
    try {
        $p = [IO.Path]::GetFullPath($Path.Trim().Trim('"'))
        if ($p.StartsWith('\\')) { return }
        if ([IO.Directory]::Exists($p) -and $Seen.Add($p)) {
            $List.Add($p)
        }
    } catch {}
}

function Get-InstallSearchRoots {
    $roots = New-Object 'System.Collections.Generic.List[string]'
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)

    $skipSystemDirs = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($s in @('Windows', 'ProgramData', '$Recycle.Bin', 'System Volume Information', 'Recovery', 'PerfLogs', 'MSOCache', 'Config.Msi', 'Intel', 'AMD', 'NVIDIA', 'Users')) {
        [void]$skipSystemDirs.Add($s)
    }

    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        if ($drive.IsReady -and $drive.DriveType -eq [IO.DriveType]::Fixed) {
            $driveRoot = $drive.RootDirectory.FullName
            Add-UniqueRoot $roots $seen $driveRoot
            # 扫描各盘一级子目录（完整支持中文/日文/自定义游戏目录名，如 D:\游戏\、E:\蓝色星原\）
            foreach ($sub in @(Get-ChildItem -LiteralPath $driveRoot -Directory -ErrorAction SilentlyContinue)) {
                try {
                    if ($sub.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    if ($skipSystemDirs.Contains($sub.Name)) { continue }
                    Add-UniqueRoot $roots $seen $sub.FullName
                    # 若一级目录名含游戏/星原/下载等常见关键词，再多探一层中文子目录（如 D:\游戏\蓝色星原\AzurPromilia\AzurPromilia_Game）
                    if ($sub.Name -match '游戏|遊戲|星原|二游|网游|手游|下载|下載|Game|Yostar|Azur|Promilia|AZUPRO') {
                        foreach ($sub2 in @(Get-ChildItem -LiteralPath $sub.FullName -Directory -ErrorAction SilentlyContinue)) {
                            try {
                                if ($sub2.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                                Add-UniqueRoot $roots $seen $sub2.FullName
                            } catch {}
                        }
                    }
                } catch {}
            }
        }
    }
    foreach ($p in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA)) {
        if ($p -and [IO.Directory]::Exists($p)) {
            Add-UniqueRoot $roots $seen $p
            Add-UniqueRoot $roots $seen (Join-Path $p 'Programs')
        }
    }
    foreach ($name in @('AzurPromilia', 'launcher')) {
        foreach ($proc in @([Diagnostics.Process]::GetProcessesByName($name))) {
            try {
                $image = Get-ProcessImagePathSafe $proc
                if ($image) {
                    $dir = Split-Path $image -Parent
                    Add-UniqueRoot $roots $seen $dir
                    $parent = Split-Path $dir -Parent
                    Add-UniqueRoot $roots $seen $parent
                }
            } catch {} finally { $proc.Dispose() }
        }
    }
    foreach ($key in @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
    )) {
        if (-not (Test-Path -LiteralPath $key)) { continue }
        foreach ($item in @(Get-ChildItem -LiteralPath $key -ErrorAction SilentlyContinue)) {
            try {
                $record = Get-ItemProperty -LiteralPath $item.PSPath -ErrorAction Stop
                if ($record.DisplayName -match 'Azur.?Promilia|AZUPRO|蓝色星原|藍色星原|アズールプロミリア') {
                    if ($record.InstallLocation) { Add-UniqueRoot $roots $seen $record.InstallLocation }
                    if ($record.DisplayIcon -match '^"?([^",]+?\.exe)') {
                        Add-UniqueRoot $roots $seen (Split-Path $Matches[1] -Parent)
                    }
                }
            } catch {}
        }
    }

    $shortcutDirs = @(
        [Environment]::GetFolderPath('Desktop'),
        [Environment]::GetFolderPath('CommonDesktopDirectory'),
        [Environment]::GetFolderPath('Programs'),
        [Environment]::GetFolderPath('CommonPrograms')
    )
    $pattern = 'Azur.?Promilia|AZUPRO|蓝色星原|藍色星原|アズールプロミリア|YostarGames'
    $shell = $null
    try {
        $shell = New-Object -ComObject WScript.Shell
        foreach ($sd in $shortcutDirs) {
            if ([string]::IsNullOrWhiteSpace($sd) -or -not [IO.Directory]::Exists($sd)) { continue }
            foreach ($lnk in @(Get-ChildItem -LiteralPath $sd -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue)) {
                try {
                    if ($lnk.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                    $sc = $shell.CreateShortcut($lnk.FullName)
                    $target = $sc.TargetPath
                    if ([string]::IsNullOrWhiteSpace($target)) { continue }
                    if ($lnk.Name -match $pattern -or $target -match $pattern) {
                        $tDir = if ([IO.File]::Exists($target)) { Split-Path $target -Parent } else { $target }
                        Add-UniqueRoot $roots $seen $tDir
                        if ($tDir) { Add-UniqueRoot $roots $seen (Split-Path $tDir -Parent) }
                    }
                } catch {}
            }
        }
    } catch {} finally {
        if ($shell) {
            try { [Runtime.InteropServices.Marshal]::FinalReleaseComObject($shell) | Out-Null } catch {}
        }
    }

    return @($roots.ToArray())
}

function Get-RelativeCandidates($Definition) {
    if ($Definition.Id -eq 'cn_game') {
        return @(
            '',
            'AzurPromilia_Game',
            'AzurPromilia/AzurPromilia_Game',
            'Games/AzurPromilia/AzurPromilia_Game',
            'Game/AzurPromilia/AzurPromilia_Game',
            'Games/AzurPromilia_Game',
            'Game/AzurPromilia_Game'
        )
    }
    return @('')
}

function Find-InstallLocations($Definitions, [hashtable]$ConfiguredPaths, [string[]]$SearchRoots) {
    $effectivePaths = @{}
    foreach ($key in $ConfiguredPaths.Keys) { $effectivePaths[$key] = $ConfiguredPaths[$key] }
    $needSearch = @($Definitions | Where-Object { -not $effectivePaths.ContainsKey($_.Id) -or [string]::IsNullOrWhiteSpace($effectivePaths[$_.Id]) })
    if ($needSearch.Count -and -not $PSBoundParameters.ContainsKey('SearchRoots')) {
        $SearchRoots = @(Get-InstallSearchRoots)
    }
    $result = @{}
    foreach ($d in $Definitions) {
        $configured = if ($effectivePaths.ContainsKey($d.Id)) { $effectivePaths[$d.Id] } else { '' }
        $matchesFound = New-Object 'System.Collections.Generic.List[string]'
        $seenMatches = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        $problem = $null

        if (-not [string]::IsNullOrWhiteSpace($configured)) {
            try {
                $p = $configured.Trim().Trim('"')
                if (-not [IO.Path]::IsPathRooted($p)) { throw '请使用绝对路径。' }
                $p = [IO.Path]::GetFullPath($p).TrimEnd('\')
                if (-not (Test-InstallRoot $d.Id $p)) { throw '该目录不是有效的国服游戏目录（缺少国服 AzurPromilia.exe 或国服清单文件）。' }
                if ($seenMatches.Add($p)) { $matchesFound.Add($p) }
            } catch {
                $problem = '已配置目录无效：' + $_.Exception.Message
            }
        } else {
            $relList = Get-RelativeCandidates $d
            foreach ($base in $SearchRoots) {
                foreach ($rel in $relList) {
                    try {
                        $p = if ($rel) { Join-Path $base ($rel -replace '/', '\') } else { $base }
                        if (-not [IO.Directory]::Exists($p)) { continue }
                        $p = [IO.Path]::GetFullPath($p).TrimEnd('\')
                        if ($seenMatches.Contains($p)) { continue }
                        if (-not (Test-InstallRoot $d.Id $p -StrictAuto)) { continue }
                        if ($seenMatches.Add($p)) { $matchesFound.Add($p) }
                    } catch {}
                }
            }
        }

        $found = @($matchesFound | Sort-Object)
        $path = ''
        $state = 'missing'
        if ($problem) { $state = 'invalid' }
        elseif ($found.Count -eq 1) { $state = 'found'; $path = $found[0] }
        elseif ($found.Count -gt 1) { $state = 'ambiguous'; $problem = '找到多个安装目录，请选择或在安装路径.json 中指定：' + ($found -join '；') }
        else { $problem = '未自动检测到安装目录。' }

        $result[$d.Id] = [pscustomobject]@{
            Id         = $d.Id
            Label      = $d.Label
            State      = $state
            Path       = $path
            Candidates = $found
            Problem    = $problem
            Configured = (-not [string]::IsNullOrWhiteSpace($configured))
        }
    }
    return $result
}
