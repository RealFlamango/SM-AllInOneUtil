param([string]$GamePath)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Common.ps1"
Assert-GameClosed
Initialize-Game $GamePath
if (Test-LoaderInstalled) { Write-Host 'The mod loader is already installed.'; exit 0 }
$runtime = Get-GameFile 'Release/vcruntime140_1.dll'
$original = Get-GameFile 'Release/vcruntime140_1_.dll'
if ((Test-Path -LiteralPath $original) -and (Get-Item -LiteralPath $original).VersionInfo.CompanyName -notmatch 'Microsoft') { throw 'Unknown alternate runtime found. No files changed.' }
if ((Get-Item -LiteralPath $runtime).VersionInfo.CompanyName -notmatch 'Microsoft') { throw 'Unknown runtime found. No files changed.' }
$temp = Join-Path $env:TEMP ('SM-DLL-Injector-' + [guid]::NewGuid() + '.dll')
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest $script:LoaderUrl -OutFile $temp -UseBasicParsing
    if ((Get-FileHash -LiteralPath $temp).Hash -ne $script:LoaderHash) { throw 'Loader verification failed. No game files changed.' }
    Write-GameBytes 'Release/vcruntime140_1_.dll' ([IO.File]::ReadAllBytes($runtime))
    Write-GameBytes 'Release/vcruntime140_1.dll' ([IO.File]::ReadAllBytes($temp))
    New-Item -ItemType Directory -Path (Get-GameFile 'Release/DLLModules') -Force | Out-Null
} finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
}
Write-Host 'Mod loader installed.'
