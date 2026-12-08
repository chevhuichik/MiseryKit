-- the template and the examples load and do their job against the fake game
local function runmod(path)
    local f = assert(io.open(KIT_ROOT .. "/" .. path, "r")); local src = f:read("a"); f:close()
    assert(load(src, "@" .. path))()
end
local pawn = obj({
    K2_GetActorLocation = function() return { X = 100, Y = 200, Z = 30 } end,
    K2_GetActorRotation = function() return { Yaw = -90 } end,
})
PLAYER.pc = obj({ Pawn = pawn })
OBJECTS.world = obj()

runmod("template/Mods/MyMod/Scripts/main.lua")
tick(60)
check(logged("%[MyMod%] player at 100 200 30"), "template logs the position")
check(readfile("ue4ss/Mods/MyMod/config.ini"):find("; @number 1 10 1 Log every (s)", 1, true), "template config")

runmod("examples/VisitCounter/Scripts/main.lua")
tick(2)
check(logged("world loaded, 1 times so far"), "visit counted")
check(readfile("ue4ss/Mods/VisitCounter/data_visits.txt"):find("loads=n:1", 1, true), "visit saved")

runmod("examples/HeadingKey/Scripts/main.lua")
press("F6"); tick(1)
check(logged("%[HeadingKey%] W$"), "heading: " .. tostring(LOG[#LOG]))
package.loaded["MiseryKit"].Config.WriteValue("ue4ss/Mods/MyMod/config.ini", "Interval", 5)
local n0 = #LOG
tick(1)
tick(100)                                        -- 5 s
local n = 0
for i = n0 + 1, #LOG do if LOG[i]:find("player at") then n = n + 1 end end
check(n == 1, "interval follows the setting: " .. n)
