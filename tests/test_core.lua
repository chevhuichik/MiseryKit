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
tick(1, 0.05)
loaded("/Game/X.X_C")                                        -- the Blueprint loads: its hooks go on at the next tick
tick(1, 0.05)
fire(P, 21)
check(later == nil, "handler must not run inside the hook")
tick(1, 0.05)
check(later == 42, "handler got captured value: " .. tostring(later))

-- capture returning nil drops the call
local n = 0
M:OnHook("/Game/X.X_C:Other", function() return nil end, function() n = n + 1 end)
tick(1, 0.05)
fire("/Game/X.X_C:Other")
tick(2, 0.05)
check(n == 0, "nil capture is dropped")

-- a hook on a class that is not loaded yet waits without asking: RegisterHook on a missing function and a path
-- lookup that misses are the unsafe object walk. The hook goes on the moment the class's first object appears.
local late = 0
local misses, finds = HOOK_MISSES, FIND_CALLS
M:Hook("/Game/Late.Late_C:Go", function() late = late + 1 end)
tick(200, 0.05)                                              -- 10 s in the menu
check(HOOK_MISSES == misses, "RegisterHook tried on an unloaded class " .. (HOOK_MISSES - misses) .. " times")
check(FIND_CALLS == finds, "class looked up while waiting")
loaded("/Game/Late.Late_C")
tick(1, 0.05)
fire("/Game/Late.Late_C:Go")
check(late == 1, "late hook bound when the class appeared")
check(#NOTIFY == 0, "the notifier is removed once it fired")

-- a class that was loaded before the mod asked never announces itself: a slow lookup finds it
loaded("/Game/Early.Early_C", true)
local early = 0
M:Hook("/Game/Early.Early_C:Go", function() early = early + 1 end)
tick(20, 0.05)
fire("/Game/Early.Early_C:Go")
check(early == 0, "not looked up in the first second")
tick(320, 0.05)
fire("/Game/Early.Early_C:Go")
check(early == 1, "found by the lookup after LIMITS.hookProbe seconds")
-- ... and at once when the player is already in a world (a hook added late, a mod restarted in game)
loaded("/Game/InWorld.InWorld_C", true)
PLAYER.pc = obj({ Pawn = obj() })
local inWorld = 0
M:Hook("/Game/InWorld.InWorld_C:Go", function() inWorld = inWorld + 1 end)
tick(1, 0.05)
fire("/Game/InWorld.InWorld_C:Go")
check(inWorld == 1, "in a world the loaded class is found on the next tick")
PLAYER.pc = nil
CLK = CLK + 2

-- a wrong function name on a loaded class is given up after LIMITS.hookTries, with one log line
OBJECTS["nohook:/Game/X.X_C:Typo"] = true
M:Hook("/Game/X.X_C:Typo", function() end)
misses = HOOK_MISSES
tick(400, 0.05)
check(HOOK_MISSES - misses == Kit.LIMITS.hookTries, "typo tried " .. (HOOK_MISSES - misses) .. " times")
check(logged("hook not set: /Game/X.X_C:Typo"), "typo logged")

-- when a hook runs: a Blueprint function always after (post or not), a native one before, or after with post
local seen = {}
M:Hook("/Game/X.X_C:When", function() seen.bp = ORDER end)
M:Hook("/Game/X.X_C:When", function() seen.bpPost = ORDER end, { post = true })
M:Hook("/Script/Engine.Actor:When", function() seen.pre = ORDER end)
M:Hook("/Script/Engine.Actor:When", function() seen.post = ORDER end, { post = true })
tick(1, 0.05)
ORDER = 0
fire("/Game/X.X_C:When")
check(seen.bp and seen.bp >= 1, "Blueprint hook runs after the function")
check(seen.bpPost and seen.bpPost >= 1, "post = true on a Blueprint function still runs (after)")
ORDER = 0
fire("/Script/Engine.Actor:When")
check(seen.pre == 0, "native hook runs before")
check(seen.post and seen.post > seen.pre, "native post hook runs after")

-- Kit.V never raises: a hook parameter that was not unwrapped is just "not an object"
check(Kit.V(param(obj())) == false and Kit.V(nil) == false and Kit.V("x") == false and Kit.V(7) == false, "V on non-objects")
check(Kit.V(obj()) == true and Kit.V(INVALID) == false and Kit.V(param(obj()):get()) == true, "V on objects")

-- more deferred hook calls than the queue holds: the oldest go, and the log says so once
local QP = "/Game/X.X_C:Flood"
M:OnHook(QP, function(_, i) return i end, function() end)
tick(1, 0.05)
for i = 1, Kit.LIMITS.queue + 5 do fire(QP, i) end
check(#M.queue == Kit.LIMITS.queue and logged("hook Flood: more than"), "queue bounded and reported")
tick(60, 0.05)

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
local searches = SEARCHES
tick(3)
check(worlds == 1 and #players == 1, "no repeat while nothing changes")
check(SEARCHES == searches, "watching the world and the player searched objects " .. (SEARCHES - searches) .. " times")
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
D2:OnUnload(function() end)
D2:Stop()
check(D2:Data("s"):Get("k", 5) == 5 and D2.Dir == "ue4ss/Mods/TestMod" and D2.Settings:Get("A", 1) == 1, "stand-in")

-- the Mods folder: the usual relative one when it is there, else the folder the kit itself was loaded from
check(Kit.ModsDir == "ue4ss/Mods" and Kit.ModsDirFound == true, "mods folder " .. tostring(Kit.ModsDir))
local SRC = "@D:\\Games\\X\\ue4ss\\Mods\\shared\\MiseryKit\\core.lua"
local function only(t) return function(p) return t[p] == true end end
local dir, found = Kit.ResolveMods(SRC, only({ ["D:/Games/X/ue4ss/Mods/shared/MiseryKit/core.lua"] = true }))
check(dir == "D:/Games/X/ue4ss/Mods" and found == true, "started elsewhere: " .. tostring(dir))
dir, found = Kit.ResolveMods(SRC, only({}))
check(dir == "ue4ss/Mods" and found == false, "nothing readable is reported")
dir = Kit.ResolveMods(SRC, function() return true end)
check(dir == "ue4ss/Mods", "the relative folder wins when it works")
Kit.Mod("NoSuchFolder", {})
check(logged("%[NoSuchFolder%] cannot write into ue4ss/Mods/NoSuchFolder"), "a missing mod folder is said out loud")
