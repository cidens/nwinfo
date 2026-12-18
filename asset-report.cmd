@echo off
rem SPDX-License-Identifier: Unlicense
setlocal DisableDelayedExpansion
set "PSDIR=%SystemRoot%\System32"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PSDIR=%SystemRoot%\Sysnative"
"%PSDIR%\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -STA -File "%~dp0asset-report.ps1" %*
set "rc=%errorlevel%"
if not "%rc%"=="0" if not defined SSH_CONNECTION pause
exit /b %rc%
