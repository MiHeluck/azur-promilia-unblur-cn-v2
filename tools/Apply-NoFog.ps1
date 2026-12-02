# 蓝色星原国服反虚化自动更新版执行入口（校验国服目录与进程后调用内置免安装引擎）。
param(
    [ValidateSet('Apply', 'Restore', 'Verify', 'Scan')][string]$Action = 'Verify',
    [ValidateSet('cn')][string]$Region = 'cn',
    [string]$Hint = ''
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false); $OutputEncoding = [Console]::OutputEncoding } catch {}
. (Join-Path $PSScriptRoot 'NoFog-Common.ps1')

try {
    $regionCfg = Get-NoFogRegionConfig 'cn'
    if ([string]::IsNullOrWhiteSpace($Hint)) { throw '未提供国服游戏安装目录。' }

    $gameRoot = [IO.Path]::GetFullPath($Hint.Trim().Trim('"')).TrimEnd('\')
    if ([IO.Path]::GetFileName($gameRoot) -eq $regionCfg.DataDir) {
        $gameRoot = Split-Path $gameRoot -Parent
    } elseif ([IO.Directory]::Exists((Join-Path $gameRoot 'AzurPromilia_Game'))) {
        $sub = Join-Path $gameRoot 'AzurPromilia_Game'
        if ([IO.File]::Exists((Join-Path $sub $regionCfg.ExeName))) {
            $gameRoot = $sub
        }
    }
    Assert-NoReparse $gameRoot

    $detectedRegion = Get-GameClientRegion $gameRoot
    if ($detectedRegion -eq 'jp' -or $detectedRegion -eq 'other') {
        throw "区服不符：本工具仅支持国服（AzurPromilia），不支持日服/台服客户端，已中止操作以防误改：$gameRoot"
    }

    if (-not [IO.File]::Exists((Join-Path $gameRoot $regionCfg.ExeName)) -or
        -not [IO.Directory]::Exists((Join-Path $gameRoot $regionCfg.DataDir)) -or
        -not (Test-HasCNManifest (Join-Path $gameRoot $regionCfg.DataDir))) {
        throw "该目录不是有效的 $($regionCfg.Label) 游戏安装目录：$gameRoot"
    }

    if ($Action -in @('Apply', 'Restore')) {
        Assert-NoFogGameStopped $regionCfg $gameRoot
    }

    Write-Host '正在启动工具，请稍等……' -ForegroundColor Cyan

    $code = Invoke-NoFogEngine $PSScriptRoot $Action 'cn' $gameRoot
    exit $code
} catch {
    Write-Host ("操作中止：{0}" -f $_.Exception.Message) -ForegroundColor Red
    exit 1
}
