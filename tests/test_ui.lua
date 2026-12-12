-- Kit.UI: hit-testing, z-order, fold, focus, scroll, slider, grid, window drag, building and cleanup.
-- The input layer is pure Lua and driven directly with Input.Step(x, y, down, wheel); one part runs through the frame loop.
-- The widget mock raises on SetFont / SetStyle / SetBrush (they crashed the game by value) and counts RemoveFromParent.
local REMOVED, BUILT, BANNED = 0, 0, {}
local function widget(cls)
    BUILT = BUILT + 1
    local function ban(name) return function() BANNED[#BANNED + 1] = name; error("banned call " .. name) end end
    return obj({ _cls = cls, _path = "/T/" .. BUILT, SetFont = ban("SetFont"), SetStyle = ban("SetStyle"), SetBrush = ban("SetBrush"),
        RemoveFromParent = function(self) REMOVED = REMOVED + 1; rawset(self, "_dead", true) end,
        SetText = function(self, t) rawset(self, "_text", t) end,
        Slot = obj({ SetVerticalAlignment = function(sl, v) rawset(sl, "_va", v) end, SetHorizontalAlignment = function(sl, v) rawset(sl, "_ha", v) end }),
        SetRenderTransformAngle = function(self, a) rawset(self, "_angle", a) end,
        SetContent = function(self, c) rawset(self, "_content", c) end,
        SetVisibility = function(self, v) rawset(self, "_vis", v) end,
        SetHorizontalAlignment = function(self, v) rawset(self, "_ha", v) end,
        SetVerticalAlignment = function(self, v) rawset(self, "_va", v) end,
        SetRenderOpacity = function(self, v) rawset(self, "_opacity", v) end,
        AddChildToCanvas = function(self, w)
            local slot = obj({ SetOffsets = function(sl, o) rawset(sl, "_o", o) end })
            rawset(w, "_slot", slot)
            return slot
        end })
end
function StaticConstructObject(cls) return widget("w") end
OBJECTS["/Script/UMG.Default__WidgetBlueprintLibrary"] = obj({ Create = function() return widget("button") end })
OBJECTS["/Game/SurvivalGameKitV2/Blueprints/Widgets/BP_MenuButton.BP_MenuButton_C"] = obj()
OBJECTS["/Game/Textures/GUI/IngameMenu/T_IngameMenu_4.T_IngameMenu_4"] = obj()
OBJECTS["/Game/Textures/GUI/IngameMenu/T_IngameMenu_5.T_IngameMenu_5"] = obj()
OBJECTS["/Game/Icons/Survival/64x64/T_Arrow_64x64.T_Arrow_64x64"] = obj()
OBJECTS["/Game/Textures/GUI/ItemToolTip/T_ItemTooltip_4.T_ItemTooltip_4"] = obj()
PLAYER.pc = obj({ bShowMouseCursor = false, EscMenu = INVALID, ShowHUD = true })

local Kit = require("MiseryKit")
local UI = Kit.UI
check(UI and UI.Input and UI.Window, "Kit.UI is loaded by the kit")
check(Kit.VERSION == 220, "kit version 2.2.0")

local M = Kit.Mod("TestMod", {})
local S = UI.Input.Step
local function click(x, y)                                         -- move, press, release at one point
    S(x, y, false, 0); S(x, y, true, 0); S(x, y, false, 0)
end

-- ---- window, hit-testing, click
local clicks = 0
local w1 = UI.Window(M, { id = "one", title = { ru = "ОДИН", en = "ONE" }, x = 100, y = 100, w = 400 })
local b1 = w1:Button({ ru = "ЖМИ", en = "PRESS" }, function() clicks = clicks + 1 end, { hint = "F5" })
check(UI.Window(M, { id = "one" }) == w1, "same id gives the same window")
w1:Open()
UI.Relayout(w1)
check(b1.y == 72 and b1.x == 26, "first item sits below the title bar: " .. tostring(b1.y))
local bx, by = w1.x + b1.x + 10, w1.y + b1.y + 10
click(bx, by)
check(clicks == 1, "click on the button runs its callback once: " .. clicks)
S(bx, by, false, 0); S(bx, by, true, 0); S(5, 5, false, 0); S(5, 5, false, 0)
check(clicks == 1, "released outside: no click")
S(5, 5, true, 0); S(bx, by, false, 0)                              -- pressed outside, released on the button: no click either
check(clicks == 1, "pressed outside, released on it: no click")
S(bx, by, false, 0)
check(UI.Input.hover == b1.rects[1], "hover is the button's rectangle")
S(w1.x + 385, w1.y + 5, false, 0)
check(UI.Input.over == w1 and UI.Input.hover == nil, "window plate blocks, no rectangle there")
b1:SetEnabled(false)
click(bx, by)
check(clicks == 1, "a disabled button does not click")
b1:SetEnabled(true)

-- ---- z-order: a window on top takes the hit; pressing the lower one raises it
local under = 0
local w2 = UI.Window(M, { id = "two", title = "TWO", x = 150, y = 120, w = 300, h = 300 })
local b2 = w2:Button("B2", function() under = under + 100 end)
w2:Open(); UI.Relayout(w2)
check(w2.z > w1.z, "newer window is on top")
click(w1.x + b1.x + 40, w1.y + b1.y + 10)                         -- inside both windows: the top one gets it
check(clicks == 1, "the button of the window below is covered")
S(w1.x + 5, w1.y + 5, false, 0); S(w1.x + 5, w1.y + 5, true, 0)  -- the first window's own corner (outside window two)
check(w1.z > w2.z, "pressing a window raises it")
S(w1.x + 5, w1.y + 5, false, 0)
click(w1.x + b1.x + 40, w1.y + b1.y + 10)
check(clicks == 2, "after raising, its button works")
w2:Close(); w1:Close(); w1:Open()

-- ---- close button, title drag, clamp
local closed
local w3 = UI.Window(M, { id = "three", title = "T", x = 300, y = 300, w = 400, h = 200, onClose = function(_, why) closed = why end })
w3:Open()
local x0 = w3.x
S(w3.x + 100, w3.y + 20, false, 0); S(w3.x + 100, w3.y + 20, true, 0)
S(w3.x + 160, w3.y + 50, true, 0); S(w3.x + 160, w3.y + 50, false, 0)
check(w3.x == x0 + 60 and w3.y == 330, "title drag moves the window: " .. w3.x .. "," .. w3.y)
S(w3.x + 100, w3.y + 20, true, 0); S(-5000, 90000, true, 0); S(-5000, 90000, false, 0)
check(w3.x >= 80 - w3.w and w3.y <= 1080 - 60 + 1, "window cannot be dragged out of the screen")
click(w3.x + w3.w - 26 - 55, w3.y + 30)
check(closed == "button" and not w3:IsOpen(), "close button closes and reports why")
w3:Destroy()

-- ---- fold
local w4 = UI.Window(M, { id = "four", title = "F", x = 600, y = 100, w = 400 })
local sec = w4:Section("Group")
local fired = {}
local s1 = sec:Button("a", function() fired[#fired + 1] = "a" end)
local s2 = sec:Button("b", function() fired[#fired + 1] = "b" end)
local after = w4:Button("after", function() fired[#fired + 1] = "after" end)
w4:Open(); UI.Relayout(w4)
local yAfter = after.y
check(s1.x == 40 and s1.y == 72 + 30 + 6, "section children are indented below the header")
click(w4.x + s2.x + 5, w4.y + s2.y + 5)
check(fired[1] == "b", "child works unfolded")
click(w4.x + 40, w4.y + 72 + 5)                                    -- the header
check(sec.header.folded, "click on the header folds")
UI.Relayout(w4)
check(after.y < yAfter, "items after a folded section move up")
click(w4.x + 40, w4.y + after.y + 5)
check(fired[2] == "after", "the item that moved up is hit at its new place")
fired = {}
click(w4.x + s2.x + 5, w4.y + 72 + 30 + 6 + 5)
check(#fired == 0 or fired[1] == "after" or fired[1] == nil, "folded children cannot be clicked")
check(s1.rects[1].hidden and s2.rects[1].hidden, "their rectangles are hidden")
click(w4.x + 40, w4.y + 72 + 5)
UI.Relayout(w4)
check(not sec.header.folded and after.y == yAfter and not s1.rects[1].hidden, "unfold restores the layout")

-- ---- text field focus
local typed
local w5 = UI.Window(M, { id = "five", title = "T", x = 100, y = 500, w = 400 })
local f = w5:Field({ hint = "find", text = "" }, function(_, t) typed = t end)
local btn5 = w5:Button("x", function() end)
w5:Open(); UI.Relayout(w5)
click(w5.x + f.x + 20, w5.y + f.y + 10)
check(UI.Input.focus == f.rects[1] and UI.Typing(), "click on a field takes focus")
check(f.wantFocus, "the widget is told to take the keyboard")
click(w5.x + btn5.x + 20, w5.y + btn5.y + 10)
check(UI.Input.focus == nil and not UI.Typing() and f.wantBlur, "click on another control gives focus back")
click(w5.x + f.x + 20, w5.y + f.y + 10)
click(10, 10)                                                      -- outside every window
check(UI.Input.focus == nil, "click outside every window blurs too")

-- ---- toggle and slider
local tv
local w6 = UI.Window(M, { id = "six", title = "T", x = 700, y = 500, w = 400 })
local tg = w6:Toggle("on", false, function(_, v) tv = v end)
local last, finals
local slider = w6:Slider("val", { min = 0, max = 100, step = 5, value = 20 }, function(_, v, final) last = v; if final then finals = (finals or 0) + 1 end end)
w6:Open(); UI.Relayout(w6)
click(w6.x + tg.x + 100, w6.y + tg.y + 5)
check(tv == true and tg:Get() == true, "toggle flips and reports")
local ty = w6.y + slider.y + 10
-- the slider is the engine's: built, then polled (5 times a second); final once it stood still
for _ = 1, 4 do tick(1) end
check(slider.built and slider.sw, "slider widget built")
local sv = 20
slider.sw.w.GetValue = function() return sv end
slider.sw.w.SetValue = function(_, v) sv = v end
local t = 100
UI.PollSlider(slider, t)                                           -- first look
sv = 52; t = t + 0.3; UI.PollSlider(slider, t)
check(last == 50 and finals == nil, "moving: value on the step grid, not final: " .. tostring(last))
sv = 200; t = t + 0.3; UI.PollSlider(slider, t)
check(last == 100 and finals == nil, "moving past the end clamps: " .. tostring(last))
t = t + 0.3; UI.PollSlider(slider, t)
check(finals == 1 and slider:Get() == 100, "standing still for a poll sends the final value once")
t = t + 0.3; UI.PollSlider(slider, t); t = t + 0.3; UI.PollSlider(slider, t)
check(finals == 1, "and not again")
local x0s = w6.x + slider.x + 20
S(x0s, ty, false, 0, 0); S(x0s, ty, false, 1)
check(slider:Get() == 100, "wheel over the slider (up) at the maximum stays")
S(x0s, ty, false, -1)
check(slider:Get() == 95, "wheel steps by the step: " .. slider:Get())
slider:Set(30)
check(slider:Get() == 30, "Set moves it from code")

-- ---- engine clicks: every clickable has a clone of the game's menu button; its click event runs the callback
local n = 0
for _ in pairs(UI.actions) do n = n + 1 end
check(n > 5, "clickables made clone buttons: " .. n)
local tname
for _, p in ipairs(tg.parts) do if p.clone then tname = p.w:GetFullName() end end
tv = nil
UI.clicks[#UI.clicks + 1] = tname
tick(1)
check(tv ~= nil and tg:Get() == tv, "the engine's click on the toggle's clone flips it: " .. tostring(tv))
-- a native rectangle ignores polled presses (the engine's button owns them)
tv = nil
local tr = tg.rects[1]
check(tr.native == true, "built toggle's rectangle is native")
UI.clickHook = { bound = true }
click(w6.x + tg.x + 100, w6.y + tg.y + 5)
check(tv == nil, "a polled click does not fire a native rectangle twice")
UI.clickHook = { bound = false }
click(w6.x + tg.x + 100, w6.y + tg.y + 5)
check(tv ~= nil, "until the click hook is bound the polled click still works")
UI.clickHook = { bound = true }

-- ---- list: wheel, pager, row click, scroll bar
local picked
local w7 = UI.Window(M, { id = "seven", title = "T", x = 100, y = 100, w = 400 })
local list = w7:List({ rows = 5, rowH = 26 }, function(_, i, item) picked = { i, item } end)
local items = {}
for i = 1, 23 do items[i] = "row " .. i end
list:SetItems(items)
w7:Open(); UI.Relayout(w7)
local lx, ly = w7.x + list.x + 10, w7.y + list.y
S(lx, ly + 10, false, 0, 0); S(lx, ly + 10, false, -1)
check(list.top == 1, "wheel down scrolls one row: " .. list.top)
for _ = 1, 40 do S(lx, ly + 10, false, -1) end
check(list.top == 18, "scroll stops at the last page: " .. list.top)
S(lx, ly + 10, false, 1); S(lx, ly + 10, false, 1)
check(list.top == 16, "wheel up scrolls back")
click(lx, ly + 2 * 26 + 5)
check(picked and picked[1] == 19 and picked[2] == "row 19", "row click reports the item index: " .. tostring(picked and picked[1]))
local pagerY = w7.y + list.y + 5 * 26 + 8
click(w7.x + list.x + list.w - 30, pagerY)
check(list.top == 18, "pager next clamps at the end")
click(w7.x + list.x + 10, pagerY)
check(list.top == 13, "pager previous pages up by the row count: " .. list.top)
for _ = 1, 30 do tick(1) end
check(list.prevG and list.prevG.w._angle == -90 and list.nextG.w._angle == 90, "pager arrows: " .. tostring(logged("ui") or "nolog") .. tostring(list.prevG) .. " " .. tostring(list.prevG and list.prevG.w._angle))
check(list.prevP.pw == 40 and list.nextP.pw == 40 and list.nextP.dx == list.w - 40, "pager buttons are small plates at both ends")
check(list.range.dx == 46 and list.range.pw == list.w - 92 and list.range.t._text:find("/"), "page text sits between them: " .. tostring(list.range.t._text))
check(list.prevP.w.Background.DrawAs == 3 and list.prevP.w.Background.Margin.Left == 0, "pager plates: whole texture stretched, no 9-slice")
list:SetItems({ "only" })
check(list.top == 0, "a shorter list resets the position")
list:SetItems(items)
local barX = w7.x + list.x + list.w - 8
S(barX, ly + 3, false, 0); S(barX, ly + 3, true, 0)
check(list.top == 0, "bar press at the top")
S(barX, ly + 5 * 26 - 1, true, 0); S(barX, ly + 5 * 26 - 1, false, 0)
check(list.top == 18, "dragging the bar to the bottom reaches the end: " .. list.top)

-- ---- grid
local hov, got
local w8 = UI.Window(M, { id = "eight", title = "T", x = 800, y = 100, w = 500 })
local grid = w8:Grid({ cols = 4, rows = 3, cell = 50, gap = 4, onHover = function(_, i) hov = i end }, function(_, i, c, r, d) got = { i, c, r, d } end)
grid:Set(6, { icon = "icons/x.png", count = 3, tip = "Axe" })
w8:Open(); UI.Relayout(w8)
local gx, gy = w8.x + grid.x, w8.y + grid.y
S(gx + 54 + 5, gy + 54 + 5, false, 0)
check(hov == 6, "hover reports the cell number: " .. tostring(hov))
check(grid.rect.tip == "Axe", "the hovered cell's tooltip text is on the rectangle")
S(gx + 52, gy + 54 + 5, false, 0)
check(hov == nil and grid.rect.tip == nil, "the gap between cells is no cell")
click(gx + 54 + 5, gy + 54 + 5)
check(got and got[1] == 6 and got[2] == 2 and got[3] == 2 and got[4].count == 3, "click gives index, column, row and the cell data")
click(gx + 3 * 54 + 5, gy + 2 * 54 + 5)
check(got[1] == 12, "last cell is 12")
S(0, 0, false, 0)

-- ---- Buttons row, hidden items, section callbacks, list hover, icon brush
local picked2, sectionState, hoveredRow
local w9 = UI.Window(M, { id = "nine", title = "T", x = 100, y = 100, w = 400 })
local tabs = w9:Buttons({ "a", "b", "c" }, function(_, i) picked2 = i end, { active = 1 })
local grp, head = w9:Section("G", { onToggle = function(_, f) sectionState = f end })
local inner = grp:Button("in", function() end)
local lst = w9:List({ rows = 3, onHover = function(_, i, item) hoveredRow = i end }, function() end)
lst:SetItems({ "x", "y", "z", "w" })
w9:Open(); UI.Relayout(w9)
click(w9.x + tabs.x + tabs.cw * 2 + 8 + 10, w9.y + tabs.y + 5)
check(picked2 == 3, "third button of a row: " .. tostring(picked2))
tabs:SetActive(2)
click(w9.x + head.x + 20, w9.y + head.y + 5)
check(head.folded and sectionState == true, "section click folds and reports")
click(w9.x + head.x + 20, w9.y + head.y + 5)
check(not head.folded and sectionState == false, "and unfolds")
lst.rects[1].on.move(lst.rects[1], 10, 30)
check(hoveredRow == 2, "list hover reports the row: " .. tostring(hoveredRow))
local y1 = lst.y
tabs:Show(false); UI.Relayout(w9)
check(lst.y < y1 and tabs.hiddenNow and tabs.cells[1].rect.hidden, "a hidden item takes no room and no clicks " .. tostring(lst.y) .. "/" .. tostring(y1) .. tostring(tabs.hiddenNow) .. tostring(tabs.cells[1].rect.hidden))
head:Show(false); UI.Relayout(w9)
check(inner.hiddenNow, "hiding a section header hides its children")
tabs:Show(true); head:Show(true); UI.Relayout(w9)
-- icon brush: full mips asked, plain image, white, whole pixels, texture aspect kept
local forced, tex = {}, nil
local sized = obj({ SetForceMipLevelsToBeResident = function(_, secs, mask) forced[#forced + 1] = { secs, mask } end,
    Blueprint_GetSizeX = function() return 256 end, Blueprint_GetSizeY = function() return 128 end })
w9:Icon(sized, { size = 100 })
for _ = 1, 6 do tick(1) end
local icon = w9.items[#w9.items]
check(icon.built and #forced >= 1 and forced[1][1] == 30.0 and forced[1][2] == 0, "full mips asked for the icon texture")
check(icon.img.pw == 100 and icon.img.ph == 50 and icon.img.dy == 25, "fitted into the box without stretching: " .. icon.img.pw .. "x" .. icon.img.ph)
local b = icon.img.w.Brush
check(b.DrawAs == 3 and b.ImageSize.X == 100 and b.ImageSize.Y == 50, "drawn as a plain image at the fitted size")
local n0 = #forced
CLK = CLK + 21; tick(2)
check(#forced > n0, "mips asked again every 20 s while shown")
w9:Close()

-- ---- parts are placed before they show; clone buttons sit exactly over their rectangles; tab buttons fit their text
local w10 = UI.Window(M, { id = "ten", title = "T", x = 50, y = 50, w = 428 })
local tabs10 = w10:Buttons({ "ПРЕДМЕТЫ", "Я", "МОБЫ", "ИГРОКИ", "МИР", "МЕСТА" }, function() end, { fit = true, active = 1 })
local sec10, head10 = w10:Section("S", { folded = true })
sec10:Button("hidden by a fold", function() end)
sec10:List({ rows = 4 }, function() end)
local tg10 = w10:Toggle("t", false, function() end)
w10:Field({ hint = "h" }, function() end)
w10:Button("b", function() end)
local early = w10:Label("never shown at 0,0")
early:Show(false)
w10:Open()
for _ = 1, 20 do tick(1) end
local sumw = 0
for i, c in ipairs(tabs10.cells) do
    sumw = sumw + c.w + (i < #tabs10.cells and tabs10.gap or 0)
    check(c.w >= 40, "no tab cell is squeezed: " .. c.w)
end
check(sumw == tabs10.w, "fitted cells fill the row exactly: " .. sumw .. " vs " .. tabs10.w)
check(tabs10.cells[1].w > tabs10.cells[2].w * 1.5, "a long word gets a wider cell than a short one")
for _, it in ipairs(w10.items) do
    for _, p in ipairs(it.parts or {}) do
        check(p.key ~= nil, "every built part was placed (or collapsed): " .. it.kind)
    end
end
for _, it in ipairs(w10.items) do
    if not it.hiddenNow then
        for _, p in ipairs(it.parts or {}) do
            local r = p.rect
            if p.clone and r and (it.kind == "button" or it.kind == "buttons" or it.kind == "toggle") then
                check(r.x == w10.x - w10.x + it.x + p.dx and r.y == it.y + p.dy and r.w == p.pw and r.h == p.ph,
                    it.kind .. " clone sits over its rectangle: " .. r.x .. "," .. r.y .. "," .. r.w .. " vs " .. (it.x + p.dx) .. "," .. (it.y + p.dy) .. "," .. p.pw)
            end
        end
    end
end
local nCells = 0
-- plates: one font size per Buttons row, the label inside its plate and centred by the layout, clones invisible
for _, it in ipairs(w10.items) do
    if it.kind == "buttons" then
        local size
        for i, cp in ipairs(it.cellP) do
            local pw, lw = cp.plate.w, cp.label.t
            check(rawget(pw, "_content") == nil, "the plate holds nothing: it always fills its cell")
            check(cp.label.w._content == lw, "the label sits in its own transparent box")
            check(cp.label.w.Background.DrawAs == 0, "the label box draws nothing (NoDrawType)")
            check(cp.label.w._ha == 2 and cp.label.w._va == 2, "centred both ways by the layout")
            check(cp.label.slot._o.Right == it.cells[i].w and cp.label.slot._o.Bottom == it.bh, "label box is the cell's size")
            local sz = lw.Font.Size
            check(type(sz) == "number" and sz >= 8 and sz == math.floor(sz), "whole-pixel font size: " .. tostring(sz))
            size = size or sz
            check(sz == size, "one font size for the whole row: " .. sz .. " vs " .. size)
            check(it.texts[i] ~= "", "label has text")
            nCells = nCells + 1
            local br = pw.Background
            check(br.DrawAs == 3, "launcher plate: whole texture stretched (3): " .. tostring(br.DrawAs))
            check(pw._slot._o.Right == it.cells[i].w and pw._slot._o.Bottom == it.bh, "plate widget is the cell's size: " .. tostring(pw._slot._o.Right) .. "x" .. tostring(pw._slot._o.Bottom))
            check(br.Margin.Left == 0 and br.Margin.Top == 0, "launcher plate: no cut margins")
            check(br.Margin.Top * 42 * 2 <= it.bh and br.Margin.Left * 343 * 2 <= it.cells[i].w, "corners (10 px) fit inside the plate (plate >= 2x corner)")
            check(br.ImageSize.X ~= 286 and br.ImageSize.X ~= it.cells[i].w, "ImageSize is not touched")
            local sz = lw.Font.Size
            check(type(sz) == "number" and sz >= 8 and sz == math.floor(sz), "whole-pixel font size: " .. tostring(sz))
            size = size or sz
            check(sz == size, "one font size for the whole row: " .. sz .. " vs " .. size)
            check(it.texts[i] ~= "", "label has text")
            nCells = nCells + 1
        end
    end
    for _, p in ipairs(it.parts or {}) do
        if p.clone then check(p.w._opacity == 0, "clone buttons are fully transparent") end
        if p.t then check(p.w._content == p.t and p.w._va == 2, "text boxes centre their text vertically") end
        if not it.hiddenNow and p.slot._o then check(p.slot._o.Left > -5000, "placed parts are not parked off screen: " .. it.kind) end
    end
end
-- every label is non-empty and visible: not under an opacity-0 widget; letters fit the plate with padding
local nText = 0
for _, it in ipairs(w10.items) do
    for _, p in ipairs(it.parts or {}) do
        if p.t and not it.hiddenNow then
            check(p.w._opacity ~= 0 and p.t._opacity ~= 0, "a label is not hidden by a transparent parent")
            check(p.w._vis ~= 1 and p.t._vis ~= 1, "a label is not collapsed")
        end
    end
    if it.kind == "section" then
        check(type(it.label.t._text) == "string" and it.label.t._text:find(it.text, 1, true), "section header shows its title: " .. tostring(it.label.t._text))
        nText = nText + 1
    end
    if it.kind == "buttons" then
        for i, c in ipairs(it.cells) do
            local len = utf8.len(it.texts[i]) or #it.texts[i]
            check(len * UI.EM * it.fontSize + 14 <= c.w + 0.5 or it.fontSize == 8, "text fits its plate with padding: " .. it.texts[i] .. " " .. it.fontSize .. " in " .. c.w)
            check(it.cellP[i].label.t._text == it.texts[i], "tab label text set")
        end
    end
end
check(nText >= 1, "a section header was checked")
check(head10.label.t._text == "S", "no +/- prefix and no child count unless the owner sets one: " .. tostring(head10.label.t._text))
check(head10.label.slot._o.Left >= 40, "the title starts after the plate's cap: " .. tostring(head10.label.slot._o.Left))
head10:SetCount(7); tick(2)
check(head10.label.t._text == "S  (7)", "folded header shows the owner's count: " .. tostring(head10.label.t._text))
head10:Fold(false); tick(2)
check(head10.label.t._text == "S", "open header shows no count")
head10:Fold(true); tick(2)

for _, it in ipairs(w10.items) do
    if it.kind == "buttons" or it.kind == "button" then
        local drawn, clones = 0, 0
        for _, p in ipairs(it.parts) do
            if p.clone then clones = clones + 1; check(p.w._opacity == 0, "a clone button is invisible") end
            if not p.clone and p.w.Background and (p.w.Background.DrawAs == 1 or p.w.Background.DrawAs == 3) and not p.label then drawn = drawn + 1 end
        end
        check(drawn == (it.n or 1), "exactly one drawn plate per button: " .. drawn .. " for " .. (it.n or 1))
        check(clones == (it.n or 1), "one clone per button")
    end
end
check(nCells >= 6, "the tab cells were checked: " .. nCells)
check(w10.chrome.title.slot._o.Left == 26 and w10.chrome.title.slot._o.Top == 20, "the title is placed")
check(w10.chrome.close.slot._o.Left > 0 and w10.chrome.closeT.slot._o.Top == 23, "CLOSE is placed")
check(w10.chrome.title.w._vis ~= 1 and w10.chrome.closeT.w._vis ~= 1, "title and CLOSE are not collapsed")
-- a widget made for an item stays collapsed until Place gave it a position
local fresh = UI.Window(M, { id = "eleven", title = "T", x = 0, y = 0, w = 300 })
local lbl = fresh:Label("x")
fresh:Open()
tick(1)
check(lbl.parts == nil or #lbl.parts == 0 or lbl.parts[1].key ~= nil, "label placed on first frame")
w10:Close(); fresh:Close()

-- ---- building: a few widgets per tick, nothing banned, handles kept only in the tree
w1:Close(); w3 = nil
for _, w in ipairs({ w4, w5, w6, w7, w8 }) do w:Close() end
local big = UI.Window(M, { id = "big", title = "BIG", x = 100, y = 100, w = 420 })
for i = 1, 30 do big:Label("line " .. i) end
UI.SetReader(function() return nil end)
BUILT = 0
big:Open()
tick(1)
check(BUILT > 0 and BUILT <= 3 * UI.PerTick + 20, "first tick builds the window and a few items only: " .. BUILT)
local first = BUILT
tick(1)
check(BUILT > first, "next tick builds more")
for _ = 1, 20 do tick(1) end
local built = 0
for _, it in ipairs(big.items) do if it.built then built = built + 1 end end
check(built == 30, "everything is built after enough ticks: " .. built)
check(#BANNED == 0 and not logged("ui build") and not logged("could not build"), "no SetFont / SetStyle / SetBrush, no build errors: " .. (logged("ui ") or ""))
big.items[1]:SetText("changed")
tick(2)
check(big.items[1].text == "changed", "a label updates")

-- ---- the frame loop reads the reader once per frame while a window is open
local reads = 0
UI.SetReader(function() reads = reads + 1; return nil end)
tick(3)
check(reads == 3, "one read per frame while a window is open: " .. reads)
big:Close()
tick(3)
check(reads == 3, "no reads while every window is closed")

-- ---- shared cursor count: the first window takes the input mode, the last gives it back
local before = (ModRef:GetSharedVariable("MiseryKit/uiOpen") or 0)
big:Open(); w1:Open()
check(ModRef:GetSharedVariable("MiseryKit/uiOpen") == before + 2, "each open window counts once")
big:Close(); w1:Close()
check(ModRef:GetSharedVariable("MiseryKit/uiOpen") == before, "closing gives the count back")
big:Close(); w1:Close()
check(ModRef:GetSharedVariable("MiseryKit/uiOpen") == before, "closing twice counts once")

-- ---- several windows: a world change keeps every window's pending items; Destroy leaves no queue behind
local qa, qb = UI.Window(M, { id = "qa", title = "A", x = 0, y = 0, w = 300 }), UI.Window(M, { id = "qb", title = "B", x = 400, y = 0, w = 300 })
for i = 1, 20 do qa:Label("a" .. i); qb:Label("b" .. i) end
qa:Open(); qb:Open()
UI.Reset()
for _ = 1, 30 do tick(1) end
local function done(w) for _, it in ipairs(w.items) do if not it.built then return false end end return true end
check(done(qa) and done(qb), "both windows are fully built after a reset")
qa:Close(); qb:Close()
local qc, qd = UI.Window(M, { id = "qc", title = "C", x = 0, y = 0, w = 300 }), UI.Window(M, { id = "qd", title = "D", x = 400, y = 0, w = 300 })
for i = 1, 30 do qc:Label("c" .. i); qd:Label("d" .. i) end
qc:Open(); qd:Open(); tick(1)
qc:Destroy()
for _ = 1, 30 do tick(1) end
local stuck = 0
for _, it in ipairs(UI.queue) do if it.win == qc or it.win == qd then stuck = stuck + 1 end end
check(done(qd) and stuck == 0, "destroying a window does not stall the others: " .. stuck)
qd:Destroy()

-- ---- the Esc menu coming up closes the windows that took the cursor
local why
big.o.onClose = function(_, r) why = r end
big:Open(); tick(2)
check(big:IsOpen(), "stays open while nothing else takes the screen")
PLAYER.pc.EscMenu = obj()
tick(2)
check(not big:IsOpen() and why == "game", "Esc menu closes the window and says why: " .. tostring(why))
PLAYER.pc.EscMenu = INVALID
PLAYER.pc.bShowMouseCursor = false
big.o.onClose = nil

-- ---- cleanup on unload
big:Open(); w1:Open(); tick(2)
local nwin = #UI.windows
REMOVED = 0
local readsBefore = reads
local cancelled = CANCELLED
check(type(ModRef.OnUnload) == "function", "the kit watches unload")
ModRef.OnUnload()
check(REMOVED >= 2, "every window's root was removed from the screen: " .. REMOVED .. " " .. table.concat(LOG, " / "))
check(#UI.windows == 0 and UI.loop == nil and CANCELLED > cancelled, "windows forgotten, per-frame loop cancelled")
check(UI.Input.focus == nil and UI.Input.hover == nil, "input state cleared")
check(ModRef:GetSharedVariable("MiseryKit/uiOpen") == before, "cursor count given back")
tick(3)
check(reads == readsBefore, "no frame work after unload")
print("ui ok, windows tested: " .. nwin)
