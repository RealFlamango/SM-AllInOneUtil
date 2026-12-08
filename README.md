# AllInOneUtil

Two Scrap Mechanic tools and one native module, installed straight into the game folder. Supports Scrap Mechanic 1.0.7a.903 (Windows, Steam).

## Tools

**Modified Paint Tool**
- 'Create' paints, 'Attack' erases, MMB samples the color of what you aim at, the rotate keys open and close the menu.
- The menu has a Default Palette tab (clicking a color will select it and close the menu) and a Custom Color tab with a color square, Hue / Saturation / Lightness ramps with number entries, and a hex entry.
- Dragging works the same as the vanilla paint tool.

**Block Editor**
- Clicking a block, part or joint opens its blueprint JSON. Edit it and press Apply, or use the Move and Size panels to nudge a shape one grid space at a time.
- Pressing the use key swaps to the vanilla connect tool in the same slot allowing quick connections. Pressing it again while not targetting anything interactable swaps back.
- The reload key toggles fly mode. Hold the sprint key and scroll to step the speed through 1x, 1.5x, 3x, 5x, 7x, 10x.
- Clicking and dragging the top of the menus lets you reorganize the GUI.

Every key is read from your own key bindings, so nothing is tied to a specific letter.

**Middle click** (with anything except the paint guns equipped) picks the block or part you aim at into your hotbar, like Minecraft's creative mode pick-block.

## Screenshots

![Paint Tool Menu 1](Screenshots/painttool1.jpg)

![Paint Tool Menu 2](Screenshots/painttool2.jpg)

![JSON Blueprint Editor Menu](Screenshots/jsoneditor.jpg)

## Install

1. Download ![the latest release](https://github.com/RealFlamango/SM-AllInOneUtil/releases/latest), open the zip, then extract the contents to it's own folder.

2. `Install-Mod.cmd` installs the mod. It only adds what's missing, says when everything is already installed, and offers to run the loader install if the dll loader is absent.

`Install-ModLoader.cmd` installs QuestionableM's SM-DLL-Injector (a replacement `vcruntime140_1.dll`). Only needed once if you decline the installation from the first cmd, shared by any DLL mod.

`Uninstall-Mod.cmd` removes everything the mod added and puts the game's JSON files back.
`Uninstall-ModLoader.cmd` removes the loader separately and restores the original runtime.

All four scripts find the game through Steam automatically and ask for the folder only if that fails. Close the game first.

Nothing is hot-loaded or changeable at runtime, meaning if you make any changes for yourself, you have to first close Scrap Mechanic, use `Uninstall-Mod.cmd`, then `Install-Mod.cmd` to reinstall the modified files.

The native module bundles MinHook, see `LICENSE-MinHook.txt`.

### Credits
GetGavD - Massive inspiration to make the paintgun part of this mod

unknown81311 / Ben bingo - Inspiration for the JSON blueprint editor
