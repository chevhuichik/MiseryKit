-- the frame budget shared by all kit mods, the freeze marker, stopping and unloading
local Kit = require("MiseryKit")

-- two mods in one frame share one budget: the first uses it up, the second still gets one step, nothing is lost
local A, B = Kit.Mod("TestMod", {}), Kit.Mod("MyMod", {})
local a, b = 0, {}
for i = 1, 3 do A:Every(0, "a" .. i, function() a = a + 1; CLK = CLK + 0.002 end) end
for i = 1, 3 do B:Every(0, "b" .. i, function() b[i] = (b[i] or 0) + 1; CLK = CLK + 0.002 end) end
tick(1)
local ran = (b[1] or 0) + (b[2] or 0) + (b[3] or 0)
check(a == 3, "first mod ran its steps: " .. a)
check(ran == 1, "second mod got one step from the spent frame, not " .. ran)
A.steps[1]:Off(); A.steps[2]:Off(); A.steps[3]:Off()
tick(2)
check(b[1] and b[2] and b[3], "the steps that waited ran in the next frames")

-- the same through the two shared numbers, as if a mod in another Lua state had spent this frame
B.steps[1]:Off(); B.steps[2]:Off(); B.steps[3]:Off()
local C = Kit.Mod("VisitCounter", {})
local c = 0
for i = 1, 3 do C:Every(0, "c" .. i, function() c = c + 1 end) end
tick(1)
check(c == 3, "a free frame runs every due step")
CLK, FRAME = CLK + 0.05, FRAME + 1
SHARED["MiseryKit/frame"], SHARED["MiseryKit/frameMs"] = FRAME, Kit.LIMITS.budgetMs
for _, l in ipairs(LOOPS) do l.fn() end
check(c == 4, "a spent frame runs one: " .. (c - 3))
check(SHARED["MiseryKit/frameMs"] >= Kit.LIMITS.budgetMs, "the ledger is carried on")
tick(1)
check(c == 7, "next frame is free again")

-- step.txt: the name is on disk while the step runs, "idle" after; in a tick one mark per step and one at the end
local inside
C:Every(0, "look", function() inside = readfile("ue4ss/Mods/VisitCounter/step.txt") end)
tick(1)
check(inside:match("^look "), "step name on disk while it runs: " .. inside)
check(readfile("ue4ss/Mods/VisitCounter/step.txt"):match("^idle "), "idle after the tick")
local writes = 0
C.stepFile = { seek = function() end, write = function() writes = writes + 1 end, close = function() end }
tick(1)
check(writes == 5, "four steps = four names and one idle, got " .. writes)
writes = 0
C:Run("frame", function() end)                               -- a hook or a mod's own loop, outside the tick
check(writes == 2, "outside a tick: name before, idle after, got " .. writes)
for _, s in ipairs(C.steps) do s:Off() end
writes = 0
tick(3)
check(writes == 0, "nothing to run, nothing written")

-- a step that is slow once is named in the log the first time
local S = Kit.Mod("HeadingKey", {})
S:Every(0, "hitch", function() CLK = CLK + 0.06 end)
tick(1)
check(logged("%[HeadingKey%] hitch took 60 ms"), "first slow run logged")

-- M:Stop: the loop is cancelled by its handle (what the callback returns never stopped a loop), hooks come off,
-- unload handlers run once, data is saved
local T = Kit.Mod("TestMod", {})
local truns, unloads, hits = 0, 0, 0
T:Every(0, "t", function() truns = truns + 1 end)
T:OnUnload(function() unloads = unloads + 1 end)
T:Hook("/Game/X.X_C:Hit", function() hits = hits + 1 end)
T:Data("kept"):Set("k", 1)
tick(1)
loaded("/Game/X.X_C")
tick(1)
fire("/Game/X.X_C:Hit")
check(hits == 1 and truns == 2, "running before the stop")
local cancelled = CANCELLED
T:Stop(); T:Stop()
check(CANCELLED == cancelled + 1, "loop cancelled once, by handle")
tick(3)
fire("/Game/X.X_C:Hit")
check(truns == 2 and hits == 1 and unloads == 1, "stopped: no steps, no hooks, one unload call")
check(readfile("ue4ss/Mods/TestMod/data_kept.txt"):find("k=n:1", 1, true), "data saved on stop")

-- a step that stops its own mod is the last thing that mod runs
local U = Kit.Mod("MyMod", {})
local after = 0
U:Every(0, "quit", function() U:Stop() end)
U:Every(0, "later", function() after = after + 1 end)
tick(2)
check(after == 0, "steps ran after M:Stop: " .. after)

-- UE4SS calls ModRef.OnUnload before a restart: every mod of this Lua state stops
check(type(ModRef.OnUnload) == "function", "unload handler installed")
ModRef.OnUnload()
check(#LOOPS == 0, "all loops cancelled on unload: " .. #LOOPS .. " left")
