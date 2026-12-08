param([string]$GamePath, [switch]$ValidateOnly)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\Common.ps1"
. "$PSScriptRoot\Registration.ps1"
$repo = Split-Path $PSScriptRoot -Parent
Assert-GameClosed
Initialize-Game $GamePath -RequireSupported
foreach ($file in @('Data/Tools/ToolSets/core.json', 'ChallengeData/Tools/toolsets.json', 'Data/Gui/IconMap.xml', 'ChallengeData/Gui/IconMapChallenge.xml', $script:RecipeFile, $script:WorldFile)) {
    if (!(Test-GameFile $file)) { throw "Required game file missing: $file" }
}
$dll = Join-Path $repo 'Bin/AllInOneUtil.dll'
if (!(Test-Path -LiteralPath $dll)) { throw 'Bin/AllInOneUtil.dll is missing. Use a release download or build it with Native/Build.cmd.' }
if ($ValidateOnly) { Write-Host 'Supported game and required files found. Nothing changed.'; exit 0 }
$tools = Get-ToolDefinitions $repo
$missingFiles = @(Get-ModFileMap $repo | Where-Object { !(Test-GameFile $_.Target) })
$missingRegistration = Add-Registration $tools $repo -DryRun
if ($missingFiles.Count -eq 0 -and $missingRegistration -eq 0) {
    Write-Host 'The mod is already installed.'
    exit 0
}
if (!(Test-LoaderInstalled)) {
    Write-Host 'The mod loader is not installed and the DLL will not load without it. Install it now? (Y/N) ' -NoNewline
    try {
        if ([Console]::IsInputRedirected) { throw 'redirected' }
        do { $key = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown').Character } until ("$key" -match '^[yYnN]$')
        $answer = "$key"
        Write-Host $answer
    } catch {
        Write-Host ''
        $answer = Read-Host 'Install it now? (Y/N)'
    }
    if ($answer -match '^\s*y') { & "$PSScriptRoot\Install-ModLoader.ps1" -GamePath $script:GameRoot }
}
$conflicts = @('ColourForge.dll', 'MiddleClick.dll', 'Native-Drag-Bridge.dll') | Where-Object { Test-GameFile "Release/DLLModules/$_" }
if ($conflicts) { Write-Warning ('These DLL mods hook the same game functions and conflict with this mod. Uninstall them first: ' + ($conflicts -join ', ')) }
$written = @()
try {
    foreach ($entry in $missingFiles) {
        Write-GameBytes $entry.Target ([IO.File]::ReadAllBytes($entry.Source))
        $written += $entry.Target
    }
    [void](Remove-TextureCache)
    [void](Add-Registration $tools $repo)
    [void](Remove-GameFile 'Cache/Bundle/core_data.cbo')
} catch {
    $failure = $_
    foreach ($target in $written) { [void](Remove-GameFile $target) }
    throw "Install failed: $failure"
}
Write-Host ('AllInOneUtil installed: ' + $missingFiles.Count + ' missing files added, ' + $missingRegistration + ' registration entries added. Start the game normally.')
if (!(Test-LoaderInstalled)) { Write-Warning 'The mod loader is not installed. Run Install-ModLoader.cmd or the DLL will not load.' }
