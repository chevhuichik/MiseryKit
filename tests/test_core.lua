-- the scheduler, the step guard and deferred hooks
local Kit = require("MiseryKit")
check(Kit.VERSION >= 200, "version")

local M = Kit.Mod("TestMod", { title = "Test" })
local runs = 0
M:Every(0.1, "count", function() runs = runs + 1 end)
tick(10, 0.05)
check(runs >= 4 and runs <= 5, "every 0.1 s over 0.5 s ran " .. runs)

-- step.txt names the running step, "idle" between ticks
check(readfile("ue4ss/Mods/TestMod/step.txt"):match("^idle"), "step.txt idle")

-- an erroring step is switched off after LIMITS.errors, the others keep running
local bad = 0
M:Every(0, "bad", function() bad = bad + 1; error("boom") end)
tick(20, 0.05)
check(bad == Kit.LIMITS.errors, "bad step ran " .. bad)
check(logged("bad switched off"), "switch-off logged")
local before = runs
tick(4, 0.05)
check(runs > before, "other steps keep running")

-- an endless loop is cut and the step switched off, even when the loop swallows errors with pcall
local spins = 0
M:Every(0, "spin", function() while true do pcall(function() spins = spins + 1 end) end end)
tick(1, 0.05)
check(logged("spin switched off: endless loop"), "runaway detected")

-- slow runs: 8 in a row over 40 ms switch the step off
local slow = M:Every(0, "slow", function() CLK = CLK + 0.05 end)
tick(12, 0.05)
check(slow.off, "slow step off")

-- After runs once
local once = 0
M:After(0.2, "once", function() once = once + 1 end)
tick(10, 0.05)
check(once == 1, "after ran " .. once)

-- OnHook: capture runs inside the hook, the handler on the next tick
local P = "/Game/X.X_C:Hit"
local inside, later = nil, nil
M:OnHook(P, function(ctx, dmg) inside = Kit.KitLabelForTest; return dmg * 2 end, function(v) later = v end)
tick(1, 0.05)                                                -- binds hooks
fire(P, 21)
check(later == nil, "handler must not run inside the hook")
tick(1, 0.05)
check(later == 42, "handler got captured value: " .. tostring(later))

-- capture returning nil drops the call
local n = 0
M:OnHook("/Game/X.X_C:Other", function() return nil end, function() n = n + 1 end)
tick(41, 0.05)                                               -- hooks are re-bound every 2 s
fire("/Game/X.X_C:Other")
tick(2, 0.05)
check(n == 0, "nil capture is dropped")

-- a hook path that does not exist yet is retried
OBJECTS["nohook:/Game/Late.Late_C:Go"] = true
local late = 0
M:Hook("/Game/Late.Late_C:Go", function() late = late + 1 end)
tick(1, 0.05)
OBJECTS["nohook:/Game/Late.Late_C:Go"] = nil
tick(50, 0.05)
fire("/Game/Late.Late_C:Go")
check(late == 1, "late hook bound")

-- the per-tick budget: steps over budget move to the next tick, none is lost
local M2 = Kit.Mod("TestMod", {})
local done = {}
for i = 1, 6 do
    M2:Every(1, "heavy" .. i, function() done[i] = (done[i] or 0) + 1; CLK = CLK + 0.004 end)
end
tick(1, 0.01)
local first = 0
for i = 1, 6 do if done[i] then first = first + 1 end end
check(first < 6, "budget stops the tick early (ran " .. first .. ")")
tick(5, 0.01)
for i = 1, 6 do check(done[i] == 1, "step " .. i .. " ran once: " .. tostring(done[i])) end

-- world and player changes
local worlds, players = 0, {}
local M3 = Kit.Mod("TestMod", {})
M3:OnWorld(function() worlds = worlds + 1 end)
M3:OnPlayer(function(p) players[#players + 1] = p end)
OBJECTS.world = obj()
local pawn = obj()
PLAYER.pc = obj({ Pawn = pawn })
tick(1)
check(worlds == 1 and #players == 1 and players[1] == pawn, "first world and player")
tick(3)
check(worlds == 1 and #players == 1, "no repeat while nothing changes")
PLAYER.pc.Pawn = obj()
tick(1)
check(#players == 2, "respawn seen")
OBJECTS.world = obj()
tick(1)
check(worlds == 2 and #players == 3, "level change seen")

-- a mod that needs a newer kit stays off quietly
local Old = Kit.Mod("TestMod", { needs = 999 })
Old:Every(0.1, "x", function() error("must not run") end)
tick(3)
check(logged("needs MiseryKit"), "needs message")

-- keys run on the next tick, guarded
local pressed = 0
M:OnKey("F7", function() pressed = pressed + 1 end)
check(not M:OnKey("NotAKey", function() end), "unknown key refused")
press("F7"); press("F7")
check(pressed == 0, "key runs later")
tick(1)
check(pressed == 1, "one run per tick, presses merged: " .. pressed)

-- finished After steps are dropped, so a mod that calls After on every hit does not slow down over time
local M4 = Kit.Mod("TestMod", {})
for i = 1, 40 do M4:After(0, "a" .. i, function() end) end
tick(3)
check(#M4.steps < 10, "finished After steps pruned: " .. #M4.steps)

-- the stand-in for a mod that needs a newer kit survives the usual calls in main.lua
local D2 = Kit.Mod("TestMod", { needs = 999 })
D2:Every(1, "x", function() end):Off()
check(D2:Data("s"):Get("k", 5) == 5 and D2.Dir == "ue4ss/Mods/TestMod" and D2.Settings:Get("A", 1) == 1, "stand-in")
