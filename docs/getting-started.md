# Getting started

This walks through a first mod: one that logs the player's position, with a switch and a slider in the mods menu. It takes about ten minutes, most of it starting the game.

## 1. What you need

- MISERY from Steam.
- [RE-UE4SS 4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0), the regular build. Unpack it into `MISERY/Binaries/Win64`, next to `MISERY-Win64-Shipping.exe`. [MISERY Launcher](https://github.com/chevhuichik/MiseryLauncher) does this for you.
- MiseryKit in `ue4ss/Mods/` (see the [README](../README.md#install)).
- A text editor. Lua 5.4 is what UE4SS runs.

Check the setup first: start the game. A MODS button (МОДЫ in Russian) in the bottom right of the main menu means UE4SS and MiseryKit both loaded.

## 2. Copy the template

Copy `template/Mods/MyMod` into `ue4ss/Mods/` and rename the folder, for example to `WhereAmI`. Inside it:

```
WhereAmI/
  enabled.txt          empty file: UE4SS loads mods that have it
  Scripts/main.lua     your code
```

Open `Scripts/main.lua` and replace `"MyMod"` with `"WhereAmI"`. The name passed to `Kit.Mod` must match the folder name: that is where the kit writes `config.ini`, `step.txt` and data files.

## 3. Read the template

```lua
local Kit = require("MiseryKit")

local C = {
    Enabled = true,
    Interval = 2,
}
```

`C` holds the defaults. The kit writes them to `config.ini` on the first start and from then on keeps `C` equal to what the file says. Your code only ever reads `C.Enabled`.

```lua
local M = Kit.Mod("WhereAmI", {
    title = "Where am I",
    description = "Logs your position every few seconds.",
    version = "1.0",
    needs = 200,
    config = C,
    settings = {
        { key = "Enabled", type = "bool", label = "Enabled" },
        { key = "Interval", type = "number", min = 1, max = 10, step = 1, label = "Log every (s)" },
    },
})
```

`settings` is what the menu shows. Every type, groups and help texts are in [settings.md](settings.md). `needs = 200` means "MiseryKit 2.0 or newer": on an older kit the mod stays off and says why in the log, instead of failing halfway.

```lua
local report = M:Every(C.Interval, "report", function()
    if not C.Enabled then return end
    local pawn = Kit.Pawn()
    if not pawn then return end
    local p = pawn:K2_GetActorLocation()
    M.Log(string.format("player at %.0f %.0f %.0f", p.X, p.Y, p.Z))
end)
```

A step: a name and a function that runs every `Interval` seconds. `Kit.Pawn()` returns nil in the main menu, on loading screens and after death, so a step that needs the player checks for it first.

```lua
M:OnSettings(function(key, value)
    if key == "Interval" then report.every = value end
end)
```

`C` updates by itself. `OnSettings` is for anything that has to react to the change, here the step's timer.

## 4. Run it

Start the game and load a save. Open `ue4ss/UE4SS.log`: a line like `[WhereAmI] player at 51204 -3388 412` appears every two seconds. Press F9 to open the mods menu, find "Where am I", move the slider, and watch the log speed up or slow down.

Most changes to `main.lua` need a game restart. UE4SS can reload all mods with Ctrl+R (if hot reload is on in `UE4SS-settings.ini`), but a restart is the reliable way.

## 5. When something goes wrong

- A Lua error at load time is in `UE4SS.log` with the file and line.
- An error inside a step is logged three times, then the step is switched off after ten. The log line names the step.
- If the game freezes, open `ue4ss/Mods/<mod>/step.txt` for each mod. A mod whose file does not say `idle` was inside that step when the game stopped.

## Next

- [api.md](api.md): everything the kit offers.
- [safety.md](safety.md): the rules that keep a mod from crashing the game. Read this before writing hooks.
- [networking.md](networking.md): mods that work in co-op.
- [publishing.md](publishing.md): putting the mod on the Workshop.
- `examples/` in this repository: small mods that use storage, keys and world events.
