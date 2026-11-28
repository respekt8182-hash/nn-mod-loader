@echo off
setlocal DisableDelayedExpansion
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0NNLoaderFiles\Install.ps1"
set "nn_install_exit=%errorlevel%"
echo.
pause
exit /b %nn_install_exit%
