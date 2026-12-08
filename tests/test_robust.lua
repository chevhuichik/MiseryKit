-- mistakes and accidents that must not take a mod down
local Kit = require("MiseryKit")
local D = "ue4ss/Mods/TestMod"

-- arguments swapped or name left out: an error at the call, or a default name; never an error inside the tick
local M = Kit.Mod("TestMod", { config = { Depth = 40, On = true }, settings = {
    { key = "Depth", type = "number", min = 0, max = 100, step = 5, label = "Depth" },
    { key = "On", type = "bool", label = "On" } } })
local runs = 0
M:Every(0, function() runs = runs + 1 end)
check(not pcall(function() M:Every("name", function() end) end), "swapped arguments raise at the call")
tick(3)
check(runs > 0, "unnamed step runs")

-- a tick that breaks is caught and logged, and the next tick still runs
local good = 0
M:Every(0, "good", function() good = good + 1 end)
local real = M.Tick
local broke = false
M.Tick = function(self) if not broke then broke = true; error("tick broke") end return real(self) end
tick(3)
check(logged("tick error"), "tick error logged")
check(good > 0, "steps run after a broken tick")
M.Tick = real

-- a half-written config.ini keeps the keys it lacks
local C = M.Settings.config
M.Settings:Set("Depth", 70); tick(50)
check(C.Depth == 70, "set to 70: " .. tostring(C.Depth))
local changed = 0
M:OnSettings(function() changed = changed + 1 end)
writefile(D .. "/config.ini", "; @title T\nOn=tr")
M.Settings.nextRead = 0; tick(2)
check(C.Depth == 70, "missing key kept: " .. tostring(C.Depth))

-- a crash between the two renames leaves only config.ini.bak: it is read
writefile(D .. "/config.ini.bak", "Depth=35\nOn=true\n")
os.remove(D .. "/config.ini")
check(Kit.Config.ReadText(D .. "/config.ini"):find("Depth=35"), "bak read when the file is gone")
check(Kit.Config.WriteText(D .. "/config.ini", "Depth=30\n"), "write after a lost file")
check(readfile(D .. "/config.ini") == "Depth=30\n" and not readfile(D .. "/config.ini.bak"), "stale bak removed")
