@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Scripts\Install-ModLoader.ps1" %*
if errorlevel 1 echo Install did not finish. Read the message above.
pause
