-- MyMod: rename the folder, then replace "MyMod" below with the folder's name.
local Kit = require("MiseryKit")

-- Defaults. The kit writes them to config.ini, and the live values land back in this table.
local C = {
    Enabled = true,
    Interval = 2,
}

local M = Kit.Mod("MyMod", {
    title = "My mod",
    description = "One line about what the mod does. Shown in the МОДЫ menu and in the launcher.",
    version = "1.0",
    author = "you",
    needs = 200,                                  -- MiseryKit 2.0 or newer
    config = C,
    settings = {
        { key = "Enabled", type = "bool", label = "Enabled" },
        { key = "Interval", type = "number", min = 1, max = 10, step = 1, label = "Log every (s)",
          help = "How often the mod writes the player's position to the UE4SS log." },
    },
})

local report = M:Every(C.Interval, "report", function()
    if not C.Enabled then return end
    local pawn = Kit.Pawn()
    if not pawn then return end                   -- main menu, loading screen, or dead
    local p = pawn:K2_GetActorLocation()
    M.Log(string.format("player at %.0f %.0f %.0f", p.X, p.Y, p.Z))
end)

-- a changed setting arrives here at once (from the menu, the launcher or a hand edit of config.ini)
M:OnSettings(function(key, value)
    if key == "Interval" then report.every = value end
end)
