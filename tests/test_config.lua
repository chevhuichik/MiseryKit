-- settings: file written from the declaration, values read back live, reset, the menu's view of the file
local Kit = require("MiseryKit")
local D = "ue4ss/Mods/TestMod"
local C = { Enabled = true, Depth = 40, Mode = "soft", Hidden = 3 }
local changes = {}
local M = Kit.Mod("TestMod", {
    title = "Снег", description = "Deep snow\nwith prints", version = "1.2", author = "chev",
    config = C,
    settings = {
        { key = "Enabled", type = "bool", label = "On", help = "Switches the mod" },
        { category = "Look",
          { key = "Depth", type = "number", min = 0, max = 100, step = 5, label = "Depth (cm)" } },
        { key = "Mode", label = "Mode" },
    },
})
M:OnSettings(function(k, new, old) changes[#changes + 1] = k .. "=" .. tostring(new) end)
local text = readfile(D .. "/config.ini")
check(text:find("; @title Снег\n", 1, true), "title")
check(text:find("; @desc Deep snow with prints\n", 1, true), "desc on one line")
check(text:find("; @version 1.2\n", 1, true), "version")
check(text:find("; @help Enabled Switches the mod\n", 1, true), "help")
check(text:find("; @bool On\nEnabled=true\n", 1, true), "bool")
check(text:find("; @category 1 Look\n; @number 0 100 5 Depth (cm)\nDepth=40\n", 1, true), "category + number")
check(text:find("Hidden=3", 1, true), "undeclared plain key kept")
check(readfile(D .. "/config.default.ini"):find("Depth=40", 1, true), "defaults file")

-- the menu's view
local d = Kit.Config.Describe(D .. "/config.ini")
check(d.title == "Снег" and d.desc == "Deep snow with prints" and d.version == "1.2", "describe header")
check(#d.settings == 2, "describe: two annotated settings, got " .. #d.settings)
check(d.settings[1].help == "Switches the mod", "describe help")
check(d.settings[2].category == "Look" and d.settings[2].min == 0 and d.settings[2].value == 40, "describe number")
local g = Kit.Config.Groups(d.settings)
check(#g == 2 and g[1].category == nil and g[2].category == "Look", "groups")

-- a value written by the menu (another Lua state) reaches the mod at once through the shared counter
check(Kit.Config.WriteValue(D .. "/config.ini", "Depth", 75), "write")
tick(1)
check(C.Depth == 75, "live value " .. tostring(C.Depth))
check(changes[1] == "Depth=75", "OnSettings called: " .. tostring(changes[1]))

-- out of range and broken values: clamped, or the default
Kit.Config.WriteValue(D .. "/config.ini", "Depth", 500)
tick(1)
check(C.Depth == 100, "clamped to max")
Kit.Config.WriteValue(D .. "/config.ini", "Enabled", "maybe")
tick(1)
check(C.Enabled == true, "broken bool falls back to default")

-- a hand edit is seen within POLL_SECONDS without the counter
local t = readfile(D .. "/config.ini"):gsub("Mode=soft", "Mode=hard")
writefile(D .. "/config.ini", t)
tick(Kit.Config.POLL_SECONDS / 0.05 + 2)
check(C.Mode == "hard", "hand edit picked up")

-- reset puts the defaults back; one key or all
check(Kit.Config.Reset(D, "Depth") == 1, "reset one")
tick(1)
check(C.Depth == 40, "depth reset")
check(M.Settings:Reset() >= 1, "reset all")
tick(1)
check(C.Mode == "soft", "mode reset")

-- a second load keeps the player's values and rewrites labels from the new declaration
Kit.Config.WriteValue(D .. "/config.ini", "Depth", 15)
local C2 = { Enabled = true, Depth = 40, Mode = "soft", Hidden = 3 }
Kit.Mod("TestMod", { title = "Снег", config = C2, settings = {
    { key = "Enabled", type = "bool", label = "On" },
    { key = "Depth", type = "number", min = 0, max = 200, step = 10, label = "Snow depth" } } })
check(C2.Depth == 15, "value kept across versions")
check(readfile(D .. "/config.ini"):find("; @number 0 200 10 Snow depth\nDepth=15", 1, true), "label updated")

-- a file written by ModdingFramework's ModConfigLib (old header, our values) is read the same way
writefile("ue4ss/Mods/TestMod/old.ini", "; @title Old\n; Settings for Old. Also changeable in game: Esc > MOD CONFIG.\n; @bool Thing\nThing=false ; note\n; @icon T_X Pic\nPic=true\n")
local od = Kit.Config.Describe("ue4ss/Mods/TestMod/old.ini")
check(od.title == "Old" and od.settings[1].value == false and od.settings[2].icon == "T_X", "old file format")
check(Kit.Config.WriteValue("ue4ss/Mods/TestMod/old.ini", "Thing", true), "write old file")
check(readfile("ue4ss/Mods/TestMod/old.ini"):find("Thing=true ; note", 1, true), "inline comment kept")

-- Cyrillic survives a rewrite in any locale: "Р" is D0 A0 in UTF-8, and A0 is a space in some C locales
local CR = { On = true }
Kit.Mod("TestMod", { title = "Р Р", description = "Размер  Р", config = CR,
    settings = { { key = "On", type = "bool", label = "Рост Р", help = "Режим Р" } } })
local t = readfile(D .. "/config.ini")
check(t:find("; @bool Рост Р\n", 1, true) and t:find("; @help On Режим Р\n", 1, true) and t:find("; @desc Размер Р\n", 1, true), "cyrillic kept: " .. t)
check(not t:find("\r", 1, true), "LF line ends")
local dd = Kit.Config.Describe(D .. "/config.ini")
check(dd.settings[1].label == "Рост Р", "label read back")
