@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Scripts\Uninstall-ModLoader.ps1" %*
if errorlevel 1 echo Uninstall did not finish. Read the message above.
pause
