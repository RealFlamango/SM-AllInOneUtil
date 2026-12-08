$script:LoaderHash = 'ED379E2FE4063A2E183A6240534E684E0FA942CBA061783C77BE8599F5B03E64'
$script:LoaderUrl = 'https://github.com/QuestionableM/SM-DLL-Injector/releases/download/v1.8/vcruntime140_1.dll'
$script:SupportedStamp = 1794831492
$script:SupportedImageSize = 29540352
$script:GameRoot = $null

function Assert-GameClosed {
    if (Get-Process ScrapMechanic -ErrorAction SilentlyContinue) { throw 'Close Scrap Mechanic first.' }
}

function Find-GamePath {
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    $libraries = @($steam, "${env:ProgramFiles(x86)}\Steam") | Where-Object { $_ }
    $manifest = if ($steam) { "$steam\steamapps\libraryfolders.vdf" }
    if ($manifest -and (Test-Path $manifest)) {
        foreach ($match in [regex]::Matches((Get-Content $manifest -Raw), '"path"\s+"([^"]+)"')) {
            $libraries += $match.Groups[1].Value.Replace('\\', '\')
        }
    }
    foreach ($library in $libraries) {
        $candidate = Join-Path $library 'steamapps\common\Scrap Mechanic'
        if (Test-Path "$candidate\Release\ScrapMechanic.exe") { return $candidate }
    }
    return Read-Host 'Enter the Scrap Mechanic folder (Steam > Manage > Browse local files)'
}

function Initialize-Game([string]$GamePath, [switch]$RequireSupported) {
    if (!$GamePath) { $GamePath = Find-GamePath }
    $script:GameRoot = [IO.Path]::GetFullPath($GamePath).TrimEnd('\')
    $exe = Get-GameFile 'Release/ScrapMechanic.exe'
    if (!(Test-Path -LiteralPath $exe)) { throw 'ScrapMechanic.exe was not found in that folder.' }
    if ($RequireSupported) {
        $bytes = [IO.File]::ReadAllBytes($exe)
        $header = [BitConverter]::ToInt32($bytes, 60)
        $stamp = [BitConverter]::ToUInt32($bytes, $header + 8)
        $imageSize = [BitConverter]::ToUInt32($bytes, $header + 80)
        if ($stamp -ne $script:SupportedStamp -or $imageSize -ne $script:SupportedImageSize) {
            throw 'This mod supports Scrap Mechanic 1.0.7a.903 only. No files changed.'
        }
    }
}

function Get-GameFile([string]$Relative) {
    $path = [IO.Path]::GetFullPath((Join-Path $script:GameRoot $Relative))
    if (!$path.StartsWith($script:GameRoot + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid target path.' }
    return $path
}

function Test-GameFile([string]$Relative) {
    Test-Path -LiteralPath (Get-GameFile $Relative)
}

function Remove-GameFile([string]$Relative) {
    if (!(Test-GameFile $Relative)) { return 0 }
    $path = Get-GameFile $Relative
    $count = 1
    if ((Get-Item -LiteralPath $path).PSIsContainer) { $count = @(Get-ChildItem -LiteralPath $path -File -Recurse).Count }
    Remove-Item -LiteralPath $path -Recurse -Force
    return $count
}

function Write-GameBytes([string]$Relative, [byte[]]$Content) {
    $path = Get-GameFile $Relative
    New-Item -ItemType Directory -Path (Split-Path $path) -Force | Out-Null
    [IO.File]::WriteAllBytes($path, $Content)
}

function Write-GameText([string]$Relative, [string]$Content) {
    Write-GameBytes $Relative ([Text.UTF8Encoding]::new($false).GetBytes($Content))
}

function Read-GameText([string]$Relative) {
    return [IO.File]::ReadAllText((Get-GameFile $Relative), [Text.Encoding]::UTF8)
}

function Read-GameXml([string]$Relative) {
    $xml = [xml]::new()
    $xml.PreserveWhitespace = $true
    $xml.LoadXml((Read-GameText $Relative))
    return $xml
}

function Read-GameJson([string]$Relative) {
    $text = Read-GameText $Relative
    $lines = $text -split "`n" | Where-Object { $_ -notmatch '^\s*//' }
    $parsed = ($lines -join "`n") | ConvertFrom-Json
    if ($parsed -is [array]) { $parsed | ForEach-Object { $_ } } else { $parsed }
}

function Write-GameJson([string]$Relative, $Data) {
    $payload = if ($Data -is [array]) { $Data.psobject.BaseObject } else { $Data }
    Write-GameText $Relative (ConvertTo-Json -InputObject $payload -Depth 100)
}

function Test-LoaderInstalled {
    $runtime = Get-GameFile 'Release/vcruntime140_1.dll'
    return (Test-Path -LiteralPath $runtime) -and ((Get-FileHash -LiteralPath $runtime).Hash -eq $script:LoaderHash)
}
