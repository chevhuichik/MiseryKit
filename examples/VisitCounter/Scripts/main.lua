-- VisitCounter: counts how many times a world was loaded and keeps the count between game sessions.
-- Shows M:Data (a small file in the mod folder) and M:OnWorld.
local Kit = require("MiseryKit")
local M = Kit.Mod("VisitCounter", {
    title = "Visit counter", description = "Logs how many times you have loaded a world.", version = "1.0", needs = 200,
})

local store = M:Data("visits")                   -- Mods/VisitCounter/data_visits.txt

M:OnWorld(function()
    local n = store:Get("loads", 0) + 1
    store:Set("loads", n)
    store:Save()
    M.Log("world loaded, " .. n .. " times so far")
end)
