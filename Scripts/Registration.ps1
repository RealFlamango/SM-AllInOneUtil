$script:ToolTextureNames = @('PaintTool', 'PaintCan', 'BlockEditor')
$script:VisualizationFile = 'Data/Render/VisualizationRendering/visualizationRenderingSettings.visrend'
$script:VisualizationBackup = 'Data/AllInOneUtil/VisualizationError.txt'
$script:HighlightPreset = 'builderGuideError'
$script:HighlightArray = '[ 0.917647, 0.650980, 0.760784, 0.45 ]'
$script:HighlightBehind = '[ 0.917647, 0.650980, 0.760784, 0.3 ]'
$script:ModFolders = @('Data/AllInOneUtil', 'Data/Scripts/game/AllInOneUtil', 'ChallengeData/Scripts/game/AllInOneUtil')
$script:ModFiles = @('Release/DLLModules/AllInOneUtil.dll', 'Release/DLLModules/AllInOneUtil.log', 'Data/Gui/AllInOneUtilIcons.png', 'ChallengeData/Gui/AllInOneUtilIcons.png', 'ChallengeData/Tools/ToolSets/allinoneutil.tools.json', 'Cache/Bundle/core_data.cbo')
$script:ChallengeToolSetRef = '$CHALLENGE_DATA/Tools/ToolSets/allinoneutil.tools.json'
$script:DescriptionFiles = @('Data/Gui/Language/English/InventoryItemDescriptions.json', 'Survival/Gui/Language/English/inventoryDescriptions.json', 'ChallengeData/Gui/Language/English/inventoryDescriptions.json')
$script:IconMaps = @('Data/Gui/IconMap.xml', 'ChallengeData/Gui/IconMapChallenge.xml')
$script:RecipeFile = 'Survival/CraftingRecipes/craftbot/craftbot_core.json'
$script:WorldFile = 'ChallengeData/Scripts/challenge/ChallengeWorld.lua'
$script:WorldAnchor = '(inventoryList\[index\] = \{ uuid = tool_painttool, quantity = 1 \}\s*index = index \+ 1)'

function Get-ToolDefinitions([string]$Repo) {
    return @(Get-Content -LiteralPath (Join-Path $Repo 'Mod/Registration/Tools.json') -Raw | ConvertFrom-Json)
}

function New-ToolEntry($Tool, [string]$ScriptRoot) {
    return [pscustomobject]@{
        uuid = $Tool.uuid
        previewRenderable = $Tool.previewRenderable
        previewRotation = $Tool.previewRotation
        script = [pscustomobject]@{ class = $Tool.script.class; file = "$ScriptRoot/$($Tool.script.file)" }
    }
}

function Get-VisualizationBlock([string]$Text, [string]$Name) {
    return [regex]::Match($Text, '(?s)\{[^{}]*"name"\s*:\s*"' + $Name + '"[^{}]*\}')
}

function Add-HighlightColour([bool]$DryRun) {
    if (!(Test-GameFile $script:VisualizationFile)) { return 0 }
    $text = Read-GameText $script:VisualizationFile
    $match = Get-VisualizationBlock $text $script:HighlightPreset
    if (!$match.Success -or $match.Value.Contains('0.917647')) { return 0 }
    if ($DryRun) { return 1 }
    Write-GameText $script:VisualizationBackup $match.Value
    $changed = [regex]::Replace($match.Value, '("color"\s*:\s*)\[[^\]]*\]', ('${1}' + $script:HighlightArray))
    $changed = [regex]::Replace($changed, '("behindColor"\s*:\s*)\[[^\]]*\]', ('${1}' + $script:HighlightBehind))
    $changed = [regex]::Replace($changed, '("pulse"\s*:\s*)[^,\r\n]+', '${1}0.0')
    $changed = [regex]::Replace($changed, '("pulseDir"\s*:\s*)[^,\r\n]+', '${1}0')
    $changed = [regex]::Replace($changed, '("maxSaturation"\s*:\s*)[^,\r\n]+', '${1}0.3')
    Write-GameText $script:VisualizationFile ($text.Substring(0, $match.Index) + $changed + $text.Substring($match.Index + $match.Length))
    return 1
}

function Remove-HighlightColour {
    if (!(Test-GameFile $script:VisualizationFile) -or !(Test-GameFile $script:VisualizationBackup)) { return 0 }
    $text = Read-GameText $script:VisualizationFile
    $match = Get-VisualizationBlock $text $script:HighlightPreset
    if (!$match.Success -or !$match.Value.Contains('0.917647')) { return 0 }
    $original = Read-GameText $script:VisualizationBackup
    Write-GameText $script:VisualizationFile ($text.Substring(0, $match.Index) + $original + $text.Substring($match.Index + $match.Length))
    return 1
}

