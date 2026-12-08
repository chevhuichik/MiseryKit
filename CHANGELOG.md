# Changelog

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
