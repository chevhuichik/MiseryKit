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
| `needs` | lowest kit version the mod works with: `200` is 2.0.0 |
| `tickMs` | tick interval in milliseconds, default 50 |
| `debug` | `true` prints `M.Debug` lines |

If the installed kit is older than `needs`, `Kit.Mod` logs one line and returns a stand-in: its methods do nothing and return the stand-in again, and `Get` returns its default. The usual calls in `main.lua` go through without errors and the mod stays off. MiseryKit 1.x does not know `needs` and ignores it.

If the same mod name is already running from another folder (an old manual copy next to the Workshop one), the log says so.

| Field | |
|---|---|
| `M.name`, `M.title` | as given |
| `M.Dir` | `"ue4ss/Mods/<name>"`, relative to the game's working folder; use it with `io.open` |
| `M.Log(text)` | writes `[name] text` to the UE4SS log |
| `M.Debug(text)` | same, only when `opts.debug` is true |
| `M.Settings` | the [settings object](#settings-object) |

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
- before the run, the step's name is written to `step.txt`; after it, `idle`.

Hook handlers (`M:OnHook`) are protected the same way and logged on error, but not switched off for being slow. World, player, settings and key handlers are protected and logged, never switched off. If one of them can fail every time, guard it yourself.

Hook handlers get at most half of the tick budget; steps keep the other half, so a busy hook cannot starve them.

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

`fn` runs **inside** the engine call. Read what you need and return. `opts.post = true` runs it after the function instead of before.

A path whose Blueprint is not loaded yet (most of the game's are not loaded in the main menu) is tried again every 2 seconds until it binds.

### `M:OnHook(path, capture, handler)`

The safe way to do real work in response to an engine call. `capture(ctx, ...)` runs inside the call and returns plain values: numbers, strings, object paths. `handler(...)` gets those values on the next tick, outside the call, protected by `M:Run`.

```lua
M:OnHook(DAMAGE, function(ctx, amount)
    return amount:get()                       -- inside the call: read, return
end, function(amount)
    if amount > 50 then ShakeCamera() end     -- next tick: free to spawn, load, trace
end)
```

When `capture` returns nothing, the call is dropped. Up to 256 calls wait in the queue; past that the oldest are dropped. See [safety.md](safety.md) for why this split matters.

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

All of these look the object up again on every call and return nil when it is not there. None of them is cached across ticks.

| | |
|---|---|
| `Kit.World()` | the current world |
| `Kit.PC()` | the local player controller |
| `Kit.Pawn()` | the local player's character; nil in menus, on loading screens and while dead |
| `Kit.HUD()` | the player's HUD widget (`PlayerHUD` on the controller) |
| `Kit.Inventory()` | the player's inventory component |
| `Kit.InventoryClosed()` | true when the inventory screen is closed, false when open, nil without a player |
| `Kit.Camera(pawn)` | the first-person camera component; `pawn` defaults to `Kit.Pawn()` |
| `Kit.Trace(ctx, from, to, ignore, complex)` | line trace on the Visibility channel; the hit result or nil. `ignore` is a list of actors |
| `Kit.NetMode()` | `"solo"`, `"host"` or `"guest"` |
| `Kit.IsHost()` | true on the host and in single player |
| `Kit.IsGuest()` | true when joined to someone else's game |
| `Kit.V(o)` | true when `o` is a live engine object; safe on nil, numbers and booleans |

## Lookups

| | |
|---|---|
| `Kit.Find(path)` | `StaticFindObject` with a memory for misses (below) |
| `Kit.Asset(path)` | an asset by its path, loading it if needed: asset registry first, then `LoadAsset`, then `Kit.Find`. A failure is not retried for 10 s |
| `Kit.Static(path)` | an object that lives as long as the game (default objects, classes); cached while valid |
| `Kit.Class(path)` | the same, for classes |
| `Kit.GS()`, `Kit.KSL()`, `Kit.KML()`, `Kit.KMatL()`, `Kit.WBL()` | GameplayStatics, KismetSystemLibrary, KismetMathLibrary, KismetMaterialLibrary, WidgetBlueprintLibrary |
| `Kit.PathOf(o)` | the object's path, to find it again later instead of holding it |

**Why the miss memory.** In UE4SS, `StaticFindObject` on a path that does not exist walks every object in memory. Once per frame, that is a freeze; on some objects, a crash. `Kit.Find` remembers a miss for `Kit.MISS_HOLD` seconds (10) and returns the same invalid handle without asking the engine. Each missed path is logged once. Loading the kit also points the global `StaticFindObject` at `Kit.Find` in that mod's Lua state, so older code gets the protection too.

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

`Kit.LIMITS` can be changed by a mod for itself (each mod has its own copy):

| | default | |
|---|---|---|
| `errors` | 10 | errors before a step or hook is switched off |
| `slowMs` | 40 | a run longer than this counts as slow |
| `slowRuns` | 8 | slow runs in a row before the step is switched off |
| `instructions` | 5 000 000 | Lua instructions in one run before it counts as an endless loop |
| `budgetMs` | 6 | step time per tick; later steps wait for the next tick |
| `queue` | 256 | waiting `OnHook` calls kept per mod |

## Low level

Used by the menu and the launcher, and by mods that manage another mod's settings.

| | |
|---|---|
| `Kit.VERSION`, `Kit.VERSION_TEXT` | `200`, `"2.0.0"` |
| `Kit.Config.Describe(path)` | a `config.ini` as the menu sees it: title, description, version, settings |
| `Kit.Config.WriteValue(path, key, value)` | changes one value, keeps comments, tells every mod to re-read |
| `Kit.Config.ReadValues(path)` | all `key=value` pairs |
| `Kit.Config.Reset(dir, key)` | copies values back from `config.default.ini` |
| `Kit.Config.WriteText(path, text)` | writes a file atomically |
| `Kit.Shared(key)`, `Kit.SetShared(key, value)` | UE4SS shared variables, the one channel between mods' Lua states |
| `Kit.Print(text)` | a log line without the mod's name |
