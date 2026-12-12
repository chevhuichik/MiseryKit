-- Kit.UI: game-style windows and controls for every mod, built at run time from the game's own textures (the look of
-- the mods menu), with one input layer of our own. See docs/ui.md.
--
--   local win = Kit.UI.Window(M, { id = "demo", title = { ru = "ДЕМО", en = "DEMO" }, w = 420 })
--   win:Button({ ru = "ПРИВЕТ", en = "HELLO" }, function() M.Log("hi") end, { hint = "F6" })
--   win:Toggle("Enabled", C.Enabled, function(v) C.Enabled = v end)
--   win:Slider("Strength", { min = 0, max = 100, step = 5, value = C.Strength }, function(v, final) C.Strength = v end)
--   win:Open()
--
-- Layers: (1) pure Lua: rectangles, z-order, hover / press / click / drag / wheel / focus (UI.Input, tested offline);
-- (2) widgets: plain UMG pieces (Border, Image, TextBlock, ProgressBar, EditableText) that only look; (3) the reader
-- UI.Read(): mouse position, button and wheel, polled once per frame while a window is open.
-- Safety rules kept from MiseryMenu: fonts, brushes and styles are written field by field before a widget enters the
-- tree (never SetFont / SetStyle / SetBrush); every widget handle is checked with Kit.V where it is used; assets are looked
-- up again in each build tick and never kept; all handles are dropped on a world change and rebuilt on demand.
return function(Kit)
    local V = Kit.V
    local UI = { windows = {}, queue = {}, dirty = {}, zTop = 0, Version = 2, actions = {}, clicks = {} }
    Kit.UI = UI

    -- ------------------------------------------------------------------ look (the same textures and palette as MiseryMenu)
    local WP, TEX, FONTS = "/Game/SurvivalGameKitV2/Blueprints/Widgets/", "/Game/Textures/GUI/", "/Game/Blueprints/ThirdPerson/Widgets/Fonts/"
    local St = {
        WP = WP, TEX = TEX, FONTS = FONTS,
        BUTTON = WP .. "BP_MenuButton.BP_MenuButton_C",
        MAIN_CONSTRUCT = WP .. "BP_MainMenu.BP_MainMenu_C:Construct",
        CLICK = WP .. "BP_MenuButton.BP_MenuButton_C:BndEvt__RootButton_K2Node_ComponentBoundEvent_0_OnButtonClickedEvent__DelegateSignature",
        PLATE = TEX .. "IngameMenu/T_IngameMenu_4.T_IngameMenu_4",
        BODY_FONT = FONTS .. "Oldtimer-GOPpg_Font.Oldtimer-GOPpg_Font",
        TITLE_FONT = FONTS .. "Capture_it_Font.Capture_it_Font",
        SW_ON = TEX .. "GameSettings/T_GameSettings_2.T_GameSettings_2",
        SW_OFF = TEX .. "GameSettings/T_GameSettings_3.T_GameSettings_3",
        TRACK = TEX .. "Control/T_ControlsSettings_2.T_ControlsSettings_2",
        THUMB = TEX .. "Control/T_ControlsSettings_3.T_ControlsSettings_3",
        REBAR = TEX .. "ItemToolTip/T_ItemTooltip_6.T_ItemTooltip_6",
        STATBAR = TEX .. "CharEquipment/T_CharacterEquipment_StatBar.T_CharacterEquipment_StatBar",
        -- { texture, marginX, marginY }: the 9-slice border as a fraction of the texture
        SK = {
            btn = { TEX .. "IngameMenu/T_IngameMenu_5.T_IngameMenu_5", 0.035, 0.286, l = { 0.029, 0.238 } },
            small = { TEX .. "ItemToolTip/T_ItemTooltip_4.T_ItemTooltip_4", 0.051, 0.227, l = { 0.041, 0.182 } },
            bar = { TEX .. "IngameMenu/T_IngameMenu_3.T_IngameMenu_3", 0.096, 0 },
            field = { TEX .. "Control/T_KeybindButton.T_KeybindButton", 0.044, 0.179, l = { 0.040, 0.161 } },
            wire = { TEX .. "ItemToolTip/T_ItemTooltip_5.T_ItemTooltip_5" },
        },
        -- l = margins (fraction of the texture) that make the corners the launcher's 10/8/9 px instead of the 12/10/10 px of art
        LEGACY_PLATES = false,       -- true: the art's own corner size (the old look)
        INK = { R = 0.85, G = 0.83, B = 0.80, A = 1 }, DIM = { R = 0.55, G = 0.53, B = 0.49, A = 1 },
        AMBER = { R = 0.79, G = 0.62, B = 0.32, A = 1 }, RED = { R = 0.72, G = 0.16, B = 0.11, A = 1 },
        CLEAR = { R = 0, G = 0, B = 0, A = 0 }, WASH = { R = 1, G = 1, B = 1, A = 0.07 }, SEL = { R = 0.72, G = 0.16, B = 0.11, A = 0.35 },
        CELL = { R = 0.04, G = 0.04, B = 0.04, A = 0.75 },
    }
    UI.Style = St
    local TXT = {
        ru = { close = "ЗАКРЫТЬ", prev = "<", next = ">" },
        en = { close = "CLOSE", prev = "<", next = ">" },
    }
    local function T(key) return (TXT[Kit.Lang()] or TXT.en)[key] end
    local function Tx(t) return type(t) == "table" and Kit.Text(t) or tostring(t == nil and "" or t) end

    local PAD, TOP, GAP = 26, 72, 6                 -- window padding, title bar height, gap between rows
    local SIZE = { button = 32, toggle = 34, slider = 38, field = 32, section = 30, bar = 22, space = 8 }
    local FILLED, CENTER, COLLAPSED, NO_HIT, SELF_HIT = 0, 2, 1, 3, 4

    local function Log(...) if UI.mod then UI.mod.Log(...) end end
    local logged = {}
    local function Once(key, msg) if not logged[key] then logged[key] = true; Log(msg) end end

    -- ------------------------------------------------------------------ layer 1: input (pure Lua, no engine)
    local Input = { hover = nil, pressed = nil, focus = nil, down = false, x = nil, y = nil, hoverAt = 0 }
    UI.Input = Input

    local function Call(fn, r, ...)
        if not fn then return end
        local ok, err = pcall(fn, r, ...)
        if not ok then Once("cb:" .. tostring(fn), "ui callback error: " .. tostring(err)) end
    end
    local function Inside(x, y, ox, oy, w, h) return x >= ox and y >= oy and x < ox + w and y < oy + h end

    -- add a rectangle to a window (coordinates relative to the window). r.on may hold hover, leave, move, press,
    -- release, click, drag(dx, dy, lx, ly), wheel(sign), focus, blur; r.focusable takes keyboard focus on press.
    function Input.Add(win, r)
        r.win, r.on, r.hidden = win, r.on or {}, false
        r.x, r.y, r.w, r.h = r.x or 0, r.y or 0, r.w or 0, r.h or 0
        win.rects[#win.rects + 1] = r
        return r
    end
    -- the window under the point (highest z), and in it the last added rectangle that contains it
    function Input.Hit(x, y)
        local best
        for _, w in ipairs(UI.windows) do
            if w.open and Inside(x, y, w.x, w.y, w.w, w.h) and (not best or w.z > best.z) then best = w end
        end
        if not best then return nil end
        for i = #best.rects, 1, -1 do
            local r = best.rects[i]
            if not r.hidden and r.on and Inside(x, y, best.x + r.x, best.y + r.y, r.w, r.h) then return best, r end
        end
        return best, nil
    end
    local function Local(r, x, y) return x - r.win.x - r.x, y - r.win.y - r.y end
    function Input.SetFocus(r)
        local old = Input.focus
        if old == r then return end
        Input.focus = r
        if old then Call(old.on.blur, old) end
        if r then Call(r.on.focus, r) end
    end
    -- the cursor, button state and wheel for this frame (wheel: +1 up, -1 down, 0). x == nil: no cursor.
    function Input.Step(x, y, down, wheel, now)
        local s = Input
        now = now or os.clock()
        if x == nil then
            if s.hover then Call(s.hover.on.leave, s.hover) end
            s.hover = nil
            if s.pressed then Call(s.pressed.on.release, s.pressed); s.pressed = nil end
            s.down, s.x, s.y, s.over = false, nil, nil, nil
            return
        end
        local moved = x ~= s.x or y ~= s.y
        local win, r = Input.Hit(x, y)
        s.over = win
        if r ~= s.hover then
            if s.hover then Call(s.hover.on.leave, s.hover) end
            s.hover, s.hoverAt = r, now
            if r then Call(r.on.hover, r, Local(r, x, y)) end
        elseif r and moved then
            Call(r.on.move, r, Local(r, x, y))
        end
        if wheel and wheel ~= 0 and win then
            for i = #win.rects, 1, -1 do                          -- the topmost rectangle under the cursor that scrolls
                local w = win.rects[i]
                if not w.hidden and w.on.wheel and Inside(x, y, win.x + w.x, win.y + w.y, w.w, w.h) then Call(w.on.wheel, w, wheel) break end
            end
        end
        if down and not s.down then                                -- press
            if win then UI.Raise(win) end
            if r and not (r.native and UI.clickHook and UI.clickHook.bound) then   -- a native rectangle's press belongs to the engine's button once its click hook is bound
                s.pressed, s.px, s.py, s.lx, s.ly, s.dragged = r, x, y, x, y, false
                Call(r.on.press, r, Local(r, x, y))
                if r.focusable then Input.SetFocus(r) elseif s.focus then Input.SetFocus(nil) end
            elseif s.focus and not (r and r.focusable) then Input.SetFocus(nil) end
        elseif down and s.pressed and moved then                   -- drag
            local p = s.pressed
            if math.abs(x - s.px) + math.abs(y - s.py) > 3 then s.dragged = true end
            Call(p.on.drag, p, x - s.lx, y - s.ly, Local(p, x, y))
            s.lx, s.ly = x, y
        elseif not down and s.down and s.pressed then              -- release
            local p = s.pressed
            s.pressed = nil
            Call(p.on.release, p)
            if r == p and not (s.dragged and p.on.drag and p.noClickAfterDrag) then Call(p.on.click, p, Local(p, x, y)) end
        end
        s.down, s.x, s.y = down and true or false, x, y
    end
    -- true while a text field has the keyboard: mods should not act on their own hotkeys then
    function UI.Typing() return Input.focus ~= nil end
    function UI.Raise(win)
        if win.z == UI.zTop then return end
        UI.zTop = UI.zTop + 1
        win.z = UI.zTop
        win.zDirty = true
    end

    -- ------------------------------------------------------------------ windows and items (logic)
    local function Dirty(it) UI.dirty[it] = true end
    local function Clamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
    local function Snap(item, v)
        local o = item.o
        if o.step and o.step > 0 then v = o.min + math.floor((v - o.min) / o.step + 0.5) * o.step end
        return tonumber(string.format("%.4f", Clamp(v, o.min, o.max)))
    end

    local Win, Adders = {}, {}
    Win.__index = Win

    local function Screen()
        local w, h = 1920, 1080
        pcall(function()
            local pc = Kit.PC()
            local lib = Kit.Static("/Script/UMG.Default__WidgetLayoutLibrary")
            local size, scale = lib:GetViewportSize(pc), lib:GetViewportScale(pc)
            if type(size.X) == "number" and type(scale) == "number" and scale > 0 and size.X > 0 then w, h = size.X / scale, size.Y / scale end
        end)
        return w, h
    end

    -- Kit.UI.Window(M, opts) -> window.  opts: id (unique per mod), title, w (420), h (nil = grows with its content),
    -- x, y (centred when missing), close (true), drag (true), cursor (true: takes the mouse while open), onClose(window)
    function UI.Window(M, o)
        o = o or {}
        assert(type(o.id) == "string" and o.id ~= "", "Kit.UI.Window needs opts.id")
        if not UI.mod then UI.Bind(M) end
        for _, w in ipairs(UI.windows) do if w.id == o.id then return w end end
        local sw, sh = Screen()
        local win = setmetatable({ id = o.id, o = o, title = o.title, w = o.w or 420, h = o.h or 120, autoH = o.h == nil, items = {}, rects = {},
            open = false, z = 0, cursor = o.cursor ~= false, mod = M }, Win)
        win.x, win.y = o.x or math.floor((sw - win.w) / 2), o.y or math.floor((sh - win.h) / 2)
        UI.zTop = UI.zTop + 1
        win.z = UI.zTop
        win.win = win
        UI.windows[#UI.windows + 1] = win
        -- title bar: drag handle and close button
        if o.drag ~= false then
            win.dragRect = Input.Add(win, { x = 0, y = 0, w = win.w - 150, h = TOP - 14, noClickAfterDrag = true, on = {
                drag = function(_, dx, dy) UI.Move(win, win.x + dx, win.y + dy) end } })
        end
        if o.close ~= false then
            win.closeRect = Input.Add(win, { x = win.w - PAD - 110, y = 18, w = 110, h = 30, on = {
                hover = function() win.closeHot = true; win.chromeDirty = true end,
                leave = function() win.closeHot = false; win.chromeDirty = true end,
                click = function() win:Close("button") end } })
        end
        UI.Relayout(win)
        return win
    end
    UI.Screen = Screen
    function UI.Get(id) for _, w in ipairs(UI.windows) do if w.id == id then return w end end end

    function UI.Move(win, x, y)
        local sw, sh = Screen()
        win.x, win.y = math.floor(Clamp(x, 80 - win.w, sw - 80) + 0.5), math.floor(Clamp(y, 0, sh - 60) + 0.5)   -- whole pixels: soft text otherwise
        win.moved = true
    end

    function Win:IsOpen() return self.open end
    function Win:Open()
        if self.open then return end
        self.open = true
        UI.Raise(self)
        if self.cursor then UI.Acquire(self) end
        self.shownDirty = true
    end
    function Win:Close(why)
        if not self.open then return end
        self.open = false
        if Input.focus and Input.focus.win == self then Input.SetFocus(nil) end
        if Input.hover and Input.hover.win == self then Call(Input.hover.on.leave, Input.hover); Input.hover = nil end
        if Input.pressed and Input.pressed.win == self then Input.pressed = nil end
        if self.cursor then UI.Release(self) end
        self.shownDirty = true
        if self.o.onClose then Call(self.o.onClose, self, why or "code") end
    end
    function Win:Flip() if self.open then self:Close("code") else self:Open() end end
    function Win:Destroy()
        self:Close("destroy")
        UI.Drop(self, true)
        for i, w in ipairs(UI.windows) do if w == self then table.remove(UI.windows, i) break end end
        for it in pairs(UI.dirty) do if it.win == self then UI.dirty[it] = nil end end
    end

    -- a new item at the end of the window (or of the section `sec`). kind: the builder in the widget layer.
    local function Add(self, kind, h, o, extra)
        local win = self.win
        local it = extra or {}
        it.kind, it.h, it.o, it.win, it.sec, it.rects = kind, h, o or {}, win, self.sec, {}
        it.w = it.w or (win.w - 2 * PAD - (self.sec and 14 or 0))
        function it:Show(on) local h = on == false; if (self.hidden or false) ~= h then self.hidden = h; self.win.layoutDirty = true end end
        function it:IsShown() return not self.hiddenNow end
        win.items[#win.items + 1] = it
        win.layoutDirty = true
        UI.queue[#UI.queue + 1] = it
        if self.sec then self.sec.count = self.sec.count + 1; Dirty(self.sec) end    -- the "(n)" in a section header
        return it
    end
    local function Rect(it, r)
        r = Input.Add(it.win, r)
        r.item = it
        it.rects[#it.rects + 1] = r
        return r
    end

    -- positions of everything: items in a column, folded sections hide their children
    function UI.Relayout(win)
        local y = TOP
        for _, it in ipairs(win.items) do
            it.hiddenNow = (it.sec and (it.sec.folded or it.sec.hidden)) or it.hidden or false
            if not it.hiddenNow then
                it.x, it.y = PAD + (it.sec and 14 or 0), y
                y = y + it.h + GAP
            end
            for _, r in ipairs(it.rects) do r.hidden = it.hiddenNow or it.disabled or false end
            if it.sync and not it.hiddenNow then it:sync() end
        end
        if win.autoH then win.h = math.max(y + PAD - GAP, TOP + PAD) end
        if win.closeRect then win.closeRect.x = win.w - PAD - 110 end
        win.layoutDirty, win.placeDirty = false, true
    end

    -- ---- the control constructors (shared by windows and sections)
    function Adders:Label(text, o)
        o = o or {}
        local size = o.size or 15
        local it = Add(self, "label", o.h or 0, o, { text = Tx(text) })
        if not o.h then                                            -- a rough height from the text length (about 0.52 em per letter)
            local per = math.max(1, math.floor(it.w / (size * 0.55)))
            local lines = 0
            for line in (it.text .. "\n"):gmatch("(.-)\n") do lines = lines + math.max(1, math.ceil((utf8.len(line) or #line) / per)) end
            it.h = math.floor(lines * size * 1.3) + 2
        end
        function it:SetText(t) t = Tx(t); if t ~= self.text then self.text = t; Dirty(self) end end
        return it
    end
    function Adders:Space(h) return Add(self, "space", h or SIZE.space, {}) end

    local function Sync1(it) for _, r in ipairs(it.rects) do r.x, r.y, r.w, r.h = it.x, it.y, it.w, it.h end end

    function Adders:Button(text, fn, o)
        o = o or {}
        local it = Add(self, "button", o.h or SIZE.button, o, { text = Tx(text), state = "normal", hint = o.hint and Tx(o.hint), cost = 1 })
        local function Fire() if not it.disabled then Call(fn, it) end end
        local r = Rect(it, { w = it.w, h = it.h, on = {
            hover = function() it.hot = true; it:Paint() end,
            leave = function() it.hot, it.down = false, false; it:Paint() end,
            press = function() it.down = true; it:Paint() end,
            release = function() it.down = false; it:Paint() end,
            click = Fire } })
        it.fire = Fire
        function it:Paint() self.dirtyTint = true; Dirty(self) end
        function it:SetText(t) t = Tx(t); if t ~= self.text then self.text = t; Dirty(self) end end
        function it:SetEnabled(on)
            self.disabled = not on
            self:Paint()
        end
        it.sync = Sync1
        return it
    end

    -- a row (or rows) of buttons: tabs, presets, action grids. labels: list of texts; fn(self, index, label).
    -- o: cols (all in one row), active (index, or function(i) -> bool: drawn lit), enabled (function(i) -> bool), size.
    -- it:Refresh() asks active/enabled again; it:SetText(i, t); it:SetActive(i)
    function Adders:Buttons(labels, fn, o)
        o = o or {}
        local n = #labels
        local cols = math.max(1, math.min(o.cols or n, n))
        local rows = math.ceil(n / cols)
        local gap, bh = 4, o.rowH or SIZE.button
        local it = Add(self, "buttons", rows * bh + (rows - 1) * gap, o, { n = n, cols = cols, nrows = rows, bh = bh, gap = gap, texts = {}, cost = math.max(1, n // 2),
            hot = {}, active = o.active, cells = {} })
        for i, t in ipairs(labels) do it.texts[i] = Tx(t) end
        it.cw = (it.w - gap * (cols - 1)) / cols
        -- o.fit (one row): cell widths follow the text lengths, so a long word does not get a cell it cannot fill
        local fit = o.fit and cols == n
        local total = 0
        for i = 1, n do total = total + (fit and (math.max(utf8.len(it.texts[i]) or #it.texts[i], 4) + 2) or 1) end
        local function On(i)
            if it.enabled and not it.enabled(i) then return false end
            return not it.off or not it.off[i]
        end
        it.enabled = o.enabled
        local x0 = 0
        for i = 1, n do
            local col = (i - 1) % cols
            local c = { col = col, row = (i - 1) // cols }
            if fit then
                c.w = i == n and (it.w - x0) or math.floor((it.w - gap * (n - 1)) * (math.max(utf8.len(it.texts[i]) or #it.texts[i], 4) + 2) / total + 0.5)
                c.x = x0
                x0 = x0 + c.w + gap
            else c.w, c.x = it.cw, col * (it.cw + gap) end
            c.rect = Rect(it, { w = c.w, h = bh, cell = i, on = {
                hover = function() it.hot[i] = true; Dirty(it) end,
                leave = function() it.hot[i] = false; Dirty(it) end,
                click = function() if On(i) then Call(fn, it, i, it.texts[i]) end end } })
            it.cells[i] = c
        end
        it.fire = function(i) if On(i) then Call(fn, it, i, it.texts[i]) end end
        function it:Refresh() Dirty(self) end
        function it:SetActive(a) self.active = a; Dirty(self) end
        function it:SetText(i, t) t = Tx(t); if self.texts[i] ~= t then self.texts[i] = t; Dirty(self) end end
        function it:sync()
            for _, c in ipairs(self.cells) do
                c.rect.x, c.rect.y = self.x + c.x, self.y + c.row * (self.bh + self.gap)
                c.rect.w, c.rect.h = c.w, self.bh
            end
        end
        return it
    end

    function Adders:Toggle(text, value, fn, o)
        o = o or {}
        local it = Add(self, "toggle", o.h or SIZE.toggle, o, { text = Tx(text), value = value and true or false, cost = 1 })
        local function Flip() it:Set(not it.value, true) end
        Rect(it, { w = it.w, h = it.h, on = {
            hover = function() it.hot = true; Dirty(it) end,
            leave = function() it.hot = false; Dirty(it) end,
            click = Flip } })
        it.flip = Flip
        function it:Get() return self.value end
        function it:Set(v, fire)
            v = v and true or false
            if v == self.value then return end
            self.value = v
            Dirty(self)
            if fire then Call(fn, self, v) end
        end
        it.sync = Sync1
        return it
    end

    -- o: min, max, step, value, unit (text after the number), format (function(v) -> text), labelW (share of the row
    -- for the label, 0.42), valueW (width of the number, 64). The slider is the engine's own (as in the mods menu): it
    -- is polled 5 times a second. fn(self, value, final): final = false while it moves, true once it stood still.
    function Adders:Slider(text, o, fn)
        o = o or {}
        o.min, o.max = o.min or 0, o.max or 100
        local it = Add(self, "slider", o.h or SIZE.slider, o, { text = Tx(text), value = o.value or o.min, cost = 1 })
        it.value = Snap(it, it.value)
        it.valueW = o.valueW or 64
        it.labelW = math.floor(it.w * (o.labelW or 0.42))
        it.trackW = it.w - it.labelW - it.valueW - 10
        it.fn = fn
        Rect(it, { w = it.w, h = it.h, on = {
            hover = function() it.hot = true; Dirty(it) end,
            leave = function() it.hot = false; Dirty(it) end,
            wheel = function(_, s)
                local step = (it.o.step and it.o.step > 0) and it.o.step or (it.o.max - it.o.min) / 20
                local v = Snap(it, it.value + s * step)
                if v ~= it.value then it.value = v; it.push = true; Dirty(it); Call(fn, it, v, true) end
            end } })
        function it:Get() return self.value end
        function it:Set(v) v = Snap(self, v); if v ~= self.value then self.value = v; self.push = true; Dirty(self) end end
        it.sync = Sync1
        return it
    end

    -- o: text, hint (grey text while empty). fn(self, text) runs when the typed text changes (polled 5 times a second).
    function Adders:Field(o, fn)
        o = o or {}
        local it = Add(self, "field", o.h or SIZE.field, o, { text = Tx(o.text), hint = Tx(o.hint), cost = 1 })
        Rect(it, { w = it.w - 44, h = it.h, focusable = true, on = {
            focus = function() it.focused = true; it.wantFocus = true end,
            blur = function() it.focused = false; it.wantBlur = true end } })
        Rect(it, { w = 40, h = it.h, on = { click = function() it:SetText("") end } })    -- the clear button
        it.fn = fn
        function it:GetText() return self.text end
        function it:SetText(t)
            t = Tx(t)
            local changed = t ~= self.text
            if changed or self.read ~= t then self.text, self.pushText = t, true; Dirty(self) end
            if changed and self.fn then Call(self.fn, self, t) end      -- the clear button too: the owner sees the new text
        end
        function it:sync()
            local a, b = self.rects[1], self.rects[2]
            a.x, a.y, a.w, a.h = self.x, self.y, self.w - 44, self.h
            b.x, b.y, b.w, b.h = self.x + self.w - 40, self.y, 40, self.h
        end
        return it
    end

    -- scrollable list. o: rows (visible rows, 8), rowH (26), selectable (true), onHover(self, index, item). fn(self, index, item)
    -- on a click on a row. Items are strings or { text =, color = }. The wheel over the list scrolls, the pager under it pages.
    -- A pool of `rows` rows is drawn, not one widget per item: lists of hundreds of items cost the same as short ones.
    function Adders:List(o, fn)
        o = o or {}
        local rows, rowH = o.rows or 8, o.rowH or 26
        local it = Add(self, "list", rows * rowH + 30, o, { items = {}, top = 0, rows = rows, rowH = rowH, sel = nil, hoverRow = nil, cost = rows // 2 + 2 })
        local function RowAt(ly) local i = math.floor(ly / rowH); if i >= 0 and i < rows and it.top + i < #it.items then return it.top + i + 1 end end
        function it:Max() return math.max(0, #self.items - self.rows) end
        function it:Scroll(n) local t = Clamp(self.top + n, 0, self:Max()); if t ~= self.top then self.top = t; Dirty(self) end end
        function it:SetItems(list) self.items, self.top = list or {}, Clamp(self.top, 0, math.max(0, #(list or {}) - self.rows)); self.sel = nil; Dirty(self) end
        function it:Select(i) self.sel = i; Dirty(self) end
        function it:Range() return math.min(#self.items, self.top + 1), math.min(#self.items, self.top + self.rows) end
        function it:Pick(r)
            if not (r and self.items[r]) then return end
            if o.selectable ~= false then self.sel = r; Dirty(self) end
            Call(fn, self, r, self.items[r])
        end
        local function Hover(r)
            if r == it.hoverRow then return end
            it.hoverRow = r
            Dirty(it)
            if o.onHover then Call(o.onHover, it, r, r and it.items[r]) end
        end
        local area = Rect(it, { w = it.w - 16, h = rows * rowH, on = {
            wheel = function(_, s) it:Scroll(-s * (UI.shift and rows or 1)) end,
            move = function(_, _, ly) Hover(RowAt(ly)) end,
            leave = function() Hover(nil) end,
            click = function(_, _, ly) it:Pick(RowAt(ly)) end } })
        local bar = Rect(it, { w = 16, h = rows * rowH, on = {         -- scroll bar: press or drag moves the thumb
            press = function(_, _, ly) it.bar = true; it:Scroll(math.floor(ly / (rows * rowH) * (it:Max() + 1)) - it.top) end,
            drag = function(_, _, _, _, ly) if it.bar then it:Scroll(math.floor(Clamp(ly, 0, rows * rowH) / (rows * rowH) * (it:Max() + 1)) - it.top) end end,
            release = function() it.bar = false end } })
        local prev = Rect(it, { w = 40, h = 24, on = { click = function() it:Scroll(-rows) end } })
        local nextR = Rect(it, { w = 40, h = 24, on = { click = function() it:Scroll(rows) end } })
        function it:sync()
            local y = self.y
            area.x, area.y, bar.x, bar.y = self.x, y, self.x + self.w - 16, y
            prev.x, prev.y, nextR.x, nextR.y = self.x, y + self.rows * self.rowH + 4, self.x + self.w - 40, y + self.rows * self.rowH + 4
            nextR.w, nextR.h = 40, 24
        end
        return it
    end

    -- grid of cells (an inventory). o: cols, rows, cell (size, 56), gap (4), fn click, hover. Cells: it:Set(i, {icon, count, tint, tip})
    -- icon: a PNG path in the mod folder ("icons/x.png") or a game texture ("/Game/...").  Cell numbers run row by row from 1.
    function Adders:Grid(o, fn)
        o = o or {}
        local cols, rows, cell, gap = o.cols or 6, o.rows or 4, o.cell or 56, o.gap or 4
        local it = Add(self, "grid", rows * (cell + gap) - gap, o, { cols = cols, rows = rows, cell = cell, gap = gap, data = {}, hoverCell = nil, cost = cols * rows // 3 + 1 })
        it.w = cols * (cell + gap) - gap
        local function CellAt(lx, ly)
            local c, r = math.floor(lx / (cell + gap)), math.floor(ly / (cell + gap))
            if c < 0 or r < 0 or c >= cols or r >= rows then return nil end
            if lx - c * (cell + gap) >= cell or ly - r * (cell + gap) >= cell then return nil end      -- in the gap
            return r * cols + c + 1, c + 1, r + 1
        end
        local function Hover(i, c, r)
            if i == it.hoverCell then return end
            it.hoverCell = i
            Dirty(it)
            it.rect.tip = i and it.data[i] and it.data[i].tip or nil
            if o.onHover then Call(o.onHover, it, i, c, r, i and it.data[i]) end
        end
        function it:Pick(i) if i and i >= 1 and i <= cols * rows then Call(fn, self, i, (i - 1) % cols + 1, (i - 1) // cols + 1, self.data[i]) end end
        it.rect = Rect(it, { w = it.w, h = it.h, on = {
            move = function(_, lx, ly) Hover(CellAt(lx, ly)) end,
            hover = function(_, lx, ly) Hover(CellAt(lx, ly)) end,
            leave = function() Hover(nil) end,
            click = function(_, lx, ly) it:Pick((CellAt(lx, ly))) end } })
        function it:Set(i, d) self.data[i] = d; self.cellDirty = self.cellDirty or {}; self.cellDirty[i] = true; Dirty(self) end
        function it:Clear(i)
            if i then self:Set(i, nil) else for k in pairs(self.data) do self:Set(k, nil) end end
        end
        function it:sync() local r = self.rect; r.x, r.y, r.w, r.h = self.x, self.y, self.w, self.h end
        return it
    end

    -- segmented bar with the game's stat bar texture (as StatusBar). o: label, value (0..1), color, w.
    function Adders:Bar(o)
        o = o or {}
        local it = Add(self, "bar", o.h or SIZE.bar, o, { text = Tx(o.label), value = o.value or 0, color = o.color or { R = 0.7, G = 0.2, B = 0.15, A = 1 } })
        function it:Set(v, color)
            v = Clamp(v or 0, 0, 1)
            if v ~= self.value or (color and color ~= self.color) then self.value, self.color = v, color or self.color; Dirty(self) end
        end
        return it
    end

    -- icon from a PNG in the mod folder ("icons/x.png") or a game texture path. o: size (32), tint
    function Adders:Icon(src, o)
        o = o or {}
        local size = o.size or 32
        local it = Add(self, "icon", size, o, { src = src })
        it.w = size
        function it:Set(s) if s ~= self.src then self.src = s; self.texDirty = true; Dirty(self) end end
        return it
    end

    -- fold/unfold group: a header row; the items added through the returned object fold with it. o: folded (false)
    function Adders:Section(title, o)
        o = o or {}
        local it = Add(self, "section", SIZE.section, o, { text = Tx(title), folded = o.folded or false, count = 0, cost = 2 })
        local function Click() it:Fold(not it.folded); if o.onToggle then Call(o.onToggle, it, it.folded) end end
        Rect(it, { w = it.w, h = it.h, on = {
            hover = function() it.hot = true; Dirty(it) end,
            leave = function() it.hot = false; Dirty(it) end,
            click = Click } })
        it.click = Click
        function it:Fold(f)
            f = f and true or false
            if f == self.folded then return end
            self.folded = f
            Dirty(self)
            self.win.layoutDirty = true
        end
        function it:SetText(t) t = Tx(t); if t ~= self.text then self.text = t; Dirty(self) end end
        function it:SetCount(n) if n ~= self.shownCount then self.shownCount = n; Dirty(self) end end   -- "(n)" while folded; none unless the owner says
        function it:sync() for _, r in ipairs(self.rects) do r.x, r.y, r.w, r.h = self.x, self.y, self.w, self.h end end
        local sec = setmetatable({ win = self.win, sec = it, header = it }, { __index = function(t, k) return Adders[k] or it[k] end })
        return sec, it
    end
    for k, f in pairs(Adders) do Win[k] = f end

    -- ------------------------------------------------------------------ layer 3: reading the mouse
    -- Replace with UI.SetReader(fn) for tests; fn() -> x, y, down, wheel (x == nil: no cursor).
    -- In game: position from WidgetLayoutLibrary:GetMousePositionOnViewport. Clicks on buttons, switches, rows and cells
    -- do not come from here: each has a transparent clone of the game's menu button and the engine reports its click (the way
    -- the mods menu works). This reader only serves hover, the wheel (MouseScrollUp / MouseScrollDown just pressed, read every
    -- frame so none is missed) and, as a fallback when the button class cannot be found, clicks (left button state).
    local function KeyDown(pc, name)
        local ok, v = pcall(function() return pc:IsInputKeyDown({ KeyName = FName(name) }) end)
        return ok and v == true
    end
    local function KeyHit(pc, name)
        local ok, v = pcall(function() return pc:WasInputKeyJustPressed({ KeyName = FName(name) }) end)
        return ok and v == true
    end
    function UI.Read()
        local pc = Kit.PC()
        if not pc then return nil end
        local lib = Kit.Static("/Script/UMG.Default__WidgetLayoutLibrary")
        local ok, p = pcall(function() return lib:GetMousePositionOnViewport(pc) end)
        if not (ok and p and type(p.X) == "number") then return nil end
        local down = KeyDown(pc, "LeftMouseButton")           -- only for rectangles the engine's buttons do not own
        local wheel = 0
        if Input.over then
            if KeyHit(pc, "MouseScrollUp") then wheel = 1 elseif KeyHit(pc, "MouseScrollDown") then wheel = -1 end
            UI.shift = KeyDown(pc, "LeftShift") or KeyDown(pc, "RightShift")
        end
        return p.X, p.Y, down, wheel
    end
    function UI.SetReader(fn) UI.Read = fn end

    -- ------------------------------------------------------------------ layer 2: widgets
    local function Cls(name) return Kit.Static("/Script/UMG." .. name) end
    local function WBL() return Kit.Static("/Script/UMG.Default__WidgetBlueprintLibrary") end
    local function New(ctx, cls)
        ctx.seq = ctx.seq + 1
        return StaticConstructObject(Cls(cls), ctx.tree, FName(string.format("MK_%s_%s_%d_%d", ctx.mod, cls, ctx.id, ctx.seq)))
    end
    local function Face(font, size, face)
        pcall(function() font.Size = size end)
        if face then pcall(function() font.FontObject = face end) end
    end
    local function Paint(color, c, a)
        local sc = color.SpecifiedColor
        sc.R, sc.G, sc.B, sc.A = c.R, c.G, c.B, a or c.A
        pcall(function() color.ColorUseRule = 0 end)
    end
    -- Border brush from a game texture, fields in place; skin = { texture, marginX, marginY }; mode 1 = 9-slice, 3 = image
    -- w, h (optional): the size the plate is drawn at; the brush's ImageSize is set to it so the 9-slice corners are the same
    -- fraction of the plate whatever the cell size (default size would make the corners a fixed number of pixels)
    local function Skin(border, skin, mode, color, w, h, launcher)
        if not skin then return false end
        local ok = pcall(function()
            border:SetBrushFromTexture(skin[1])
            local br = border.Background
            br.DrawAs = mode or 1
            -- Slate draws a Box's corners at margin x the texture's own size (ImageSize does not matter for that and must not be
            -- touched: it made the plate draw small). Launcher plates use the smaller margins in skin.l.
            local mx, my = skin[2], skin[3]
            -- launcher plates: the whole texture stretched over the button, no 9-slice (its cut edges drew dark bands)
            if launcher and not St.LEGACY_PLATES then br.DrawAs = 3; mx, my = 0, 0 end
            if mx then local m = br.Margin; m.Left, m.Right, m.Top, m.Bottom = mx, mx, my, my end
        end)
        if ok then pcall(function() border:SetBrushColor(color or { R = 1, G = 1, B = 1, A = 1 }) end) end
        return ok
    end
    local function Brush(b, tex, w, h)
        pcall(function() b.ResourceObject = tex end)
        pcall(function() b.bHasUObject = true end)
        pcall(function() b.DrawAs = 3; b.ImageType = 1 end)
        pcall(function() local sz = b.ImageSize; sz.X, sz.Y = w, h end)
        pcall(function() Paint(b.TintColor, { R = 1, G = 1, B = 1, A = 1 }) end)
    end
    local function Flat(b)                                         -- the game button without a look: our catcher
        for _, style in ipairs({ function() return b.ButtonStyle end, function() return b.RootButton.WidgetStyle end }) do
            pcall(function()
                local st = style()
                Paint(st.Normal.TintColor, St.RED, 0); Paint(st.Hovered.TintColor, St.RED, 0.2); Paint(st.Pressed.TintColor, St.RED, 0.38)
            end)
        end
    end
    St.Face, St.Paint, St.Skin, St.Brush, St.Flat = Face, Paint, Skin, Brush, Flat
    local function TextBlock(ctx, str, size, color, face, just)
        local t = New(ctx, "TextBlock")
        pcall(function() Face(t.Font, size or 14, face == nil and ctx.body or face) end)
        pcall(function() t:SetColorAndOpacity({ SpecifiedColor = color or St.INK, ColorUseRule = 0 }) end)
        pcall(function() t:SetShadowOffset({ X = 1, Y = 1 }); t:SetShadowColorAndOpacity({ R = 0, G = 0, B = 0, A = 0.8 }) end)
        if just then pcall(function() t:SetJustification(just) end) end
        t:SetText(FText(str))
        t:SetVisibility(NO_HIT)
        return t
    end
    -- Item icons are streamed textures: at rest the engine keeps a low mip, which shows as blocks and wrong colours when scaled
    -- up. Ask for every mip (again every 20 s, while the icon is shown), draw as a plain image in the texture's own aspect,
    -- white and opaque.
    local function ForceMips(tex) pcall(function() tex:SetForceMipLevelsToBeResident(30.0, 0) end) end
    local function Fit(tex, bw, bh)                                -- whole-pixel size of tex fitted into bw x bh
        local tw, th = bw, bh
        pcall(function()
            local a, b = tex:Blueprint_GetSizeX(), tex:Blueprint_GetSizeY()
            if type(a) == "number" and a > 0 and type(b) == "number" and b > 0 then tw, th = a, b end
        end)
        local k = math.min(bw / tw, bh / th)
        return math.max(1, math.floor(tw * k + 0.5)), math.max(1, math.floor(th * k + 0.5))
    end
    local function Brushed(im, tex, w, h)                          -- brush fields in place (never SetBrush)
        pcall(function() im:SetBrushFromTexture(tex, false) end)
        pcall(function() local b = im.Brush; b.DrawAs = 3; b.ImageType = 1; local sz = b.ImageSize; sz.X, sz.Y = w, h end)
        pcall(function() im:SetColorAndOpacity({ R = 1, G = 1, B = 1, A = 1 }) end)
        ForceMips(tex)
    end
    St.ForceMips, St.Fit, St.Brushed = ForceMips, Fit, Brushed
    local function Image(ctx, tex, w, h, tint)
        local im = New(ctx, "Image")
        if tex then Brushed(im, tex, w, h) end
        if tint then pcall(function() im:SetColorAndOpacity(tint) end) end
        im:SetVisibility(NO_HIT)
        return im
    end
    local function Plain(ctx, color)                               -- a flat coloured rectangle
        local b = New(ctx, "Border")
        pcall(function() b:SetBrushColor(color) end)
        b:SetVisibility(NO_HIT)
        return b
    end

    -- PNG from a mod folder as a texture. Textures die with the level: the cache is checked with V and imported again.
    local texCache = {}
    local function AbsMods()
        local src = debug.getinfo(1, "S").source or ""
        local abs = src:gsub("\\", "/"):match("^@(.+)/shared/MiseryKit/ui%.lua$")
        return (abs and abs:match("^%a:") or abs and abs:sub(1, 1) == "/") and abs or Kit.ModsDir
    end
    function UI.Texture(ctx, src, mod)
        if not src or src == "" then return nil end
        if type(src) ~= "string" then return V(src) and src or nil end       -- already a texture object (an item's icon)
        if src:sub(1, 6) == "/Game/" then
            return Kit.Asset(src:find("%.") and src or (src .. "." .. src:match("[^/]+$")))
        end
        local path = (src:match("^%a:") or src:sub(1, 1) == "/") and src or (AbsMods() .. "/" .. (mod or "") .. "/" .. src)
        local c = texCache[path]
        if c and V(c) then return c end
        local ok, t = pcall(function() return Kit.Static("/Script/Engine.Default__KismetRenderingLibrary"):ImportFileAsTexture2D(ctx.pc, path) end)
        if ok and V(t) then texCache[path] = t return t end
        Once("png:" .. path, "could not load " .. path)
        return nil
    end

    -- where the windows go: the HUD canvas in game, the main menu's canvas on the title screen (as MiseryMenu)
    local function Host(pc)
        local canvas, tree
        pcall(function()
            local hud = pc.PlayerHUD
            if V(hud) and V(hud.HUDCanvasPanel) then canvas, tree = hud.HUDCanvasPanel, hud.WidgetTree end
        end)
        if canvas then UI.menuSeen = false return canvas, tree, "game" end
        if not UI.menuSeen then return nil end
        local now = os.clock()
        if now < (UI.hostAt or 0) then return nil end
        UI.hostAt = now + 1
        pcall(function()
            local mm = FindFirstOf("BP_MainMenu_C")
            if V(mm) then canvas, tree = mm.BP_FeedbackButton:GetParent(), mm.WidgetTree end
        end)
        if V(canvas) then return canvas, tree, "menu" end
    end
    local function Ctx(win)
        local pc = Kit.PC()
        if not pc then return nil end
        local canvas, tree, mode = Host(pc)
        if not (canvas and V(tree)) then return nil end
        local ctx = { pc = pc, canvas = canvas, tree = tree, mode = mode, seq = 0, id = math.random(100000000, 999999999), mod = win and win.mod and win.mod.name or "ui",
            btnClass = Kit.Asset(St.BUTTON), body = Kit.Asset(St.BODY_FONT) or false, head = Kit.Asset(St.TITLE_FONT) or false, skin = {} }
        for k, v in pairs(St.SK) do
            local tex = Kit.Asset(v[1])
            if tex then ctx.skin[k] = { tex, v[2], v[3], l = v.l } end
        end
        return ctx
    end

    -- a piece of an item: its widget, its offset in the item and size. Positions are pushed by Place.
    local function Part(ctx, it, w, dx, dy, pw, ph, vis)
        local slot = it.win.content:AddChildToCanvas(w)
        if it.kind then pcall(function() slot:SetOffsets({ Left = -10000, Top = -10000, Right = pw, Bottom = ph }) end) end   -- parked off screen until Place gives it its position
        local p = { w = w, slot = slot, dx = dx, dy = dy, pw = pw, ph = ph, vis = vis or NO_HIT }
        it.parts = it.parts or {}
        it.parts[#it.parts + 1] = p
        return p
    end
    local function PartAt(ctx, win, w, x, y, pw, ph)                 -- fixed parts of the window itself
        local p = Part(ctx, { win = win }, w, x, y, pw, ph)
        pcall(function() p.slot:SetOffsets({ Left = x, Top = y, Right = pw, Bottom = ph }) end)
        return p
    end
    local function NativeAt(ctx, win, rect, x, y, w, h, fn)          -- a clone button on the window itself
        if not ctx.btnClass then return nil end
        local ok, b = pcall(function()
            local b = WBL():Create(ctx.pc, ctx.btnClass, ctx.pc)
            pcall(function() b.ButtonText = FText(""); b.Text:SetText(FText("")) end)
            Flat(b)
            pcall(function() b:SetRenderOpacity(0) end)
            return b
        end)
        if not (ok and V(b)) then return nil end
        local p = PartAt(ctx, win, b, x, y, w, h)
        p.vis = 0
        pcall(function() b:SetVisibility(0) end)
        local okN, name = pcall(function() return b:GetFullName() end)
        if okN then UI.actions[name] = { fn = fn, win = win } end
        if rect then rect.native = true end
        return p
    end
    local function Place(win)
        for _, it in ipairs(win.items) do
            for _, p in ipairs(it.parts or {}) do
                if V(p.w) and (it.x or it.hiddenNow) then
                    local px, py, key
                    if it.hiddenNow then key = "h"   -- a hidden item may have no position yet
                    else px, py = math.floor(it.x + (p.dx or 0) + 0.5), math.floor(it.y + (p.dy or 0) + 0.5); key = px .. "," .. py end
                    if p.key ~= key then
                        p.key = key
                        if it.hiddenNow then pcall(function() p.w:SetVisibility(COLLAPSED) end)
                        else
                            pcall(function() p.slot:SetOffsets({ Left = px, Top = py, Right = p.pw, Bottom = p.ph }) end)
                            pcall(function() p.w:SetVisibility(p.hidden and COLLAPSED or p.vis) end)
                        end
                    end
                end
            end
        end
        win.placeDirty = false
    end
    local function SetVis(p, shown)
        p.hidden = not shown
        if V(p.w) and p.key ~= "h" then pcall(function() p.w:SetVisibility(shown and p.vis or COLLAPSED) end) end
    end
    local function Tint(p, c) if p and V(p.w) then pcall(function() p.w:SetBrushColor(c) end) end end
    local function SetText(p, s) if p and V(p.w) then pcall(function() (p.t or p.w):SetText(FText(s)) end) end end
    -- Alignment is set on the Border (its content alignment) and on the content's own slot: either one may be ignored.
    local function Align(box, label, h, v)
        pcall(function() box:SetContent(label) end)
        pcall(function() box:SetHorizontalAlignment(h); box:SetVerticalAlignment(v) end)
        pcall(function() local sl = label.Slot; sl:SetHorizontalAlignment(h); sl:SetVerticalAlignment(v) end)
        pcall(function() local pd = box.Padding; pd.Left, pd.Top, pd.Right, pd.Bottom = 0, 0, 0, 0 end)
    end
    -- a text in a box `w` x `h` at (dx, dy) of its item, centred vertically by the layout (not by a guess at the font's line
    -- height); just 0 left, 1 centre, 2 right. The part's .t is the TextBlock (colour, text), .w the box.
    local function TextPart(ctx, it, str, size, color, face, just, dx, dy, w, h)
        local label = TextBlock(ctx, str, size, color, face, just)
        local box = New(ctx, "Border")
        pcall(function() box:SetBrushColor({ R = 0, G = 0, B = 0, A = 0 }) end)
        pcall(function() box.Background.DrawAs = 0 end)                 -- NoDrawType: only the plate under it draws
        Align(box, label, (just or 0) + 1, 2)
        box:SetVisibility(NO_HIT)
        local p = Part(ctx, it, box, dx, dy, w, h)
        p.t = label
        return p
    end
    local function Grey(v, a) return { R = v, G = v, B = v, A = a or 1 } end

    local Build, PaintItem = {}, {}

    function Build.label(ctx, it)
        it.t = Part(ctx, it, TextBlock(ctx, it.text, it.o.size or 15, it.o.color or St.INK, it.o.face, nil), 0, 0, it.w, it.h)
        pcall(function() it.t.w:SetAutoWrapText(true) end)
    end
    function PaintItem.label(it) SetText(it.t, it.text) end
    function Build.space() end

    -- a transparent clone of the game's menu button over a clickable area: the engine tells us it was clicked (one hook on
    -- its click event queues the clone's name; UI.Step runs fn). This is what the mods menu does and it is proven in game.
    -- Returns the part, or nil when there is no such class (then the polled mouse rectangle clicks instead).
    local function Native(ctx, it, rect, dx, dy, w, h, fn)
        if not (ctx.btnClass and fn) then return nil end
        local ok, b = pcall(function()
            local b = WBL():Create(ctx.pc, ctx.btnClass, ctx.pc)
            pcall(function() b.ButtonText = FText(""); b.Text:SetText(FText("")) end)
            Flat(b)
            pcall(function() b:SetRenderOpacity(0) end)   -- invisible whatever the style says; still takes the click
            return b
        end)
        if not (ok and V(b)) then return nil end
        local p = Part(ctx, it, b, dx, dy, w, h, 0)
        local okN, name = pcall(function() return b:GetFullName() end)
        if okN then UI.actions[name] = { fn = fn, win = it.win } end
        p.clone, p.rect = true, rect
        if rect then rect.native = true end
        return p
    end

    -- a label that sits in the middle of its plate whatever the font's metrics: the plate (a Border) holds it, centred both ways
    local function Centred(plate, label)
        Align(plate, label, 2, 2)
        return { w = label }
    end
    function Build.button(ctx, it)
        local plate = New(ctx, "Border")
        if not Skin(plate, ctx.skin.btn, 1, nil, nil, nil, true) then pcall(function() plate:SetBrushColor(St.WASH) end) end
        plate:SetVisibility(NO_HIT)
        it.plate = Part(ctx, it, plate, 0, 0, it.w, it.h)
        Native(ctx, it, it.rects[1], 0, 0, it.w, it.h, function() it.fire() end)
        -- the plate holds nothing (it always fills its cell); the text is a separate transparent box of the same size, centred
        it.label = TextPart(ctx, it, it.text, it.o.size or 16, St.INK, ctx.head, 1, 0, 0, it.w, it.h)   -- the launcher's big button: the stencil font
        if it.hint then it.hintP = TextPart(ctx, it, it.hint, 12, St.DIM, nil, 2, -10, 0, it.w, it.h) end
    end
    function PaintItem.button(it)
        local v = it.disabled and 0.47 or it.down and 0.6 or it.hot and 1 or 0.8
        Tint(it.plate, Grey(v, 1))
        SetText(it.label, it.text)
        if V(it.label.w) then pcall(function() it.label.t:SetColorAndOpacity({ SpecifiedColor = it.disabled and St.DIM or it.hot and { R = 1, G = 1, B = 1, A = 1 } or St.INK, ColorUseRule = 0 }) end) end
        if it.hintP then SetText(it.hintP, it.hint) end
    end

    UI.EM = 0.95
    function Build.buttons(ctx, it)
        it.cellP = {}
        -- one whole-pixel font size for the whole control: the largest that fits the tightest cell with 7 px padding each side
        -- (UI.EM = the game's caps font, a letter is about that many em wide), never below 8
        local size = it.o.size or 14
        for i = 1, it.n do
            local len = utf8.len(it.texts[i]) or #it.texts[i]
            size = math.min(size, math.floor((it.cells[i].w - 14) / (math.max(len, 1) * UI.EM)))
        end
        size = math.max(8, size)
        it.fontSize = size
        for i = 1, it.n do
            local c = it.cells[i]
            local x, y = c.x, c.row * (it.bh + it.gap)
            local plate = New(ctx, "Border")
            if not Skin(plate, ctx.skin.btn, 1, nil, nil, nil, true) then pcall(function() plate:SetBrushColor(St.WASH) end) end
            plate:SetVisibility(NO_HIT)
            local cp = {}
            cp.plate = Part(ctx, it, plate, x, y, c.w, it.bh)
            Native(ctx, it, c.rect, x, y, c.w, it.bh, function() it.fire(i) end)
            cp.label = TextPart(ctx, it, it.texts[i], size, St.INK, nil, 1, x, y, c.w, it.bh)
            it.cellP[i] = cp
        end
    end
    function PaintItem.buttons(it)
        for i = 1, it.n do
            local cp = it.cellP[i]
            local off = (it.enabled and not it.enabled(i)) or false
            local on = it.active ~= nil and ((type(it.active) == "function" and it.active(i)) or it.active == i)
            Tint(cp.plate, Grey(off and 0.47 or it.hot[i] and 1 or on and 1 or 0.8, 1))
            SetText(cp.label, it.texts[i])
            if V(cp.label.w) then pcall(function() cp.label.t:SetColorAndOpacity({ SpecifiedColor = on and St.AMBER or it.hot[i] and { R = 1, G = 1, B = 1, A = 1 } or St.INK, ColorUseRule = 0 }) end) end
        end
    end

    function Build.toggle(ctx, it)
        local tex = Kit.Asset(it.value and St.SW_ON or St.SW_OFF)
        it.sw = Part(ctx, it, Image(ctx, tex, 36, 36), 0, math.floor((it.h - 36) / 2), 36, 36)
        Native(ctx, it, it.rects[1], 0, 0, it.w, it.h, function() it.flip() end)
        local size = it.o.size or 14
        it.label = TextPart(ctx, it, it.text, size, St.INK, nil, 0, 46, 0, it.w - 46, it.h)
        it.shownValue = it.value
    end
    function PaintItem.toggle(it)
        if it.shownValue ~= it.value and V(it.sw.w) then
            it.shownValue = it.value
            local tex = Kit.Asset(it.value and St.SW_ON or St.SW_OFF)
            if tex then pcall(function() it.sw.w:SetBrushFromTexture(tex, false) end) end
        end
        pcall(function() it.label.t:SetColorAndOpacity({ SpecifiedColor = it.hot and St.AMBER or St.INK, ColorUseRule = 0 }) end)
    end

    -- the engine's Slider with the game's track and handle, written field by field before it enters the tree
    local function SliderWidget(ctx, it)
        local sl = New(ctx, "Slider")
        pcall(function() sl.MinValue = it.o.min; sl.MaxValue = it.o.max; sl.StepSize = (it.o.step and it.o.step > 0) and it.o.step or 0 end)
        pcall(function() sl.MouseUsesStep = true; sl.Value = it.value end)
        pcall(function()
            local st = sl.WidgetStyle
            local bar, thumb = Kit.Asset(St.TRACK), Kit.Asset(St.THUMB)
            if bar then for _, k in ipairs({ "NormalBarImage", "HoveredBarImage", "DisabledBarImage" }) do Brush(st[k], bar, 329, 12) end end
            if thumb then for _, k in ipairs({ "NormalThumbImage", "HoveredThumbImage", "DisabledThumbImage" }) do Brush(st[k], thumb, 34, 23) end end
            st.BarThickness = 12
        end)
        return sl
    end
    function Build.slider(ctx, it)
        local size = it.o.size or 14
        it.label = TextPart(ctx, it, it.text, size, St.INK, nil, 0, 0, 0, it.labelW, it.h)
        it.sw = Part(ctx, it, SliderWidget(ctx, it), it.labelW, math.floor((it.h - 26) / 2), it.trackW, 26, 0)
        it.num = TextPart(ctx, it, "", size, St.AMBER, nil, 2, it.w - it.valueW, 0, it.valueW, it.h)
        it.shown, it.sv, it.pollAt = nil, nil, 0
    end
    local function SliderText(it, v) return it.o.format and it.o.format(v) or (Kit.Config.Format(v) .. (it.o.unit or "")) end
    function PaintItem.slider(it)
        if it.push and V(it.sw.w) then it.push = false; it.sv = nil; pcall(function() it.sw.w:SetValue(it.value) end) end
        if it.shown ~= it.value then it.shown = it.value; SetText(it.num, SliderText(it, it.value)) end
    end
    -- the slider has no event: read it 5 times a second. While it moves the number follows; once it stood still for one
    -- poll (released) the value is final, and the handle snaps to the step grid.
    local function PollSlider(it, now)
        if not (it.built and it.sw and V(it.sw.w)) or now < (it.pollAt or 0) then return end
        it.pollAt = now + 0.2
        local ok, sv = pcall(function() return it.sw.w:GetValue() end)
        if not ok or type(sv) ~= "number" then return end
        local eps = 1e-4 * math.max(1, math.abs(sv))
        if it.sv == nil then it.sv = sv
        elseif math.abs(sv - it.sv) > eps then
            it.sv, it.drag = sv, true
            local v = Snap(it, sv)
            if v ~= it.value then it.value = v; Dirty(it); Call(it.fn, it, v, false) end
        elseif it.drag then
            it.drag = false
            local v = Snap(it, sv)
            it.value = v
            Dirty(it)
            if math.abs(v - sv) > eps then pcall(function() it.sw.w:SetValue(v) end) end
            it.sv = nil
            Call(it.fn, it, v, true)
        end
    end
    UI.PollSlider = PollSlider

    function Build.field(ctx, it)
        local plate = New(ctx, "Border")
        if not Skin(plate, ctx.skin.field, 1, nil, nil, nil, true) then pcall(function() plate:SetBrushColor(St.WASH) end) end
        plate:SetVisibility(NO_HIT)
        it.plate = Part(ctx, it, plate, 0, 0, it.w - 44, it.h)
        local e = New(ctx, "EditableText")
        pcall(function() Face(e.WidgetStyle.Font, 13, ctx.body) end)
        pcall(function() Paint(e.WidgetStyle.ColorAndOpacity, St.INK) end)
        pcall(function() e:SetHintText(FText(it.hint)) end)
        e:SetText(FText(it.text))
        it.edit = Part(ctx, it, e, 10, 4, it.w - 64, it.h - 8, 0)     -- Visible: the engine's own click and typing
        it.rects[1].native = true
        local cp = New(ctx, "Border")
        if not Skin(cp, ctx.skin.btn, 1, nil, nil, nil, true) then pcall(function() cp:SetBrushColor(St.WASH) end) end
        cp:SetVisibility(NO_HIT)
        Part(ctx, it, cp, it.w - 40, 0, 40, it.h)
        Native(ctx, it, it.rects[2], it.w - 40, 0, 40, it.h, function() it:SetText("") end)
        TextPart(ctx, it, "x", 14, St.INK, nil, 1, it.w - 40, 0, 40, it.h)
        it.read = it.text
    end
    function PaintItem.field(it)
        if it.pushText then it.pushText = false; it.read = it.text; SetText(it.edit, it.text) end
        if it.wantFocus then it.wantFocus = false; pcall(function() it.edit.w:SetKeyboardFocus() end) end
        if it.wantBlur then it.wantBlur = false; pcall(function() WBL():SetFocusToGameViewport() end) end
    end

    function Build.section(ctx, it)
        local bar = New(ctx, "Border")
        if not Skin(bar, ctx.skin.bar, 1, nil, nil, nil, true) then pcall(function() bar:SetBrushColor(St.WASH) end) end
        bar:SetVisibility(NO_HIT)
        it.plate = Part(ctx, it, bar, 0, 0, it.w, it.h)
        Native(ctx, it, it.rects[1], 0, 0, it.w, it.h, function() it.click() end)
        it.label = TextPart(ctx, it, "", it.o.size or 14, St.INK, nil, 0, 46, 0, it.w - 46 - 56, it.h)   -- after the plate's left cap
        local tex = Kit.Asset("/Game/Icons/Survival/64x64/T_Arrow_64x64.T_Arrow_64x64")      -- the game's arrow: up = open, down = folded
        if tex then it.arrow = Part(ctx, it, Image(ctx, tex, 20, 20, St.INK), it.w - 62, math.floor((it.h - 20) / 2), 20, 20) end
    end
    function PaintItem.section(it)
        SetText(it.label, it.text .. (it.shownCount and it.folded and ("  (" .. it.shownCount .. ")") or ""))
        if it.arrow and V(it.arrow.w) then pcall(function() it.arrow.w:SetRenderTransformAngle(it.folded and 180 or 0) end) end
        Tint(it.plate, Grey(it.hot and 1 or 0.8))
        it.win.layoutDirty = true
    end

    function Build.bar(ctx, it)
        local y = 0
        if it.text ~= "" then
            it.label = Part(ctx, it, TextBlock(ctx, it.text, 12, St.DIM, nil, 0), 0, 0, it.w, 16)
            y = 14
        end
        local pb = New(ctx, "ProgressBar")
        pcall(function()                                          -- exactly what StatusBar does (seen working in game)
            local st = pb.WidgetStyle
            local tex = Kit.Asset(St.STATBAR)
            st.FillImage.ResourceObject = tex
            st.BackgroundImage.ResourceObject = tex
            st.BackgroundImage.TintColor = { SpecifiedColor = { R = 0.35, G = 0.35, B = 0.33, A = 0.6 }, ColorUseRule = 0 }
            for _, b in ipairs({ st.FillImage, st.BackgroundImage }) do b.DrawAs = 3; b.Margin = { Left = 0, Top = 0, Right = 0, Bottom = 0 } end
            pb:SetWidgetStyle(st)
        end)
        it.pb = Part(ctx, it, pb, 0, y, it.w, it.h - y)
    end
    function PaintItem.bar(it)
        if V(it.pb.w) then
            pcall(function() it.pb.w:SetPercent(it.value) end)
            pcall(function() it.pb.w:SetFillColorAndOpacity(it.color) end)
        end
    end

    local function PlaceIcon(p, tex, bw, bh, ox, oy)               -- fit the picture in its box, centred, whole pixels
        local iw, ih = Fit(tex, bw, bh)
        p.dx, p.dy, p.pw, p.ph, p.key = ox + (bw - iw) // 2, oy + (bh - ih) // 2, iw, ih, nil
        return iw, ih
    end
    function Build.icon(ctx, it)
        local tex = UI.Texture(ctx, it.src, it.win.mod.name)
        local iw, ih = it.w, it.h
        if tex then iw, ih = Fit(tex, it.w, it.h) end
        it.img = Part(ctx, it, Image(ctx, tex, iw, ih, it.o.tint), (it.w - iw) // 2, (it.h - ih) // 2, iw, ih)
        it.tex = tex
    end
    function PaintItem.icon(it)
        if it.texDirty and V(it.img.w) then
            it.texDirty = false
            local tex = UI.Texture({ pc = Kit.PC() }, it.src, it.win.mod.name)
            if tex then
                local iw, ih = PlaceIcon(it.img, tex, it.w, it.h, 0, 0)
                Brushed(it.img.w, tex, iw, ih)
                it.tex = tex
                Place(it.win)
            end
        end
    end

    function Build.list(ctx, it)
        local rowW = it.w - 16
        it.bg = Part(ctx, it, Plain(ctx, { R = 0, G = 0, B = 0, A = 0.35 }), 0, 0, it.w, it.rows * it.rowH)
        it.rowP = {}
        for i = 1, it.rows do
            local hl = Plain(ctx, St.CLEAR)
            local row = { hl = Part(ctx, it, hl, 0, (i - 1) * it.rowH, rowW, it.rowH) }
            row.clone = Native(ctx, it, it.rects[1], 0, (i - 1) * it.rowH, rowW, it.rowH, function() it:Pick(it.top + i) end)
            row.text = TextPart(ctx, it, "", it.o.size or 14, St.INK, nil, 0, 8, (i - 1) * it.rowH, rowW - 12, it.rowH)
            it.rowP[i] = row
        end
        it.thumbP = Part(ctx, it, Plain(ctx, { R = 0.6, G = 0.55, B = 0.45, A = 0.7 }), it.w - 14, 0, 12, 24)
        local py = it.rows * it.rowH + 4
        -- pager: two small launcher buttons with the game's arrow (up arrow turned left / right), the page text between them
        local arrow = Kit.Asset("/Game/Icons/Survival/64x64/T_Arrow_64x64.T_Arrow_64x64")
        local function PagerBtn(x, angle, rect, fn)
            local plate = New(ctx, "Border")
            if not Skin(plate, ctx.skin.small, 1, nil, nil, nil, true) then pcall(function() plate:SetBrushColor(St.WASH) end) end
            plate:SetVisibility(NO_HIT)
            local part = Part(ctx, it, plate, x, py, 40, 24)
            Native(ctx, it, rect, x, py, 40, 24, fn)
            local glyph
            if arrow then glyph = Part(ctx, it, Image(ctx, arrow, 14, 14, St.INK), x + 13, py + 5, 14, 14); pcall(function() glyph.w:SetRenderTransformAngle(angle) end)
            else glyph = TextPart(ctx, it, angle < 0 and "<" or ">", 14, St.INK, nil, 1, x, py, 40, 24) end
            return part, glyph
        end
        it.prevP, it.prevG = PagerBtn(0, -90, it.rects[3], function() it:Scroll(-it.rows) end)
        it.nextP, it.nextG = PagerBtn(it.w - 40, 90, it.rects[4], function() it:Scroll(it.rows) end)
        it.range = TextPart(ctx, it, "", 13, St.INK, nil, 1, 46, py, it.w - 92, 24)
    end
    function PaintItem.list(it)
        for i = 1, it.rows do
            local idx, row = it.top + i, it.rowP[i]
            local item = it.items[idx]
            local text = type(item) == "table" and item.text or item
            SetText(row.text, text and Tx(text) or "")
            local c = St.CLEAR
            if item ~= nil then c = idx == it.sel and St.SEL or idx == it.hoverRow and St.WASH or St.CLEAR end
            Tint(row.hl, c)
        end
        local n, h = #it.items, it.rows * it.rowH
        local th = Clamp(math.floor(h * it.rows / math.max(n, it.rows)), 20, h)
        it.thumbP.dy = it.top / math.max(it:Max(), 1) * (h - th)
        it.thumbP.ph = th
        it.thumbP.key = nil
        SetVis(it.thumbP, n > it.rows)
        Tint(it.prevP, Grey(it.top > 0 and 0.8 or 0.47)); Tint(it.nextP, Grey(it.top < it:Max() and 0.8 or 0.47))
        local a, b = it:Range()
        SetText(it.range, n == 0 and "0" or (a .. "-" .. b .. " / " .. n))
        Place(it.win)
    end

    local function Cell(it, i)
        local c, r = (i - 1) % it.cols, math.floor((i - 1) / it.cols)
        return c * (it.cell + it.gap), r * (it.cell + it.gap)
    end
    function Build.grid(ctx, it)
        it.cells = {}
        for i = 1, it.cols * it.rows do
            local x, y = Cell(it, i)
            local b = New(ctx, "Border")
            if not Skin(b, it.o.skin and { Kit.Asset(it.o.skin), 0.1, 0.1 } or nil, 1, Grey(0.9)) then pcall(function() b:SetBrushColor(St.CELL) end) end
            b:SetVisibility(NO_HIT)
            it.cells[i] = { bg = Part(ctx, it, b, x, y, it.cell, it.cell) }
            Native(ctx, it, i == 1 and it.rect or nil, x, y, it.cell, it.cell, function() it:Pick(i) end)
        end
        it.hl = Part(ctx, it, Plain(ctx, { R = 1, G = 1, B = 1, A = 0.12 }), 0, 0, it.cell, it.cell)
        SetVis(it.hl, false)
        it.cellDirty = {}
        for i in pairs(it.data) do it.cellDirty[i] = true end
        it.ctx = nil
    end
    function PaintItem.grid(it, ctx)
        if it.hoverCell and it.cells then
            local x, y = Cell(it, it.hoverCell)
            it.hl.dx, it.hl.dy, it.hl.key = x, y, nil
            SetVis(it.hl, true)
            Place(it.win)
        elseif it.hl then SetVis(it.hl, false) end
        for i in pairs(it.cellDirty or {}) do
            local c, d = it.cells and it.cells[i], it.data[i]
            if c then
                if d and d.icon and not ctx and not c.icon then it.needCtx, UI.wantCtx, UI.dirty[it] = true, true, true; goto keep end
                if d and d.icon and ctx and not c.icon then                          -- icon and count widgets are made when first needed
                    local x, y = Cell(it, i)
                    c.icon = Part(ctx, it, Image(ctx, nil, it.cell - 8, it.cell - 8), x + 4, y + 4, it.cell - 8, it.cell - 8)
                    c.x, c.y = x, y
                    c.count = Part(ctx, it, TextBlock(ctx, "", 12, St.INK, nil, 2), x, y + it.cell - 17, it.cell - 4, 16)
                    c.icon.key, c.count.key = nil, nil
                    Place(it.win)
                end
                if c.icon then
                    SetVis(c.icon, d and d.icon ~= nil)
                    SetVis(c.count, d and d.count ~= nil)
                    if d and d.icon and ctx then
                        local tex = UI.Texture(ctx, d.icon, it.win.mod.name)
                        if tex then
                            local iw, ih = PlaceIcon(c.icon, tex, it.cell - 8, it.cell - 8, c.x + 4, c.y + 4)
                            Brushed(c.icon.w, tex, iw, ih)
                            c.tex = tex
                            Place(it.win)
                        end
                        if d.tint then pcall(function() c.icon.w:SetColorAndOpacity(d.tint) end) end
                    end
                    if d and d.count ~= nil then SetText(c.count, tostring(d.count)) end
                end
                Tint(c.bg, d and d.bg or Grey(1))
            end
            it.cellDirty[i] = nil
            ::keep::
        end
    end

    -- the window itself: plate, content canvas, catcher, title and close button
    local function BuildWindow(ctx, win)
        local root = New(ctx, "Border")
        local plate = Kit.Asset(St.PLATE)
        if plate then
            root:SetBrushFromTexture(plate)
            pcall(function()
                local b, m = root.Background, root.Background.Margin
                b.DrawAs = 1
                m.Left, m.Right, m.Top, m.Bottom = 0.1058, 0.1058, 0.1278, 0.1278
                b.ImageSize.X, b.ImageSize.Y = 252, 209
            end)
            root:SetBrushColor({ R = 0.75, G = 0.75, B = 0.75, A = 0.97 })
        else
            root:SetBrushColor({ R = 0.02, G = 0.02, B = 0.02, A = 0.9 })
        end
        local content = New(ctx, "CanvasPanel")
        content:SetVisibility(SELF_HIT)
        root:SetContent(content)
        win.root, win.content, win.mode = root, content, ctx.mode
        win.chrome = {}
        local title = TextBlock(ctx, Tx(win.title), 24, St.INK, ctx.head, 0)
        if win.dragRect then                                       -- the title is a clone button: pressed = being dragged (as the mods menu)
            local tb = NativeAt(ctx, win, win.dragRect, 0, 0, win.w - 150, TOP - 14, function() end)
            win.titleBtn = tb and tb.w
        end
        win.chrome.title = PartAt(ctx, win, title, PAD, 20, win.w - PAD - 150, 34)
        if win.o.close ~= false then
            local cp = New(ctx, "Border")
            if not Skin(cp, ctx.skin.btn, 1, nil, nil, nil, true) then pcall(function() cp:SetBrushColor(St.WASH) end) end
            cp:SetVisibility(NO_HIT)
            win.chrome.close = PartAt(ctx, win, cp, win.w - PAD - 110, 18, 110, 30)
            NativeAt(ctx, win, win.closeRect, win.w - PAD - 110, 18, 110, 30, function() win:Close("button") end)
            win.chrome.closeT = PartAt(ctx, win, TextBlock(ctx, T("close"), 13, St.INK, nil, 1), win.w - PAD - 110, 23, 110, 24)
        end
        local cs = ctx.canvas:AddChildToCanvas(root)
        win.cs = cs
        win.sized = nil
        pcall(function() cs:SetOffsets({ Left = win.x, Top = win.y, Right = win.w, Bottom = win.h }) end)
        pcall(function() cs:SetZOrder(200 + win.z) end)
        pcall(function() root:SetVisibility(win.open and 0 or COLLAPSED) end)
    end
    local function PlaceWindow(win)
        if not V(win.root) then return end
        local key = string.format("%d,%d,%d,%d", win.x, win.y, win.w, win.h)
        if key ~= win.sized then
            win.sized = key
            pcall(function() win.cs:SetOffsets({ Left = win.x, Top = win.y, Right = win.w, Bottom = win.h }) end)
            if win.catcherSlot then pcall(function() win.catcherSlot:SetOffsets({ Left = 0, Top = 0, Right = win.w, Bottom = win.h }) end) end
            local c = win.chrome
            if c and c.close then
                for _, p in ipairs({ c.close, c.closeT }) do
                    p.dx = win.w - PAD - 110
                    pcall(function() p.slot:SetOffsets({ Left = p.dx, Top = p.dy, Right = p.pw, Bottom = p.ph }) end)
                end
            end
        end
        if win.zDirty then win.zDirty = false; pcall(function() win.cs:SetZOrder(200 + win.z) end) end
        if win.chromeDirty and win.chrome and win.chrome.close then
            win.chromeDirty = false
            Tint(win.chrome.close, Grey(win.closeHot and 1 or 0.82))
        end
    end

    -- ------------------------------------------------------------------ tooltip (one for all windows)
    local tip = { text = nil }
    local function TipFrame(now)
        local h = Input.hover
        local text = h and h.tip
        if type(text) == "function" then text = text(h) end
        if text and now - Input.hoverAt >= 0.35 and Input.x then tip.text, tip.x, tip.y = Tx(text), Input.x + 16, Input.y + 20
        else tip.text = nil end
    end
    local function TipApply(ctx)
        if not tip.text and not V(tip.root) then return end
        if tip.text and not V(tip.root) and ctx then
            local b = New(ctx, "Border")
            if not Skin(b, ctx.skin.small, 1) then pcall(function() b:SetBrushColor({ R = 0.02, G = 0.02, B = 0.02, A = 0.92 }) end) end
            pcall(function() b:SetPadding({ Left = 10, Top = 6, Right = 10, Bottom = 6 }) end)
            tip.label = TextBlock(ctx, "", 13, St.INK, nil, 0)
            b:SetContent(tip.label)
            b:SetVisibility(NO_HIT)
            tip.slot = ctx.canvas:AddChildToCanvas(b)
            pcall(function() tip.slot:SetAutoSize(true) end)
            pcall(function() tip.slot:SetZOrder(9000) end)
            tip.root, tip.shown = b, nil
        end
        if not V(tip.root) then return end
        if tip.text then
            if tip.shown ~= tip.text then tip.shown = tip.text; pcall(function() tip.label:SetText(FText(tip.text)) end) end
            pcall(function() tip.slot:SetPosition({ X = tip.x, Y = tip.y }) end)
            pcall(function() tip.root:SetVisibility(NO_HIT) end)
        else pcall(function() tip.root:SetVisibility(COLLAPSED) end) end
    end

    -- ------------------------------------------------------------------ input mode (shared between mods through two shared values)
    local function Shared(k) local ok, v = pcall(function() return ModRef:GetSharedVariable(k) end); return ok and v or nil end
    local function SetShared(k, v) pcall(function() ModRef:SetSharedVariable(k, v) end) end
    function UI.Acquire(win)
        local n = (Shared("MiseryKit/uiOpen") or 0) + 1
        SetShared("MiseryKit/uiOpen", n)
        win.holds = true
        if n ~= 1 then return end
        local pc = Kit.PC()
        if not pc then return end
        pcall(function()
            if pc.bShowMouseCursor then return end                  -- a menu or the inventory already has the cursor
            WBL():SetInputMode_GameAndUIEx(pc, nil, 0, false, false)
            pc.bShowMouseCursor = true
            pc:SetIgnoreLookInput(true)
            pcall(function() WBL():SetViewportMouseCaptureMode(pc, 0) end)
            SetShared("MiseryKit/uiInput", true)
            UI.setInput = true
        end)
    end
    function UI.Release(win)
        if not win.holds then return end
        win.holds = false
        local n = math.max((Shared("MiseryKit/uiOpen") or 1) - 1, 0)
        SetShared("MiseryKit/uiOpen", n)
        if n > 0 or not Shared("MiseryKit/uiInput") then return end
        SetShared("MiseryKit/uiInput", false)
        UI.setInput = false
        local pc = Kit.PC()
        if not pc then return end
        -- dead: the death screen owns input now; forcing game input and hiding the cursor here left it deaf to the respawn key
        local okD, dead = pcall(function() return pc.Pawn.BP_CharacterComponent.CharacterDead == true end)
        if okD and dead then pcall(function() pc:ResetIgnoreLookInput() end) return end
        if not pcall(function() pc["Misery Game Input"](pc) end) then pcall(function() WBL():SetInputMode_GameOnly(pc, false) end) end
        pcall(function() pc.bShowMouseCursor = false end)
        pcall(function() pc:ResetIgnoreLookInput() end)
    end

    -- ------------------------------------------------------------------ driving it: frame loop, build tick, unload
    local function AnyOpen()
        for _, w in ipairs(UI.windows) do if w.open then return true end end
        return false
    end
    function UI.Flush(ctx)
        if ctx then UI.wantCtx = false end
        for it in pairs(UI.dirty) do
            if it.needCtx and not ctx then goto continue end         -- stays dirty until a build tick has a context
            UI.dirty[it] = nil
            it.needCtx = false
            if it.built and PaintItem[it.kind] then
                local ok, err = pcall(PaintItem[it.kind], it, ctx)
                if not ok then Once("paint:" .. it.kind, "ui paint " .. it.kind .. ": " .. tostring(err)) end
            end
            ::continue::
        end
    end
    -- once per frame while a window is open (the per-frame loop below): the mouse, then widgets that changed
    function UI.Frame()
        if UI.stopped or not AnyOpen() then
            if Input.hover or Input.pressed then Input.Step(nil) end
            return
        end
        local now = os.clock()
        local x, y, down, wheel = UI.Read()
        Input.Step(x, y, down, wheel, now)
        for _, w in ipairs(UI.windows) do                          -- a pressed title clone = the window follows the cursor
            if w.open and V(w.titleBtn) and x then
                local okp, pressed = pcall(function() return w.titleBtn.RootButton:IsPressed() end)
                if okp and pressed == true then
                    if not w.grab then w.grab = { x = x - w.x, y = y - w.y } else UI.Move(w, x - w.grab.x, y - w.grab.y) end
                else w.grab = nil end
            end
        end
        TipFrame(now)
        UI.Flush(nil)
        for _, w in ipairs(UI.windows) do
            if w.open then
                if w.layoutDirty then UI.Relayout(w) end
                PlaceWindow(w)
                if w.placeDirty then Place(w) end
            end
        end
        TipApply(nil)
    end

    -- Drop what the engine owns (after a world change or on unload). Logical state stays; widgets are made again on demand.
    function UI.Drop(win, remove)
        if remove and V(win.root) then pcall(function() win.root:RemoveFromParent() end) end
        win.root, win.content, win.catcher, win.catcherSlot, win.cs, win.chrome, win.sized = nil, nil, nil, nil, nil, nil, nil
        for _, it in ipairs(win.items) do it.built, it.parts, it.key = false, nil, nil end
        for name, a in pairs(UI.actions) do if a.win == win then UI.actions[name] = nil end end
        for _, it in ipairs(win.items) do for _, r in ipairs(it.rects) do r.native = nil end end
        if win.dragRect then win.dragRect.native = nil end
        if win.closeRect then win.closeRect.native = nil end
        win.titleBtn, win.grab = nil, nil
        local keep = {}                                             -- other windows' pending items stay queued
        for _, it in ipairs(UI.queue) do if it.win ~= win then keep[#keep + 1] = it end end
        UI.queue = keep
        if not remove then for _, it in ipairs(win.items) do UI.queue[#UI.queue + 1] = it end end
    end
    function UI.Reset()
        for _, w in ipairs(UI.windows) do UI.Drop(w, false) end
        tip.root = nil
        UI.setInput = false
        local held = {}                                             -- the new player has no cursor yet: take it again
        for _, w in ipairs(UI.windows) do if w.open and w.holds then held[#held + 1] = w; UI.Release(w) end end
        for _, w in ipairs(held) do UI.Acquire(w) end
        if Input.focus then Input.SetFocus(nil) end
        Input.hover, Input.pressed = nil, nil
    end
    function UI.Unload()
        UI.stopped = true
        for _, w in ipairs(UI.windows) do
            if w.holds then UI.Release(w) end
            w.open = false
            UI.Drop(w, true)
            w.rects = {}
        end
        if V(tip.root) then pcall(function() tip.root:RemoveFromParent() end) end
        tip.root = nil
        if UI.loop then pcall(CancelDelayedAction, UI.loop); UI.loop = nil end
        UI.windows, UI.queue, UI.dirty, UI.actions, UI.clicks = {}, {}, {}, {}, {}
        Input.hover, Input.pressed, Input.focus = nil, nil, nil
    end

    -- a text field's typed text, 5 times a second; a lost widget (level change) drops the window's handles
    local function Poll(now)
        for _, w in ipairs(UI.windows) do
            if w.open and w.root and not V(w.root) then UI.Drop(w, false) end
            if w.open then
                for _, it in ipairs(w.items) do
                    if it.kind == "field" and it.built and it.edit and V(it.edit.w) then
                        pcall(function()
                            local has = it.edit.w:HasKeyboardFocus() == true
                            if has and not it.focused then Input.SetFocus(it.rects[1])      -- clicked natively
                            elseif not has and it.focused and Input.focus == it.rects[1] then Input.SetFocus(nil) end
                            local s = it.edit.w:GetText():ToString()
                            if s ~= it.read then
                                it.read, it.text = s, s
                                if it.fn then Call(it.fn, it, s) end
                            end
                        end)
                    end
                end
            end
        end
        if UI.setInput then                                         -- the game took the cursor or the Esc menu came up: give the input back
            local pc = Kit.PC()
            local gone = false
            pcall(function() gone = V(pc.EscMenu) or pc.ShowHUD == false or not pc.bShowMouseCursor end)
            if gone then for _, w in ipairs(UI.windows) do if w.open and w.cursor then w:Close("game") end end end
        end
    end

    -- Build tick: a few widgets per tick, within a share of the kit's frame budget. No handle is kept between ticks except
    -- the finished widgets themselves (checked with V where used).
    UI.PerTick = 12
    function UI.Step(now)
        local cl = UI.clicks                                       -- clicks the engine's buttons reported (queued by the hook)
        if #cl > 0 then
            UI.clicks = {}
            for _, name in ipairs(cl) do
                local a = UI.actions[name]
                if a then Call(a.fn, nil) end
            end
        end
        Poll(now)
        local t = os.clock()
        for _, w in ipairs(UI.windows) do
            if w.open then for _, it in ipairs(w.items) do if it.kind == "slider" then UI.PollSlider(it, t) end end end
        end
        if t >= (UI.mipAt or 0) then                               -- streamed icons fall back to a low mip: ask again
            UI.mipAt = t + 20
            for _, w in ipairs(UI.windows) do
                if w.open then
                    for _, it in ipairs(w.items) do
                        if it.tex and V(it.tex) then St.ForceMips(it.tex) end
                        for _, c in ipairs(it.cells or {}) do if c.tex and V(c.tex) then St.ForceMips(c.tex) end end
                    end
                end
            end
        end
        local need = {}
        for _, w in ipairs(UI.windows) do
            if w.open and not w.root then need[#need + 1] = w end
        end
        if #need == 0 and #UI.queue == 0 and not tip.text and not UI.wantCtx then
            for _, w in ipairs(UI.windows) do
                if w.shownDirty and V(w.root) then
                    w.shownDirty = false
                    pcall(function() w.root:SetVisibility(w.open and 0 or COLLAPSED) end)
                end
            end
            return
        end
        local t0, budget = os.clock(), Kit.LIMITS.budgetMs / 3000
        local ctx
        local built = 0
        for _, w in ipairs(need) do
            ctx = ctx or Ctx(w)
            if not ctx then break end
            local ok, err = pcall(BuildWindow, ctx, w)
            if not ok then
                Log("could not build window " .. w.id .. ": " .. tostring(err))
                if V(w.root) then pcall(function() w.root:RemoveFromParent() end) end
                w.root, w.failed = nil, (w.failed or 0) + 1
                if w.failed >= 3 then w.open = false; Log("window " .. w.id .. " closed after 3 failed builds") end
            else
                built = built + 3
                if w.mode == "menu" then UI.menuSeen = true end
            end
        end
        local rest = {}
        for i, it in ipairs(UI.queue) do
            local w = it.win
            if built >= UI.PerTick or os.clock() - t0 > budget or not V(w.root) then rest[#rest + 1] = it
            elseif it.built then -- already done
            else
                ctx = ctx or Ctx(w)
                local k = it.kind
                if not ctx then rest[#rest + 1] = it
                else
                    local ok, err = pcall(function()
                        if Build[k] then Build[k](ctx, it) end
                        it.built = true
                        if PaintItem[k] then PaintItem[k](it, ctx) end
                    end)
                    if not ok then
                        Once("build:" .. k, "ui build " .. k .. ": " .. tostring(err))
                        it.built = true                              -- not retried every tick
                    end
                    built = built + (it.cost or 1)
                    w.layoutDirty = true
                end
            end
        end
        UI.queue = rest
        ctx = ctx or ((tip.text or UI.wantCtx) and Ctx(nil)) or nil
        for _, w in ipairs(UI.windows) do
            if w.open and V(w.root) then
                if w.layoutDirty then UI.Relayout(w) end
                if w.placeDirty then Place(w) end
                PlaceWindow(w)
                if w.shownDirty then w.shownDirty = false; pcall(function() w.root:SetVisibility(w.open and 0 or COLLAPSED) end) end
            elseif V(w.root) and w.shownDirty then
                w.shownDirty = false
                pcall(function() w.root:SetVisibility(COLLAPSED) end)
            end
        end
        UI.Flush(ctx)
        TipApply(ctx)
    end

    -- Called by the first window: ties the UI to this mod's tick, world changes, unload and the per-frame loop.
    function UI.Bind(M)
        UI.mod = M
        M:Every(0.05, "ui", function(now) UI.Step(now) end)
        M:OnWorld(function() UI.Reset() end)
        M:OnUnload(function() UI.Unload() end)
        pcall(function()                                            -- clicks of our clone buttons (one hook per Lua state)
            UI.clickHook = M:Hook(St.CLICK, function(ctx)
                local ok, name = pcall(function() return ctx:get():GetFullName() end)
                if ok and UI.actions[name] then UI.clicks[#UI.clicks + 1] = name end
            end)
        end)
        pcall(function()                                            -- the title screen: only look for its canvas once it was built
            M:Hook(St.MAIN_CONSTRUCT, function() UI.menuSeen = true end)
        end)
        if LoopInGameThreadAfterFrames then
            UI.loop = LoopInGameThreadAfterFrames(1, function()
                if UI.stopped then return end
                M:Run("ui frame", UI.Frame)
            end)
        end
    end
end
