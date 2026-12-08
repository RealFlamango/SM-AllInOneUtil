param([string]$GamePath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Common.ps1"
Assert-GameClosed
Initialize-Game $GamePath
if (!(Test-LoaderInstalled)) { Write-Host 'The mod loader is not installed.'; exit 0 }
$original = Get-GameFile 'Release/vcruntime140_1_.dll'
if (!(Test-Path -LiteralPath $original)) { throw 'The original vcruntime140_1_.dll is missing; use Steam > Verify integrity of game files to restore it.' }
$modules = Get-GameFile 'Release/DLLModules'
$mods = @(Get-ChildItem -LiteralPath $modules -Filter *.dll -ErrorAction SilentlyContinue)
if ($mods.Count -gt 0) { Write-Warning ('These DLL mods will stop loading: ' + (($mods.Name) -join ', ')) }
Move-Item -LiteralPath $original -Destination (Get-GameFile 'Release/vcruntime140_1.dll') -Force
if ((Test-Path -LiteralPath $modules) -and !(Get-ChildItem -LiteralPath $modules -Force)) { Remove-Item -LiteralPath $modules -Force }
Write-Host 'Mod loader removed and the original runtime restored.'
