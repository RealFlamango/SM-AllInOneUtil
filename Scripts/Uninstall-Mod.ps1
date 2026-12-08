param([string]$GamePath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Common.ps1"
. "$PSScriptRoot\Registration.ps1"
$repo = Split-Path $PSScriptRoot -Parent
Assert-GameClosed
Initialize-Game $GamePath
$tools = Get-ToolDefinitions $repo
if (!(Test-ModInstalled $tools)) { Write-Host 'The mod is not installed.'; exit 0 }
$entries = Remove-Registration $tools
$files = Remove-ModFiles
Write-Host "AllInOneUtil uninstalled: $files files removed, $entries registration entries removed."
