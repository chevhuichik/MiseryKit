-- HeadingKey: press a key to log which way the player faces.
-- Shows M:OnKey with the key taken from a setting, and a "string" value kept in config.ini.
local Kit = require("MiseryKit")
local C = { Key = "F6", Precise = false }
local M = Kit.Mod("HeadingKey", {
    title = "Heading key", description = "Press the key to write your compass heading to the log.", version = "1.0", needs = 200,
    config = C,
    settings = {
        { key = "Precise", type = "bool", label = "Show degrees" },
        -- Key is a string: it is saved in config.ini (edit it there or in the launcher), the menu does not show it
    },
})

local NAMES = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }

M:OnKey({ setting = "Key", default = "F6" }, function()
    local pawn = Kit.Pawn()
    if not pawn then return end
    local yaw = Kit.Wrap(pawn:K2_GetActorRotation().Yaw) % 360
    local name = NAMES[math.floor((yaw + 22.5) / 45) % 8 + 1]
    M.Log(C.Precise and string.format("%s (%.0f°)", name, yaw) or name)
end)
