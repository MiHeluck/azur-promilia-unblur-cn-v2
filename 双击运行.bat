@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul
cd /d "%~dp0"
set "HINT=%~1"
if not defined HINT goto AUTO
if "%HINT:~-1%"=="\" set "HINT=%HINT%."
:WITH_HINT
(
    "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Manage-NoFog.ps1" -Hint "%HINT%"
    if errorlevel 42 if not errorlevel 43 goto RELOAD
    call set "RESULT=%%ERRORLEVEL%%"
    goto FINISH
)
:RELOAD
(
    cls
    if defined HINT goto WITH_HINT
    goto AUTO
)
:FINISH
(
    echo.
    echo 按任意键继续……
    pause >nul
    call exit /b %%RESULT%%
)
:AUTO
(
    "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\Manage-NoFog.ps1"
    if errorlevel 42 if not errorlevel 43 goto RELOAD
    call set "RESULT=%%ERRORLEVEL%%"
    goto FINISH
)
