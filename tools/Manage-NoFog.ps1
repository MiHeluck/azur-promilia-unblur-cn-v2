# 蓝色星原国服反虚化（自动更新版）菜单、安装目录定位与操作日志。
param(
    [ValidateSet('Menu', 'Apply', 'Restore', 'Verify', 'Scan')][string]$Action = 'Menu',
    [ValidateSet('', 'cn')][string]$Region = 'cn',
    [string]$Hint = ''
)
$ErrorActionPreference = 'Stop'
try {
    [Console]::InputEncoding = New-Object Text.UTF8Encoding($false)
    [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
    $OutputEncoding = [Console]::OutputEncoding
} catch {}

. (Join-Path $PSScriptRoot 'NoFog-Common.ps1')
. (Join-Path $PSScriptRoot 'Locate-Installations.ps1')

$pathsFile = Join-Path $PSScriptRoot '安装路径.json'
$definitions = @(
    [pscustomobject]@{ Id = 'cn_game'; Region = 'cn'; Label = '国服（AzurPromilia）' }
)
$script:LastActionExitCode = 0

function Read-SavedPaths {
    $map = @{}
    if ([IO.File]::Exists($pathsFile)) {
        try {
            $obj = Get-Content -LiteralPath $pathsFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($obj -and $obj.PSObject.Properties['cn_game'] -and $obj.cn_game) { $map['cn_game'] = [string]$obj.cn_game }
        } catch {}
    }
    return $map
}

function Resolve-HintTarget([string]$Requested) {
    $root = [IO.Path]::GetFullPath($Requested.Trim().Trim('"')).TrimEnd('\')
    $leaf = [IO.Path]::GetFileName($root)
    if ($leaf -eq 'AzurPromilia_Data') {
        $root = Split-Path $root -Parent
    }
    foreach ($cand in @($root, (Join-Path $root 'AzurPromilia_Game'), (Join-Path $root 'AzurPromilia\AzurPromilia_Game'))) {
        if (Test-InstallRoot 'cn_game' $cand) {
            return [pscustomobject]@{ Region = 'cn'; Path = [IO.Path]::GetFullPath($cand).TrimEnd('\') }
        }
    }
    throw '指定目录不是国服游戏安装目录（需包含国服 AzurPromilia.exe、AzurPromilia_Data 及国服清单文件）。'
}

function Resolve-MenuLocations([string]$HintPath) {
    $configured = Read-SavedPaths
    $locations = Find-InstallLocations $definitions $configured
    if ($HintPath) {
        try {
            $hintTarget = Resolve-HintTarget $HintPath
            $locations['cn_game'] = [pscustomobject]@{
                Id         = 'cn_game'
                Label      = '国服（AzurPromilia）'
                State      = 'found'
                Path       = $hintTarget.Path
                Candidates = @($hintTarget.Path)
                Problem    = $null
                Configured = $true
            }
        } catch {
            Write-Host ('拖入目录未能识别：' + $_.Exception.Message) -ForegroundColor Yellow
        }
    }
    return $locations
}

function Select-RegionAndPath([string]$RequestedHint, [hashtable]$CachedLocations = $null) {
    if ($RequestedHint) {
        return (Resolve-HintTarget $RequestedHint)
    }

    $locations = if ($CachedLocations) { $CachedLocations } else { Find-InstallLocations $definitions (Read-SavedPaths) }
    $ready = New-Object 'System.Collections.Generic.List[object]'
    $loc = $locations['cn_game']
    if ($loc) {
        if ($loc.State -eq 'found') {
            $ready.Add([pscustomobject]@{ Region = 'cn'; Label = '国服（AzurPromilia）'; Path = $loc.Path })
        } elseif ($loc.State -eq 'ambiguous') {
            foreach ($cand in $loc.Candidates) {
                $ready.Add([pscustomobject]@{ Region = 'cn'; Label = '国服（AzurPromilia）'; Path = $cand })
            }
        }
    }

    if ($ready.Count -eq 1) {
        return [pscustomobject]@{ Region = 'cn'; Path = $ready[0].Path }
    }
    if ($ready.Count -gt 1) {
        Write-Host '检测到多个国服游戏安装目录：' -ForegroundColor Cyan
        for ($i = 0; $i -lt $ready.Count; $i++) {
            Write-Host ("  {0}. {1}" -f ($i + 1), $ready[$i].Path)
        }
        $answer = Read-Host '请选择目录编号'
        [int]$index = 0
        if ([int]::TryParse($answer, [ref]$index) -and $index -ge 1 -and $index -le $ready.Count) {
            return [pscustomobject]@{ Region = 'cn'; Path = $ready[$index - 1].Path }
        }
        throw '目录编号无效。'
    }

    Write-Host '未自动找到国服游戏安装目录。' -ForegroundColor Yellow
    $entered = Read-Host '请输入国服游戏安装目录路径（或直接拖入窗口，直接回车取消）'
    if ([string]::IsNullOrWhiteSpace($entered)) { throw '已取消操作。' }
    return (Resolve-HintTarget $entered)
}

function Save-RegionInstallPath([hashtable]$CachedLocations = $null) {
    $requested = Read-Host '请输入或拖入国服（AzurPromilia_Game）游戏文件夹路径（直接回车取消）'
    if ([string]::IsNullOrWhiteSpace($requested)) {
        Write-Host '已取消修改目录。' -ForegroundColor Yellow
        return
    }
    $resolved = Resolve-HintTarget $requested
    $saved = Read-SavedPaths
    $saved['cn_game'] = $resolved.Path
    Write-NoFogJson $pathsFile $saved
    if ($CachedLocations) {
        $CachedLocations['cn_game'] = [pscustomobject]@{
            Id         = 'cn_game'
            Label      = '国服（AzurPromilia）'
            State      = 'found'
            Path       = $resolved.Path
            Candidates = @($resolved.Path)
            Problem    = $null
            Configured = $true
        }
    }
    Write-Host ("安装目录已保存（国服）：{0}" -f $resolved.Path) -ForegroundColor Green
}

function Invoke-LoggedAction([string]$RunAction, [string]$RunHint, [hashtable]$CachedLocations = $null) {
    $resolved = Select-RegionAndPath $RunHint $CachedLocations
    $selectedPath = $resolved.Path
    Write-Host ''
    Write-Host '--- 国服（AzurPromilia） ---' -ForegroundColor Cyan

    $logRoot = Join-Path $PSScriptRoot 'logs'
    [IO.Directory]::CreateDirectory($logRoot) | Out-Null
    $log = Join-Path $logRoot ((Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.log')
    $started = $false
    try {
        Start-Transcript -Path $log -Force | Out-Null
        $started = $true
        & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Apply-NoFog.ps1') -Action $RunAction -Region cn -Hint $selectedPath
        $script:LastActionExitCode = $LASTEXITCODE
    } finally {
        if ($started) { Stop-Transcript | Out-Null }
    }
}

function Show-HeaderAndMenu([hashtable]$Locations) {
    Write-Host '============================================================'
    Write-Host '  蓝色星原国服反虚化工具（自动适配更新）v2.0.0' -ForegroundColor Cyan
    Write-Host '  本工具开源免费，如付费购买请退款，严禁倒卖 ｜ QQ 群：1055713417' -ForegroundColor Yellow
    Write-Host '  操作前请先完全退出游戏和启动器（包含右下角托盘）；如无法登录请还原。' -ForegroundColor Red
    Write-Host '============================================================'
    $loc = $Locations['cn_game']
    if ($loc -and $loc.State -eq 'found') {
        Write-Host ("  游戏目录：{0}" -f $loc.Path) -ForegroundColor Green
    } elseif ($loc -and $loc.State -eq 'ambiguous') {
        Write-Host '  游戏目录：找到多个国服目录，操作时会让您选择' -ForegroundColor Yellow
    } else {
        Write-Host '  游戏目录：未自动找到（可输入 4 手动设置）' -ForegroundColor DarkGray
    }
    Write-Host ''
    Write-Host '  1. 安装 / 更新反虚化'
    Write-Host '  2. 还原游戏原版'
    Write-Host '  3. 检查当前状态'
    Write-Host '  4. 设置国服游戏目录'
    Write-Host ''
    Write-Host '  M. 刷新页面   Q. 退出'
    Write-Host ''
}

try {
    if ($Action -ne 'Menu') {
        Invoke-LoggedAction $Action $Hint
        exit $script:LastActionExitCode
    }

    Write-Host '正在查找国服游戏安装位置……' -ForegroundColor DarkGray
    $menuLocations = Resolve-MenuLocations $Hint
    Show-HeaderAndMenu $menuLocations

    while ($true) {
        Write-Host ''
        $rawChoice = Read-Host '请输入选项并按回车（1~4 操作，M 刷新菜单，Q 退出）'
        if ($null -eq $rawChoice) { break }
        $choice = ([string]$rawChoice).Trim().ToUpperInvariant()
        if ($choice -eq 'Q') { break }
        if ($choice -eq 'M') { exit 42 }
        if ([string]::IsNullOrWhiteSpace($choice)) { continue }

        try {
            switch ($choice) {
                '1' { Invoke-LoggedAction 'Apply'   '' $menuLocations }
                '2' { Invoke-LoggedAction 'Restore' '' $menuLocations }
                '3' { Invoke-LoggedAction 'Verify'  '' $menuLocations }
                '4' { Save-RegionInstallPath $menuLocations }
                default { Write-Host '无效选项，请输入 1~4、M 或 Q。' -ForegroundColor Yellow }
            }
        } catch {
            Write-Host $_.Exception.Message -ForegroundColor Red
            $script:LastActionExitCode = 1
        }
    }
    exit $script:LastActionExitCode
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
