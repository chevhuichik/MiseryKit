# Publishing

## On the Steam Workshop

MISERY does not load Workshop items by itself: Steam downloads them into `steamapps/workshop/content/2119830/<id>`, not into the game folder. [MISERY Launcher](https://github.com/chevhuichik/MiseryLauncher) copies each subscribed item into the game when it starts it. Without the launcher, players copy the folder by hand.

Lay the item out as it should land in the game folder:

```
content/
  MISERY/Binaries/Win64/ue4ss/Mods/
    YourMod/
      enabled.txt
      Scripts/main.lua
  README.txt          how to install by hand, where to report bugs
  LICENSE.txt
```

Do not ship `config.ini`, `config.default.ini`, `step.txt` or `data_*.txt`. The mod writes them on the player's machine. A shipped `config.ini` overwrites the player's settings whenever someone copies the mod in by hand.

Do not ship MiseryKit inside your item. List [MiseryKit](https://steamcommunity.com/sharedfiles/filedetails/?id=3852381147) as a required item on the Workshop page. Steam then offers it to everyone who subscribes to your mod. That way every mod uses the same, latest kit.

If your mod also has a pak, put it where the game loads paks from (`MISERY/Content/Paks/LogicMods` for Blueprint mods, `MISERY/Content/Paks/~mods` for asset replacements) inside the same `content/MISERY` tree.

### Uploading

The simplest route is SteamCMD with an item file:

```
"workshopitem"
{
    "appid"            "2119830"
    "publishedfileid"  "0"
    "contentfolder"    "C:\\path\\to\\content"
    "previewfile"      "C:\\path\\to\\preview.png"
    "title"            "Your mod"
    "description"      "What it does."
    "changenote"       "1.0"
}
```

```
steamcmd +login <your_account> +workshop_build_item C:\path\to\item.vdf +quit
```

Use `"publishedfileid" "0"` for the first upload; SteamCMD prints the new ID. Put it into the file for later updates.

## Outside the Workshop

For Nexus, GitHub releases or Discord, zip the same `MISERY` folder. Players unpack it into `steamapps/common/MISERY`. The launcher's "install from archive" accepts such zips too.

## Versions

- Raise `version` in `Kit.Mod` with every release. The menu and the launcher show it, and it is the first thing to ask for in a bug report.
- Set `needs` to the oldest MiseryKit your mod works with. A player with an older kit gets one clear log line instead of errors.
- Renaming or removing a setting is safe: the player's other values stay. Changing a setting's meaning under the same key is not, because the old value will be read as the new meaning. Use a new key instead.

## Before you upload

Run through the [checklist in safety.md](safety.md#checklist-before-publishing), then:

- [ ] Start the game with only MiseryKit and your mod enabled; the log has no errors from your mod
- [ ] Load a save, die, respawn, quit to the main menu, load again
- [ ] Open the mods menu: title, description, version and every setting look right
- [ ] Change each setting in the menu and see the mod react without a restart
- [ ] Press reset and see the defaults come back
