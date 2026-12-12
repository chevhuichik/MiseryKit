# API reference

`local Kit = require("MiseryKit")` gives you the `Kit` table. Each UE4SS mod has its own Lua state, so each mod gets its own copy of the kit: a value you put on `Kit` is not visible to other mods.

Contents: [The mod](#the-mod) · [Steps](#steps) · [Events](#events) · [Hooks](#hooks) · [Keys](#keys) · [Data files](#data-files) · [Settings object](#settings-object) · [Languages](#languages) · [Game](#game) · [Lookups](#lookups) · [Math](#math) · [Co-op](#co-op) · [Lens](#lens) · [Limits](#limits) · [Low level](#low-level)

## The mod

### `Kit.Mod(name, opts) -> M`

Creates the mod and starts its tick (every 50 ms). `name` must be the mod's folder name in `ue4ss/Mods`.

| `opts` field | |
|---|---|
| `title` | name in the mods menu and the launcher; defaults to `name`. A string or `{ ru = ..., en = ... }` |
| `description` | one or two sentences; line breaks are joined. A string or a translation table |
| `version`, `author` | shown under the title |
| `config` | table of defaults; see [settings.md](settings.md) |
| `settings` | what the menu shows; see [settings.md](settings.md) |
| `needs` | lowest kit version the mod works with: `200` is 2.0.0, `210` is 2.1.0 |
| `tickMs` | tick interval in milliseconds, default 50 |
| `debug` | `true` prints `M.Debug` lines |

If the installed kit is older than `needs`, `Kit.Mod` logs one line and returns a stand-in: its methods do nothing and return the stand-in again, and `Get` returns its default. The usual calls in `main.lua` go through without errors and the mod stays off. MiseryKit 1.x does not know `needs` and ignores it.

If the same mod name is already running from another folder (an old manual copy next to the Workshop one), the log says so.

| Field | |
|---|---|
| `M.name`, `M.title` | as given |
| `M.Dir` | the mod's folder for `io.open`: `"ue4ss/Mods/<name>"` when the game was started from its `Win64` folder (the normal case), else the full path of the folder the kit was loaded from. If neither can be opened the log says `cannot write into ...` |
| `M.Log(text)` | writes `[name] text` to the UE4SS log |
| `M.Debug(text)` | same, only when `opts.debug` is true |
| `M.Settings` | the [settings object](#settings-object) |

### `M:OnUnload(fn)`

`fn()` runs once when the mod is stopped: UE4SS restarting or removing it (hot reload, the Lua debugger's restart), or `M:Stop()`. UE4SS takes the mod's timers, hooks and key binds away by itself; what stays in the game is what the mod put there, such as widgets, spawned actors, a changed console variable. Remove those here. Do not set `ModRef.OnUnload` yourself: the kit uses it for every mod of the Lua state.

### `M:Stop()`

Stops the mod for the rest of the session: the tick loop is cancelled, its hooks are removed, `M:OnUnload` handlers run, data stores are saved, `step.txt` says `stopped`. There is no restart; that is UE4SS's job.

## Steps

### `M:Every(seconds, name, fn) -> step`

Runs `fn(now)` every `seconds`. `now` is `os.clock()`. `seconds = 0` runs it on every tick. The name appears in the log and in `step.txt`, so make it say what the step does.

`step:Off()` pauses it, `step:On()` resumes it and clears its error count. `step.every` can be changed at any time.

### `M:After(seconds, name, fn) -> step`

Runs `fn(now)` once, `seconds` from now.

### `M:Run(name, fn, ...) -> ok, err, ms, runaway`

Runs `fn(...)` once, right now, protected: an error comes back as `ok = false`, an endless loop is stopped, and `step.txt` names the run. It logs and counts nothing; that is up to the caller. For code outside a step, such as a callback from another library.

What the guard does with steps (`M:Every`, `M:After`):

- an error is logged (the first three times) and counted; at 10 the step is switched off;
- a run over 40 ms counts as slow; 8 slow runs in a row switch the step off;
- a run that executes 5 million Lua instructions is stopped as an endless loop and the step is switched off, even if the loop catches errors with `pcall`. The check covers the step's own Lua thread: a loop inside a coroutine, or code that replaces `debug.sethook`, is not stopped;
- the first run over 40 ms is logged once (`<step> took N ms`), so a hitch has a name before the step is switched off;
- before the run, the step's name is written to `step.txt`. `idle` is written when the tick is over, or right after the run for code outside the tick (`M:Run`, hooks). One mark is one small unbuffered write, about 4 microseconds.

Hook handlers (`M:OnHook`) are protected the same way and logged on error, but not switched off for being slow. World, player, settings and key handlers are protected and logged, never switched off. If one of them can fail every time, guard it yourself.

**One budget for the frame.** UE4SS runs the timers of all mods one after another inside the same frame, so the budget (`Kit.LIMITS.budgetMs`, 6 ms) is shared by all mods that use the kit: each tick first takes off what the kit mods before it used in this frame. A mod that finds the frame spent still runs one waiting hook handler and one due step, so nothing starves; the rest waits for its next tick, and the step that had to wait goes first. Mods that do not use the kit are not counted, and neither is a loop a mod starts on its own.

Hook handlers get at most half of what is left; steps keep the other half, so a busy hook cannot starve them.

The limits are in [`Kit.LIMITS`](#limits).

## Events

### `M:OnWorld(fn)`

`fn()` runs after each world change: loading a save, going back to the main menu, travelling between maps. Engine objects from the old world are gone by then, so this is where a mod drops what it remembered about them.

### `M:OnPlayer(fn)`

`fn(pawn)` runs when the local player's pawn appears or changes: first spawn, respawn after death, a new world.

### `M:OnSettings(fn)`

`fn(key, newValue, oldValue)` runs for every setting whose value changed, from the menu, the launcher or a hand edit of `config.ini`. `config` already holds the new value when it runs.

## Hooks

### `M:Hook(path, fn, opts)`

Calls `fn(ctx, ...)` every time the engine runs the function at `path`, for example `"/Game/SurvivalGameKitV2/Blueprints/Characters/BP_SGKMasterCharacter.BP_SGKMasterCharacter_C:SGK Damage"`. Parameters arrive as UE4SS wrappers: call `:get()` on them.

`fn` runs **inside** the engine call. Read what you need and return.

When it runs depends on the kind of function, and UE4SS decides that, not the kit:

| Function | `fn` runs | `opts.post = true` |
|---|---|---|
| Blueprint (any path that does not start with `/Script/`) | always **after** the function has run | changes nothing: still after |
| Native (`/Script/...`) | **before** the function; `param:set(v)` changes what it receives | after the function |

So a Blueprint hook cannot stop or change the call it watches. Until 2.1 `opts.post = true` on a Blueprint function registered a handler that UE4SS never called.

**When the hook goes on.** Registering a hook on a function that is not in memory makes UE4SS search every object, and that search can crash the game while it loads. So the kit registers only when the function's class is known to be loaded:

- native functions at once;
- a Blueprint function at the mod's next tick (within 50 ms) after the first object of its class appears; the kit waits with `NotifyOnNewObject`, which costs no lookup;
- if the class was loaded before the mod asked, it never announces itself: the kit looks it up at once when the player is in a world, otherwise 15 s later, then at doubling intervals up to 5 minutes. When the class really is not loaded, each of these lookups is itself a miss: a few per session instead of one every 2 s, not zero.

A hook whose class is loaded but whose function name is wrong is tried 3 times, then dropped with the log line `hook not set: <path>`. `M.hooks[i].bound` tells whether a hook is on. Because the hook goes on shortly after the first object appears, it misses calls made in that object's first moments (a widget's `Construct`).

### `M:OnHook(path, capture, handler)`

The safe way to do real work in response to an engine call. `capture(ctx, ...)` runs inside the call and returns plain values: numbers, strings, object paths. `handler(...)` gets those values on the next tick, outside the call, protected by `M:Run`.

```lua
M:OnHook(DAMAGE, function(ctx, amount)
    return amount:get()                       -- inside the call: read, return
end, function(amount)
    if amount > 50 then ShakeCamera() end     -- next tick: free to spawn, load, trace
end)
```

When `capture` returns nothing, the call is dropped. Up to 256 calls wait in the queue; past that the oldest are dropped and the log says so once. `handler` always runs after the function, whatever its kind. See [safety.md](safety.md) for why this split matters.

## Keys

### `M:OnKey(key, fn, mods) -> ok`

Runs `fn()` on the next tick after the key is pressed. Several presses within one tick count as one. `key` is a UE4SS key name (`"F6"`, `"K"`, `"NUM_FIVE"`). `mods` can hold `ctrl`, `shift`, `alt`:

```lua
M:OnKey("F6", ToggleThing)
M:OnKey("K", Reload, { ctrl = true })
M:OnKey({ setting = "Key", default = "F6" }, ToggleThing)   -- key name from config.Key
```

An unknown key name is logged and not bound; `OnKey` returns false. A key read from a setting is read once, at the call.

## Data files

### `M:Data(name) -> store`

A small key-value file, `Mods/<mod>/data_<name>.txt`, for things a mod remembers between sessions. `name` takes letters, digits, `_` and `-`.

| | |
|---|---|
| `store:Get(key, default)` | the value or `default` |
| `store:Set(key, value)` | string, number, boolean, or nil to delete; keys cannot contain `=` or line breaks. Numbers are kept to 4 decimals |
| `store:Keys()` | sorted list of keys |
| `store:Save()` | writes the file if anything changed; returns true on success |

The file is replaced in one step (written to a temporary file, then renamed), so a crash during a save leaves the old file. If the game dies between the two renames, only the `.bak` copy is left, and the kit reads that one. All stores of a mod are also saved on every world change. The whole file is rewritten on each save: keep it to hundreds of keys, not tens of thousands.

## Settings object

`M.Settings`, made by `Kit.Mod` from `opts.config` and `opts.settings`. Most mods never touch it.

| | |
|---|---|
| `M.Settings:Get(key)` | same as `config[key]` |
| `M.Settings:Set(key, value)` | writes to `config.ini`; the mod sees it on the next tick, other readers within 2 s |
| `M.Settings:Reset(key)` | back to the default; without `key`, every declared setting. Returns how many changed |

## Languages

| | |
|---|---|
| `Kit.Lang()` | the player's language code: `"ru"`, `"en"`, `"de"`... The language set in `ue4ss/Mods/MiseryMenu/lang.txt` if there is one, else the game's. Read at most every 5 s |
| `Kit.Text(t)` | `t` if it is a string; for a table `{ ru = ..., en = ... }`, the text in `Kit.Lang()`, else English, else any |

```lua
local HELLO = { ru = "Сохранено", en = "Saved" }
M.Log(Kit.Text(HELLO))
```

Titles, descriptions and settings take translation tables directly; see [settings.md](settings.md#languages).

## Game

All of these return nil when the object is not there. The world and the controller are read from the engine object (`Engine.GameViewport.World`, then `GameplayStatics:GetPlayerController`), with no object search; the controller is kept for up to a second while it is valid and the world is the same. Pawn, HUD, inventory and camera are read from the controller on every call. If the engine route does not work, the kit falls back to the old search and logs `found by object search` once.

| | |
|---|---|
| `Kit.World()` | the current world |
| `Kit.PC()` | the local player controller |
| `Kit.Controllers()` | every player controller this machine has: all players on the host, only the local one on a guest |
| `Kit.Pawn()` | the local player's character; nil in menus, on loading screens and while dead |
| `Kit.HUD()` | the player's HUD widget (`PlayerHUD` on the controller) |
| `Kit.Inventory()` | the player's inventory component (on the controller, not on the pawn) |
| `Kit.Stat(name)` | `current, max` of a survival stat of the local player, or nothing without a player. Names: `Health`, `Stamina`, `Hunger`, `Thirst`, `Radiation`, `Insanity` |
| `Kit.InventoryClosed()` | true when the inventory screen is closed, false when open, nil without a player |
| `Kit.Camera(pawn)` | the first-person camera component; `pawn` defaults to `Kit.Pawn()`. For a pawn without a `FirstPersonCamera` property the camera is searched once and kept |
| `Kit.Trace(ctx, from, to, ignore, complex)` | line trace on the Visibility channel; the hit result or nil. `ignore` is a list of actors |
| `Kit.Role()` | what this machine is: `"solo"` (no network game), `"host"` (it is the server, with or without guests), `"guest"`, or nil while it cannot be told (loading, no local controller yet). From the engine's `IsServer` / `IsStandalone` |
| `Kit.NetMode()` | who else is here: `"guest"`, `"host"` (this machine is the server **and** another player is connected) or `"solo"` (nobody else: single player, or a host still alone; also when it cannot be told). Kept as it was in 2.0; for "am I the server" use `Kit.Role()` |
| `Kit.IsHost()` | true on the host and in single player: this machine decides the game state |
| `Kit.IsGuest()` | true when joined to someone else's game |
| `Kit.Focused()` | true while the game window is in front, false when the player alt-tabbed or minimized it, nil when unknown (`focus.dll` missing). Asks Windows through `shared/MiseryKit/focus.dll`; source in `tools/focus` |
| `Kit.V(o)` | true when `o` is a live engine object. Never raises: nil, numbers, strings and a hook parameter that was not unwrapped with `:get()` are false. It says the object was not freed; an actor that is being destroyed can still be "valid" for a moment |

## Items and players

Added in 2.2 for cheat-style mods. None of these raises: an answer that cannot be given is nil, false or 0. Changing inventories, moving, damage and kicking only work on the host.

| | |
|---|---|
| `Kit.Fields(struct)` | the real field names of a game struct, `{ Amount = "Amount_5_62DB...", ... }`; use `item[f.Amount]`. `struct` is a name like `"S_InvItem"` from `/Game/SurvivalGameKitV2/Blueprints/Other/Structs/` |
| `Kit.ItemRow(id)`, `Kit.ItemName(id)` | the item table row of an id (fields through `Kit.Fields("S_ItemDetails")`), the name the game shows |
| `Kit.NewItem(id, amount)` | an item made by the game's own factory (a gun comes with its magazine and attachment slots); host only. `Kit.Item(id, amount, durability)` is a bare struct for when the factory is missing |
| `Kit.CarriedInventories(inv)`, `Kit.CountItem(list, id)` | the player's inventory and the ones inside worn bags; how many of an id a list of inventories holds |
| `Kit.TopUpStacks(inv, want, id)` | keeps at least `want` of one item in an inventory (raises stacks in place, adds new ones); for magazines: the rounds a gun fires are these stacks |
| `Kit.SetHeldDurability(inv, value)` | durability of the item in the hands; false when nothing is held |
| `Kit.DropItemAt(inv, item, at)` | the item as a world item on the ground, at `at` when given |
| `Kit.PawnOf(inv)`, `Kit.Players(out)` | the pawn that owns a player inventory; every player as `{ inv, pawn, name, isLocal }` (the host sees all, a guest only itself) |
| `Kit.PawnView(pawn)` | eye position and unit view direction |
| `Kit.LineHit(from, to, ignore, complex)` | where a line first meets something, as plain `{X,Y,Z}` (and the hit struct); nil when free |
| `Kit.NavPoint(at, reach)` | the nearest navigation mesh point within the `reach` box |
| `Kit.MovePlayer(pawn, to)`, `Kit.Damage(target, amount, by, causer)`, `Kit.Kick(inv)` | teleport, hurt (returns the damage dealt), kick |
| `Kit.WeatherManager()` | the weather manager: `["Current Time"]` (hour x 100), `["Actual Season"]`, `["Toggle Change Weather"]`... |
| `Kit.Notify(inv, text, warning)` | the game's toast for that player (nil = this one) |

## Lookups

| | |
|---|---|
| `Kit.Find(path)` | `StaticFindObject` with a memory for misses (below) |
| `Kit.Asset(path)` | an asset by its path, loading it if needed: asset registry first, then `LoadAsset`, then `Kit.Find`. A failure is not retried for 10 s |
| `Kit.Static(path)` | an object that lives as long as the game (default objects, classes); cached while valid |
| `Kit.Class(path)` | the same, for classes |
| `Kit.GS()`, `Kit.KSL()`, `Kit.KML()`, `Kit.KMatL()`, `Kit.WBL()` | GameplayStatics, KismetSystemLibrary, KismetMathLibrary, KismetMaterialLibrary, WidgetBlueprintLibrary |
| `Kit.PathOf(o)` | the object's path, for logs and for finding a long-lived object again. Not for actors and components of the level: looking those up by path is slow even when they exist and a miss once they are gone |

**Why the miss memory.** In UE4SS, `StaticFindObject` on a path that does not exist walks every object in memory (about 2 ms) without any lock, while the engine's loading and garbage-collection threads may be changing those objects. All seven crash dumps we analysed ended in that walk. `Kit.Find` remembers a miss for `Kit.MISS_HOLD` seconds (10) and returns the same invalid handle without asking the engine. Each missed path is logged once (`lookup miss (object scan)`). A lookup that succeeded but took 2 ms or more is logged as `slow lookup (scan?)`: that happens with nested paths (an actor or component inside a level), and whether it is the same unsafe walk is not known, so treat it as something to remove. Loading the kit also points the global `StaticFindObject` at `Kit.Find` in that mod's Lua state, so older code gets the protection too.

## Math

| | |
|---|---|
| `Kit.Clamp(x, lo, hi)` | |
| `Kit.Lerp(a, b, k)` | `k` is clamped to 0..1 |
| `Kit.Wrap(deg)` | an angle into -180..180 |
| `Kit.Dist(a, b)` | distance between two vectors (`X`, `Y`, `Z`) |
| `Kit.Approach(cur, target, halfLife, dt)` | moves `cur` toward `target`; after `halfLife` seconds half the gap is closed, at any frame rate |

## Co-op

`Kit.Net(M)` sends text from the host to every guest. See [networking.md](networking.md).

## Lens

`Kit.Lens(hud)` and `Kit.LensCanvas(hud)` return a canvas on the HUD whose contents bend with the bodycam lens, so a mod's widgets match the scene. They need the lens material from the BetterSnow pak. Without it, `Kit.LensCanvas` returns the plain HUD canvas and `Kit.Lens` returns nil.

## Limits

`Kit.LIMITS` can be changed by a mod for itself (each mod has its own copy; the frame budget each mod applies is its own number, the time used is shared):

| | default | |
|---|---|---|
| `errors` | 10 | errors before a step or hook is switched off |
| `slowMs` | 40 | a run longer than this counts as slow |
| `slowRuns` | 8 | slow runs in a row before the step is switched off |
| `instructions` | 5 000 000 | Lua instructions in one run before it counts as an endless loop |
| `budgetMs` | 6 | step time per frame for all kit mods together; later steps wait for the next tick |
| `queue` | 256 | waiting `OnHook` calls kept per mod |
| `hookTries` | 3 | failed registrations of a hook whose class is loaded before it is dropped |
| `hookProbe` | 15 | seconds before a Blueprint class that did not announce itself is looked up; doubles up to 300 |
| `netBytes` | 16 000 000 | characters of `Kit.Net` messages a mod may send per session |

## Low level

Used by the menu and the launcher, and by mods that manage another mod's settings.

| | |
|---|---|
| `Kit.VERSION`, `Kit.VERSION_TEXT` | `210`, `"2.1.0"` |
| `Kit.ModsDir` | the `Mods` folder as `io.open` can reach it: `"ue4ss/Mods"` or a full path |
| `Kit.Mods` | the mods made in this Lua state |
| `Kit.Config.Describe(path)` | a `config.ini` as the menu sees it: title, description, version, settings |
| `Kit.Config.WriteValue(path, key, value)` | changes one value, keeps comments, tells every mod to re-read |
| `Kit.Config.ReadValues(path)` | all `key=value` pairs |
| `Kit.Config.Reset(dir, key)` | copies values back from `config.default.ini` |
| `Kit.Config.WriteText(path, text)` | writes a file atomically |
| `Kit.Shared(key)`, `Kit.SetShared(key, value)` | UE4SS shared variables, the one channel between mods' Lua states |
| `Kit.Print(text)` | a log line without the mod's name |