function Get-IconAtlasName { return 'AllInOneUtilIcons.png' }

function Get-IconSources {
    $path = 'Data/AllInOneUtil/IconSource.json'
    if (!(Test-GameFile $path)) { return @{} }
    $table = @{}
    $loaded = Read-GameText $path | ConvertFrom-Json
    foreach ($property in $loaded.PSObject.Properties) { $table[$property.Name] = $property.Value }
    return $table
}

function Add-IconEntries([string]$Relative, $Tools, [string]$Repo, [bool]$DryRun) {
    if (!(Test-GameFile $Relative)) { return 0 }
    $xml = Read-GameXml $Relative
    $group = $xml.SelectSingleNode('/MyGUI/Resource/Group')
    if (!$group) { return 0 }
    $missing = @($Tools | Where-Object { !$xml.SelectSingleNode("//Index[@name='$($_.uuid)']") })
    if ($missing.Count -eq 0) { return 0 }
    if ($DryRun) { return $missing.Count }
    Add-Type -AssemblyName System.Drawing
    $directory = [IO.Path]::GetDirectoryName($Relative).Replace('\', '/')
    $atlasName = Get-IconAtlasName
    $current = $group.GetAttribute('texture')
    if ($current -ne $atlasName) {
        $sources = Get-IconSources
        $sources[$Relative] = $current
        Write-GameJson 'Data/AllInOneUtil/IconSource.json' ([pscustomobject]$sources)
    }
    $atlas = [Drawing.Bitmap]::new((Get-GameFile "$directory/$current"))
    $used = @{}
    foreach ($frame in @($group.SelectNodes('Index/Frame'))) { $used[[string]$frame.point] = $true }
    $output = [Drawing.Bitmap]::new($atlas.Width, $atlas.Height)
    $graphics = [Drawing.Graphics]::FromImage($output)
    $graphics.CompositingMode = [Drawing.Drawing2D.CompositingMode]::SourceCopy
    $graphics.DrawImage($atlas, [Drawing.Rectangle]::new(0, 0, $atlas.Width, $atlas.Height))
    $added = 0
    foreach ($tool in $missing) {
        $slotX = -1
        $slotY = -1
        for ($row = 0; $row + 96 -le $atlas.Height -and $slotX -lt 0; $row += 96) {
            for ($column = 0; $column + 96 -le $atlas.Width; $column += 96) {
                if (!$used.ContainsKey("$column $row")) { $slotX = $column; $slotY = $row; break }
            }
        }
        if ($slotX -lt 0) { Write-Host "No free icon cell in $Relative; skipped $($tool.title)."; continue }
        $used["$slotX $slotY"] = $true
        $icon = [Drawing.Bitmap]::new((Join-Path $Repo "Mod/Textures/Icons/$($tool.icon)"))
        $graphics.DrawImage($icon, [Drawing.Rectangle]::new($slotX, $slotY, 96, 96), [Drawing.Rectangle]::new(0, 0, $icon.Width, $icon.Height), [Drawing.GraphicsUnit]::Pixel)
        $icon.Dispose()
        $index = $xml.CreateElement('Index')
        $index.SetAttribute('name', $tool.uuid)
        $frameNode = $xml.CreateElement('Frame')
        $frameNode.SetAttribute('point', "$slotX $slotY")
        [void]$index.AppendChild($frameNode)
        [void]$group.AppendChild($index)
        $added++
    }
    $memory = [IO.MemoryStream]::new()
    $output.Save($memory, [Drawing.Imaging.ImageFormat]::Png)
    $graphics.Dispose()
    $atlas.Dispose()
    $output.Dispose()
    if ($added -gt 0) {
        Write-GameBytes "$directory/$atlasName" $memory.ToArray()
        $group.SetAttribute('texture', $atlasName)
        Write-GameText $Relative $xml.OuterXml
    }
    $memory.Dispose()
    return $added
}

function Remove-IconEntries([string]$Relative, $Tools) {
    if (!(Test-GameFile $Relative)) { return 0 }
    $xml = Read-GameXml $Relative
    $group = $xml.SelectSingleNode('/MyGUI/Resource/Group')
    if (!$group) { return 0 }
    $removed = 0
    foreach ($tool in $Tools) {
        foreach ($old in @($xml.SelectNodes("//Index[@name='$($tool.uuid)']"))) { [void]$old.ParentNode.RemoveChild($old); $removed++ }
    }
    $restore = $group.GetAttribute('texture') -eq (Get-IconAtlasName)
    if ($removed -eq 0 -and !$restore) { return 0 }
    if ($restore) {
        $sources = Get-IconSources
        $fallback = if ($Relative -like 'Challenge*') { 'IconMapChallenge.png' } else { 'IconMap.png' }
        $group.SetAttribute('texture', $(if ($sources[$Relative]) { $sources[$Relative] } else { $fallback }))
    }
    Write-GameText $Relative $xml.OuterXml
    return $removed
}

function Add-Registration($Tools, [string]$Repo, [switch]$DryRun) {
    $count = 0

    $core = Read-GameJson 'Data/Tools/ToolSets/core.json'
    $present = @($core.toolList | ForEach-Object { $_.uuid })
    $missing = @($Tools | Where-Object { $present -notcontains $_.uuid })
    if ($missing.Count -gt 0) {
        $count += $missing.Count
        if (!$DryRun) {
            $core.toolList = @($core.toolList) + @($missing | ForEach-Object { New-ToolEntry $_ '$GAME_DATA/Scripts/game/AllInOneUtil' })
            Write-GameJson 'Data/Tools/ToolSets/core.json' $core
        }
    }

    $challengeFile = 'ChallengeData/Tools/ToolSets/allinoneutil.tools.json'
    $challengeText = if (Test-GameFile $challengeFile) { Read-GameText $challengeFile } else { '' }
    if (@($Tools | Where-Object { !$challengeText.Contains($_.uuid) }).Count -gt 0) {
        $count++
        if (!$DryRun) {
            $challengeEntries = @($Tools | ForEach-Object { New-ToolEntry $_ '$CHALLENGE_DATA/Scripts/game/AllInOneUtil' })
            Write-GameJson $challengeFile ([pscustomobject]@{ toolList = $challengeEntries })
        }
    }
    $sets = Read-GameJson 'ChallengeData/Tools/toolsets.json'
    if (@($sets.toolSetList) -notcontains $script:ChallengeToolSetRef) {
        $count++
        if (!$DryRun) {
            $sets.toolSetList = @($sets.toolSetList) + @($script:ChallengeToolSetRef)
            Write-GameJson 'ChallengeData/Tools/toolsets.json' $sets
        }
    }

    foreach ($file in $script:DescriptionFiles) {
        $descriptions = Read-GameJson $file
        $changed = $false
        foreach ($tool in $Tools) {
            if ($descriptions.PSObject.Properties[$tool.uuid]) { continue }
            $count++
            $changed = $true
            if (!$DryRun) {
                $value = [pscustomobject]@{ title = $tool.title; upperCaseTitle = $tool.upperCaseTitle; description = $tool.description }
                $descriptions | Add-Member -NotePropertyName $tool.uuid -NotePropertyValue $value
            }
        }
        if ($changed -and !$DryRun) { Write-GameJson $file $descriptions }
    }

    $recipes = @(Read-GameJson $script:RecipeFile)
    $recipeIds = @($recipes | ForEach-Object { $_.itemId })
    $added = @()
    foreach ($tool in @($Tools | Where-Object { $recipeIds -notcontains $_.uuid })) {
        $count++
        if ($DryRun) { continue }
        $source = @($recipes | Where-Object itemId -eq $tool.recipeFrom)[0]
        if (!$source) { throw "Recipe for $($tool.recipeFrom) not found." }
        $copy = $source | ConvertTo-Json -Depth 20 | ConvertFrom-Json
        $copy.itemId = $tool.uuid
        $added += $copy
    }
    if ($added.Count -gt 0) { Write-GameJson $script:RecipeFile ($recipes + $added) }

    $world = Read-GameText $script:WorldFile
    $lines = ''
    foreach ($tool in $Tools) {
        if ($world.Contains($tool.uuid)) { continue }
        $count++
        $lines += "`n`t`t`tinventoryList[index] = { uuid = sm.uuid.new(`"$($tool.uuid)`"), quantity = 1 }`n`t`t`tindex = index + 1"
    }
    if ($lines -and !$DryRun) {
        if ($world -notmatch $script:WorldAnchor) { throw 'Unrecognised Challenge inventory script; setup cancelled.' }
        Write-GameText $script:WorldFile ([regex]::Replace($world, $script:WorldAnchor, ('$1' + $lines)))
    }

    foreach ($map in $script:IconMaps) {
        $count += Add-IconEntries $map $Tools $Repo ([bool]$DryRun)
    }
    $count += Add-HighlightColour ([bool]$DryRun)
    return $count
}

function Get-ModFileMap([string]$Repo) {
    $map = @()
    foreach ($folder in @('Gui', 'Models', 'Textures')) {
        $root = Join-Path $Repo "Mod/$folder"
        foreach ($file in Get-ChildItem -LiteralPath $root -File -Recurse) {
            $relative = $file.FullName.Substring($root.Length + 1).Replace('\', '/')
            $map += [pscustomobject]@{ Source = $file.FullName; Target = "Data/AllInOneUtil/$folder/$relative" }
        }
    }
    $scripts = Join-Path $Repo 'Mod/Scripts'
    foreach ($file in Get-ChildItem -LiteralPath $scripts -File) {
        $map += [pscustomobject]@{ Source = $file.FullName; Target = "Data/Scripts/game/AllInOneUtil/$($file.Name)" }
        $map += [pscustomobject]@{ Source = $file.FullName; Target = "ChallengeData/Scripts/game/AllInOneUtil/$($file.Name)" }
    }
    $map += [pscustomobject]@{ Source = (Join-Path $Repo 'Bin/AllInOneUtil.dll'); Target = 'Release/DLLModules/AllInOneUtil.dll' }
    return $map
}

function Remove-Registration($Tools) {
    $ids = @($Tools.uuid)
    $count = 0
    if (Test-GameFile 'Data/Tools/ToolSets/core.json') {
        $core = Read-GameJson 'Data/Tools/ToolSets/core.json'
        $kept = @($core.toolList | Where-Object { $ids -notcontains $_.uuid })
        $removed = @($core.toolList).Count - $kept.Count
        if ($removed -gt 0) {
            $count += $removed
            $core.toolList = $kept
            Write-GameJson 'Data/Tools/ToolSets/core.json' $core
        }
    }
    if (Test-GameFile 'ChallengeData/Tools/toolsets.json') {
        $sets = Read-GameJson 'ChallengeData/Tools/toolsets.json'
        $kept = @($sets.toolSetList | Where-Object { $_ -ne $script:ChallengeToolSetRef })
        if ($kept.Count -ne @($sets.toolSetList).Count) {
            $count++
            $sets.toolSetList = $kept
            Write-GameJson 'ChallengeData/Tools/toolsets.json' $sets
        }
    }
    foreach ($file in $script:DescriptionFiles) {
        if (!(Test-GameFile $file)) { continue }
        $descriptions = Read-GameJson $file
        $changed = $false
        foreach ($id in $ids) {
            if ($descriptions.PSObject.Properties[$id]) {
                $descriptions.PSObject.Properties.Remove($id)
                $count++
                $changed = $true
            }
        }
        if ($changed) { Write-GameJson $file $descriptions }
    }
    if (Test-GameFile $script:RecipeFile) {
        $recipes = @(Read-GameJson $script:RecipeFile)
        $kept = @($recipes | Where-Object { $ids -notcontains $_.itemId })
        if ($kept.Count -ne $recipes.Count) {
            $count += $recipes.Count - $kept.Count
            Write-GameJson $script:RecipeFile $kept
        }
    }
    if (Test-GameFile $script:WorldFile) {
        $world = Read-GameText $script:WorldFile
        $updated = $world
        foreach ($id in $ids) {
            $pattern = '\r?\n\t\t\tinventoryList\[index\] = \{ uuid = sm\.uuid\.new\("' + [regex]::Escape($id) + '"\), quantity = 1 \}\r?\n\t\t\tindex = index \+ 1'
            $next = [regex]::Replace($updated, $pattern, '')
            if ($next -ne $updated) { $count++ }
            $updated = $next
        }
        if ($updated -ne $world) { Write-GameText $script:WorldFile $updated }
    }
    foreach ($map in $script:IconMaps) { $count += Remove-IconEntries $map $Tools }
    $count += Remove-HighlightColour
    return $count
}

function Test-ModInstalled($Tools) {
    foreach ($path in @($script:ModFolders) + @($script:ModFiles | Where-Object { $_ -ne 'Cache/Bundle/core_data.cbo' })) {
        if (Test-GameFile $path) { return $true }
    }
    if (Test-GameFile 'Data/Tools/ToolSets/core.json') {
        $core = Read-GameText 'Data/Tools/ToolSets/core.json'
        foreach ($tool in $Tools) { if ($core.Contains($tool.uuid)) { return $true } }
    }
    return $false
}

function Remove-TextureCache {
    $folder = Get-GameFile 'Cache/Textures'
    if (!(Test-Path -LiteralPath $folder)) { return 0 }
    $count = 0
    foreach ($name in $script:ToolTextureNames) {
        foreach ($file in @(Get-ChildItem -LiteralPath $folder -Filter "$($name)_*.tco" -File)) {
            Remove-Item -LiteralPath $file.FullName -Force
            $count++
        }
    }
    return $count
}

function Remove-ModFiles {
    $count = 0
    foreach ($folder in $script:ModFolders) { $count += Remove-GameFile $folder }
    foreach ($file in $script:ModFiles) { $count += Remove-GameFile $file }
    $count += Remove-TextureCache
    $modules = Get-GameFile 'Release/DLLModules'
    if ((Test-Path -LiteralPath $modules) -and !(Get-ChildItem -LiteralPath $modules -Force)) { Remove-Item -LiteralPath $modules -Force }
    return $count
}
