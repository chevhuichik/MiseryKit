# Kit.UI: windows and controls

`Kit.UI` builds game-style windows from the game's own textures (the look of the mods menu) and handles the mouse itself. Added in 2.2.0. Not seen in the game yet; see "Limits" at the end.

```lua
local Kit = require("MiseryKit")
local C = { Enabled = true, Strength = 50 }
local M = Kit.Mod("MyMod", { config = C })

local win = Kit.UI.Window(M, { id = "main", title = { ru = "МОЙ МОД", en = "MY MOD" }, w = 420 })
win:Button({ ru = "ПРИВЕТ", en = "HELLO" }, function() M.Log("hello") end, { hint = "F6" })
win:Toggle({ ru = "Включено", en = "Enabled" }, C.Enabled, function(self, value) C.Enabled = value end)
win:Slider({ ru = "Сила", en = "Strength" }, { min = 0, max = 100, step = 5, value = C.Strength },
    function(self, value, final) C.Strength = value end)          -- final = true when the mouse button is released

M:OnKey("F6", function() win:Flip() end)
```

Every text is a string or `{ ru = ..., en = ... }` (the kit's language). The window grows with its content; `h` fixes it.

## Window

`Kit.UI.Window(M, opts) -> win` (the same `id` returns the same window).

| `opts` | |
|---|---|
| `id` | required, unique in the mod |
| `title`, `w`, `h`, `x`, `y` | `w` 420; without `h` the height follows the content; without `x`/`y` centred |
| `close` | `false` hides the CLOSE button |
| `drag` | `false` locks the window (drag by the title bar) |
| `cursor` | `false`: the window does not take the mouse (a HUD overlay); default `true` |
| `onClose(win, why)` | `why`: `"button"`, `"code"`, `"game"` (Esc menu or inventory took the screen) |

`win:Open()`, `win:Close()`, `win:Flip()`, `win:IsOpen()`, `win:Destroy()`. While a window with `cursor` is open the kit shows the mouse and stops the camera turning (counted across all kit mods, given back when the last one closes). Windows have a z-order: pressing one raises it. `Kit.UI.Typing()` is true while a text field has the keyboard; ignore your own hotkeys then.

## Controls

Each returns an item with the methods listed. Everything is also available on a section object (below).

| Call | Notes |
|---|---|
| `win:Label(text, { size, color, face, h })` | wrapping text; `:SetText(t)`. Height is estimated from the length unless `h` is given |
| `win:Button(text, fn, { hint, w, size })` | `hint` = grey key hint at the right (`"F6"`); `:SetText`, `:SetEnabled(bool)` |
| `win:Toggle(text, value, fn)` | the game's switch picture; `fn(self, value)`; `:Get()`, `:Set(v, fire)` |
| `win:Slider(text, { min, max, step, value, unit }, fn)` | the engine slider with the game's track and handle (polled); `fn(self, value, final)`; wheel over it steps; `:Get()`, `:Set(v)` |
| `win:Field({ text, hint }, fn)` | text/search field (EditableText); `fn(self, text)` while typing; `:GetText()`, `:SetText(t)` |
| `win:List({ rows, rowH }, fn)` | scrollable list; `:SetItems({ "a", { text = "b" } })`, `:Select(i)`, `:Scroll(n)`; `fn(self, index, item)`. Mouse wheel, draggable bar and a pager (`<` `>` and `a-b / n`) |
| `win:Grid({ cols, rows, cell, gap, skin, onHover }, fn)` | inventory-style cells; `:Set(i, { icon, count, tint, bg, tip })`, `:Clear([i])`; `fn(self, index, col, row, data)`; `tip` shows as a tooltip after 0.35 s of hovering |
| `win:Bar({ label, value, color })` | segmented progress bar (the game's StatBar texture, as StatusBar); `:Set(v 0..1, color)` |
| `win:Icon(src, { size, tint })` | `src` = PNG inside your mod folder (`"icons/x.png"`) or a game texture path (`"/Game/..."`); `:Set(src)` |
| `win:Section(title, { folded })` | returns `section, header`. Click on the header folds; items added through `section:Button(...)` etc. fold with it. `header:Fold(bool)` |
| `win:Space(h)` | gap |

## How it works (for the curious)

- Input: clicks come from the game itself. Every clickable (button, row of buttons, toggle, section header, list row, grid cell, title bar, CLOSE) has a transparent clone of `BP_MenuButton`; the hook on its click event (the way the mods menu works) runs the callback in the next 50 ms step. The title clone's `IsPressed()` drags the window. Sliders are the engine's `Slider`, polled five times a second (moving: value follows, still for one poll: final). `Kit.UI.Input` (plain Lua rectangles per window with z-order) is fed once per frame by `Kit.UI.Read()` and only serves hover, wheel and, until the click hook is bound, a polled-click fallback. `Kit.UI.SetReader(fn)` replaces the reader (`fn() -> x, y, down, wheel`) in tests. `Kit.UI.Style` exports the palette, textures, `Face`, `Paint`, `Skin`, `Brush`, `Flat`; the mods menu uses them too.
- Icons: streamed textures sit at a low mip, so `:Icon` calls `SetForceMipLevelsToBeResident(30, 0)` before the brush and every 20 s while shown; it draws a plain image in the texture's own aspect, white, whole pixels. Texts and parts are placed at whole pixels.
- Widgets only look: plain Border, Image, TextBlock, ProgressBar. Fonts and brushes are written field by field before a widget enters the tree (never `SetFont`/`SetStyle`/`SetBrush`, which crashed the game). Widgets are made a few per 50 ms tick (`Kit.UI.PerTick`, within the kit's frame budget), so a big grid appears over a few ticks.
- Where: the HUD canvas in game, the main menu's canvas on the title screen. After a level change the windows are built again by themselves.
- Unload (`ModRef.OnUnload`, restart, hot reload): all windows are removed from the screen, the per-frame loop is cancelled, the mouse is given back.

## Limits

- Everything above passes the offline tests (`python tests/run.py`, `tests/test_ui.lua`) and has not been run in the game. Possible differences in the game: the mouse button and wheel readers (see `Kit.UI.Read`), the transparent button used as "mouse down", plate and text positions.
- Mouse clicks inside a window may also reach the game (a click on a plate is not consumed by it); `cursor = true` stops the camera, not the fire button.
- The mods menu (`MiseryMenu.lua`) is not built on Kit.UI yet: it keeps its own widgets and the game's button hook. `Kit.UI.Style` holds the same textures and colours.
- One mod = one Lua state: windows of different mods do not know each other's z-order. They share the mouse (the cursor count) only.
