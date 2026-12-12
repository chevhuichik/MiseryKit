# MiseryKit

A small Lua runtime for [MISERY](https://store.steampowered.com/app/2119830/MISERY/) mods on UE4SS 4.0, and the in-game **MODS** menu (МОДЫ in the Russian game) that every mod built on it gets for free.

[Русский](README.ru.md) · [Getting started](docs/getting-started.md) · [API](docs/api.md) · [Settings](docs/settings.md) · [UI](docs/ui.md) · [Co-op](docs/networking.md) · [Rules for stable mods](docs/safety.md) · [Publishing](docs/publishing.md)

```lua
local Kit = require("MiseryKit")
local C = { Enabled = true, Radius = 300 }

local M = Kit.Mod("MyMod", {
    title = "My mod", description = "What it does, in one line.", version = "1.0", needs = 200,
    config = C,
    settings = {
        { key = "Enabled", type = "bool", label = "Enabled" },
        { key = "Radius", type = "number", min = 100, max = 1000, step = 50, label = "Radius (cm)" },
    },
})

M:Every(0.5, "scan", function()
    if C.Enabled then ... end
end)
```

That is a whole mod. It shows up in the mods menu with a switch and a slider, its settings live in `config.ini` next to it, the player can change them in game or in [MISERY Launcher](https://github.com/chevhuichik/MiseryLauncher), and the new values reach `C` without a restart.

## Why it exists

Our first MISERY mods crashed and froze the game in ways that took days to trace: a lookup of a missing object that scanned every object in memory, an engine object kept for one frame too long, an asset loaded inside a damage hook, a loop that never ended. Every one of those is now a rule the kit enforces, so a mod built on it fails small:

- Mod code runs in named steps. A step that errors 10 times, runs slower than 40 ms eight times in a row, or loops forever is switched off and logged. The game and the rest of the mod keep going.
- `M:OnHook` reads what it needs inside an engine call and does the real work on the next tick, outside it.
- All kit mods together spend at most 6 ms of one frame on steps. Whatever is left waits for the next tick, in order.
- `Kit.Find` remembers a miss for 10 seconds, so a missing object costs one engine scan instead of one per frame. It also guards plain `StaticFindObject` calls. Hooks are registered only when their Blueprint is loaded, for the same reason.
- Each mod writes the step it is running to `step.txt`. After a freeze, that file names the culprit.

The full list, with the reason behind each rule, is in [docs/safety.md](docs/safety.md).

## What you get

| | |
|---|---|
| Scheduler | `M:Every`, `M:After`, `M:OnWorld`, `M:OnPlayer`, with per-step guards and a tick budget |
| Hooks | `M:Hook`, `M:OnHook`; a hook on a Blueprint that loads late goes on when its first object appears |
| Settings | declared in Lua, shown in the mods menu and the launcher, applied live, reset to defaults with one button |
| Languages | titles, descriptions and settings in several languages; the menu follows the game's language |
| Game helpers | player, pawn, camera, HUD, inventory state, line traces, solo/host/guest |
| Lookups | guarded `Kit.Find`, `Kit.Asset` through the asset registry, cached engine libraries |
| Co-op | host-to-guest messages over a game RPC, with no extra mod on either side |
| Storage | `M:Data`: a small key-value file per mod, saved atomically |
| Keys | `M:OnKey`, handled in a guarded step, key name can come from a setting |

## Install

Players get MiseryKit from the [Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3852381147) or through [MISERY Launcher](https://github.com/chevhuichik/MiseryLauncher), which also installs UE4SS.

By hand: copy everything in `kit/Mods/` into `MISERY/Binaries/Win64/ue4ss/Mods/` in the game folder. The menu follows the game's language (Russian or English); `ru` or `en` in `ue4ss/Mods/MiseryMenu/lang.txt` overrides it. You need [RE-UE4SS 4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) (the regular build, not zDEV).

## Repository

```
kit/Mods/shared/MiseryKit.lua      entry point: require("MiseryKit")
kit/Mods/shared/MiseryKit/         core, find, config, game, net, data, input
kit/Mods/shared/MiseryMenu.lua     the mods menu
kit/Mods/MiseryMenu/               the mod that hosts the menu
template/Mods/MyMod/               a mod to copy and rename
examples/                          small working mods
docs/                              guides and the API reference
tests/                             tests that run the kit outside the game
```

Run the tests with Python 3 and [lupa](https://pypi.org/project/lupa/):

```
pip install lupa
python tests/run.py
```

`tests/mock.lua` is a fake UE4SS with just enough of the engine for the kit to run. It is also a quick way to try a mod's logic without starting the game.

## Upgrading from MiseryKit 1

Mods written for version 1 keep working: `Kit.Mod` with `config` and `settings`, `M:Every`, `M:Hook`, `Kit.Net` and the other 1.x calls are unchanged. The internal `MiseryCfg` module is gone; nothing outside the kit used it. Add `needs = 200` once a mod uses something new. See [CHANGELOG.md](CHANGELOG.md).

## Credits

Authors: dramaforever, loisov, agonia, chevhuichik.

Some ideas came from other MISERY projects, read but not copied: the frame budget, problem reports and duplicate-mod warnings from the ModdingFramework on Nexus, and framework-owned cleanup from [misery-modding-framework](https://github.com/Merlion03/misery-modding-framework).

Questions and bug reports: [Discord](https://discord.gg/XB27nrbFeJ) or the [issues](https://github.com/chevhuichik/MiseryKit/issues) page.

## License

MIT, see [LICENSE](LICENSE).
