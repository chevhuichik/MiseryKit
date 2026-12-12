# Changelog

## 2.2.0 (2026-12-12)

Added:
- `Kit.UI` (`shared/MiseryKit/ui.lua`): game-style windows and controls for every mod, with the look of the mods menu (the game's plate, button, switch, slider and bar textures) and the mods menu's click mechanism (a transparent game button under each clickable, engine slider) plus a small mouse layer for hover and wheel. Window with title, CLOSE and drag; fold/unfold sections; label, button (with a key hint), toggle, slider, text/search field, scrollable list (wheel, scroll bar, pager), grid of cells with hover and click callbacks and tooltips, segmented bar (StatusBar's texture), icon from a PNG in the mod folder. One input layer: polls the mouse once per frame, hit-tests registered rectangles by z-order and gives hover, press, click, drag, wheel and focus. Windows go on the HUD canvas in game and the main menu's canvas on the title screen; widgets are built a few per tick; everything is removed on unload. Texts are `{ ru, en }`. See `docs/ui.md`.
- `Kit.UI.Style`: the palette, textures and brush helpers shared with the mods menu (which now uses them). `:Buttons`, `:Show`, section `onToggle`, list `onHover`. Icons ask for full mips and keep their aspect.
- Items and players (`items.lua`, `actors.lua`): `Kit.Fields`, `Kit.ItemRow`, `Kit.ItemName`, `Kit.NewItem`, `Kit.Item`, `Kit.CarriedInventories`, `Kit.CountItem`, `Kit.TopUpStacks`, `Kit.SetHeldDurability`, `Kit.DropItemAt`, `Kit.PawnOf`, `Kit.Players`, `Kit.PawnView`, `Kit.LineHit`, `Kit.NavPoint`, `Kit.MovePlayer`, `Kit.Damage`, `Kit.Kick`, `Kit.WeatherManager`, `Kit.Notify`: what a cheat-style mod needs, so it no longer depends on another framework. See `docs/api.md`.
- `Kit.VERSION` 220.

Fixed:
- `Kit.Lang()` reads the game's language from `%LOCALAPPDATA%\MISERY\Saved\Config\Windows\GameUserSettings.ini` when the engine still says "en" (the game applies the saved language late, and a copy next to the game can be stale).
- Closing a window while the player is dead leaves input to the death screen, so the respawn key keeps working.

Status: tested in game through the Cheat Menu mod (window, tabs, lists, buttons, sliders, items, ammo). The mods menu looks and works as before; it now takes its colours and textures from `Kit.UI.Style`.

## 2.1.0

A pass over the core against what UE4SS 4.0 and the engine really do (read from the UE4SS source at the installed version and from our crash dumps). Mods written for 2.0 run unchanged.

Fixed:
- `M:Hook(path, fn, { post = true })` on a Blueprint function never called `fn`: UE4SS ignores the "after" callback for Blueprint functions. A Blueprint hook always runs after the function, with or without `post`; `post` only matters for native (`/Script/`) functions. The docs said hooks run "before" by default, which is true for native functions only.
- A hook on a Blueprint that was not loaded was registered again every 2 s. Each try is an object lookup that misses inside UE4SS, the kind our crash dumps end in, and it went on for as long as the main menu was open. The kit now waits for the class's first object (`NotifyOnNewObject`, no lookup) and registers once. A class that was loaded before the mod asked is looked up at once in a world, otherwise after 15 s, then at doubling intervals up to 5 minutes. A wrong function name is dropped after 3 tries with a log line instead of being tried forever.
- The 6 ms step budget was per mod, while all mods' timers run inside the same frame. It is now one budget for all kit mods, kept in two shared numbers (frame, milliseconds used). Each mod still runs one waiting hook handler and one due step in a spent frame.
- `Kit.World()` and `Kit.PC()` went through `UEHelpers`, which in UE4SS 4.0 searches all objects on every call; every mod did that every tick. They now read `Engine.GameViewport.World` and call `GameplayStatics:GetPlayerController`, with no search. The local controller is kept for up to a second while valid and in the same world. On a host the local controller is taken even when it is not the first one. If the engine route fails the old search is used and the log says so once.
- `Kit.NetMode()` and `Kit.Net` listed players with `FindAllOf`; they ask the engine for the controllers instead.
- `Kit.Camera()` repeated its search over all cameras on every call for a pawn without a `FirstPersonCamera`; the answer is kept per pawn.
- `Kit.V(param)` on a hook parameter that was not unwrapped with `:get()` could raise; it returns false.
- The tick loop's handle was dropped and nothing could stop a mod. `M:Stop()` cancels it; the kit sets `ModRef.OnUnload` so a restart or hot reload of a mod stops its tick, runs `M:OnUnload` handlers and saves its data.
- Mod folders were always `ue4ss/Mods/...` relative to the folder the game was started in. When that folder is not there, the kit uses the folder it was loaded from, and a mod folder that cannot be written is reported in the log instead of silently losing `step.txt`.
- The mods menu built its main-menu button inside the menu's `Construct` hook; it now does so on the next frame.

Added:
- `Kit.Focused()`: true while the game window is in front, false when the player switched away or minimized it, nil when it cannot be told. The engine shows scripts nothing about focus, so the kit ships a 10 KB helper, `shared/MiseryKit/focus.dll` (source in `tools/focus`, about 30 lines of Rust, imports only two Windows calls). Without the file everything else in the kit works as before.
- `Kit.Role()`: `"solo"`, `"host"`, `"guest"` or nil, from the engine's `IsServer` / `IsStandalone`. A host with no guests yet is `"host"`. `Kit.NetMode()` keeps its 2.0 answers (that host is `"solo"` there) and its doc now says what it measures.
- `Kit.Stat(name)`: current and maximum of a survival stat (`Health`, `Stamina`, `Hunger`, `Thirst`, `Radiation`, `Insanity`).
- `Kit.Controllers()`, `M:OnUnload(fn)`, `M:Stop()`, `Kit.ModsDir`.
- The first run of a step over 40 ms is logged; a full hook queue is logged once.
- `Kit.Net` counts what a mod sends and stops at `Kit.LIMITS.netBytes` (16 MB per session) with a log line: every new message text stays in the engine's name table, on the host and on every guest, until the game exits.

Changed:
- `step.txt`: inside the scheduler `idle` is written once per tick, not after every step; outside it (hooks, `M:Run`) nothing changed. One mark costs about 4 microseconds (measured), so the marker stays on.
- `docs/safety.md`, `docs/api.md` and the comments in `find.lua` and `game.lua` no longer say that a lookup that finds is always fast and safe (nested paths were slow even when found), that a miss costs tens of milliseconds (about 2.3 ms; the danger is the unlocked walk), or that a stale handle is what crashed the old code (every analysed dump was a lookup miss; `IsValid` is safe on a stale handle).

Status: all of the above passes the tests outside the game (`python tests/run.py`) and has not been run in the game yet.

## 2.0.0

The kit is split into modules (`shared/MiseryKit/*.lua`) and no longer needs ModdingFramework for anything.

Added:
- Settings are declared in `Kit.Mod(name, { config, settings })`. The kit writes `config.ini` and `config.default.ini`, keeps `config` in step with the file, and calls `M:OnSettings` handlers on changes. The mods menu reads and writes through the kit instead of ModConfigLib.
- `M:OnHook(path, capture, handler)`: read inside the hook, work on the next tick.
- Per-tick time budget for steps (`Kit.LIMITS.budgetMs`, 6 ms), with the order rotating so no step waits forever.
- `M:OnPlayer`, `M:OnKey`, `M:Data`, `M:After`, `M:OnSettings`, `step:Off()` / `step:On()`.
- `Kit.Pawn`, `Kit.HUD`, `Kit.Inventory`, `Kit.InventoryClosed`, `Kit.Camera`, `Kit.NetMode`, `Kit.IsGuest`, `Kit.Clamp`, `Kit.Lerp`, `Kit.Wrap`, `Kit.Dist`, `Kit.Approach`.
- Texts in several languages: `title`, `description`, `label`, `help` and `category` take `{ ru = ..., en = ... }`. Translations are stored as `; @tr` lines in `config.ini`; older readers ignore them. `Kit.Lang()` and `Kit.Text(t)` for a mod's own texts.
- The mods menu follows the game's language; `MiseryMenu/lang.txt` overrides it.
- A tick that raises an error is caught and logged; it no longer leaves the game loop.
- `Every` and `After` check their arguments at the call; the name may be left out.
- Hook handlers get at most half of the tick budget, so steps keep running while hooks are busy.
- A half-written `config.ini` (an editor saving in place) no longer resets the missing keys to defaults.
- After a crash between the two renames of a save, the `.bak` copy is read.
- `needs` in `Kit.Mod`: a mod that needs a newer kit stays off with one log line.
- A warning when the same mod runs from two folders.
- Tests that run the kit and the examples outside the game (`tests/run.py`).

Changed:
- `Kit.Find` keeps the global `StaticFindObject` guarded in every mod that loads the kit, logs each missed path once, and flags lookups that were slow even though they succeeded.
- A hook whose Blueprint loads later is now tried on the next tick after it is added, then every 2 s.
- Finished `M:After` steps are removed instead of piling up.

Removed: `shared/MiseryCfg.lua`, the 1.x settings helper. The kit reads and writes settings itself.

Kept for mods written for 1.x: `Kit.Mod` with `config` and `settings`, `M:Every`, `M:Hook`, `M:OnWorld`, `M:Run`, `Kit.Net`, `Kit.Lens`, `Kit.Trace` and the other 1.x functions work as before.

## 1.0.0

First release, together with the mods menu.
