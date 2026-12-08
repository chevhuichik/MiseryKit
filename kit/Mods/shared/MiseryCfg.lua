-- Kept for mods written for MiseryKit 1: require("MiseryCfg")(mod, title, config, settings, info) -> settings object.
-- New mods pass config and settings to Kit.Mod instead.
local Kit = require("MiseryKit")
return function(mod, title, config, settings, info)
    info = type(info) == "table" and info or {}
    local ok, s = pcall(Kit.Config.New, {
        dir = "ue4ss/Mods/" .. mod, title = title or mod, config = config, settings = settings or {},
        description = info.description, version = info.version,
    })
    if ok and type(s) == "table" then return s end
    print("[" .. mod .. "] settings off (" .. tostring(s) .. "), defaults used\n")
    return { Poll = function() end }
end
