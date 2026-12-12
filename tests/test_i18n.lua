-- texts in several languages: config.ini keeps the Russian plain line, other languages go to "; @tr" lines
local Kit = require("MiseryKit")
local D = "ue4ss/Mods/TestMod"
local C = { On = true, Depth = 40 }
Kit.Mod("TestMod", {
    title = { ru = "Снег", en = "Snow" }, description = { ru = "Глубокий снег", en = "Deep snow" }, version = "1",
    config = C,
    settings = {
        { key = "On", type = "bool", label = { ru = "Включён", en = "Enabled" }, help = { ru = "Выключает всё", en = "Turns it all off" } },
        { category = { ru = "Вид", en = "Look" },
            { key = "Depth", type = "number", min = 0, max = 100, step = 5, label = { en = "Depth", ru = "Глубина" } } },
    },
})
local t = readfile(D .. "/config.ini")
for _, want in ipairs({ "; @title Снег\n", "; @desc Глубокий снег\n", "; @help On Выключает всё\n", "; @tr en title Snow\n",
    "; @tr en desc Deep snow\n", "; @tr en label On Enabled\n", "; @tr en help On Turns it all off\n",
    "; @tr en label Depth Depth\n", "; @tr en category 1 Look\n", "; @bool Включён\n", "; @category 1 Вид\n" }) do
    check(t:find(want, 1, true), "missing line: " .. want .. "\n" .. t)
end
local d = Kit.Config.Describe(D .. "/config.ini")
check(d.title == "Снег" and d.settings[1].label == "Включён" and #d.settings == 2, "plain view unchanged by @tr lines")
Kit.Config.Localize(d, "en")
check(d.title == "Snow" and d.desc == "Deep snow" and d.settings[1].label == "Enabled" and d.settings[1].help == "Turns it all off", "english view")
check(d.settings[2].label == "Depth" and d.settings[2].category == "Look", "english label and category")
local d2 = Kit.Config.Localize(Kit.Config.Describe(D .. "/config.ini"), "de")
check(d2.title == "Снег", "no translation keeps the plain text")

-- Kit.Text for a mod's own messages
local lang = "en-GB"
OBJECTS["/Script/Engine.Default__KismetInternationalizationLibrary"] = obj({ GetCurrentLanguage = function() return lang end })
CLK = CLK + 10
check(Kit.Lang() == "en" and Kit.Text({ ru = "Привет", en = "Hello" }) == "Hello", "english text")
lang = "de"; CLK = CLK + 10
check(Kit.Text({ ru = "Привет", en = "Hello" }) == "Hello" and Kit.Text({ ru = "Привет" }) == "Привет" and Kit.Text("x") == "x", "fallbacks")
lang = "ru"; CLK = CLK + 10
check(Kit.Text({ ru = "Привет", en = "Hello" }) == "Привет", "russian text")

-- the engine says "en" until the game applies the saved culture: the ini the player's choice settles it
local INI = "ue4ss/Mods/GameUserSettings.test.ini"
Kit.GameIni = INI
writefile(INI, "[Internationalization]\nCulture=ru\n\n[ScalabilityGroups]\nCulture=de\n")
lang = "en"; CLK = CLK + 10
check(Kit.Lang() == "ru" and Kit.Text({ ru = "Привет", en = "Hello" }) == "Привет", "engine en + ini ru -> ru")
lang = "de"; CLK = CLK + 10
check(Kit.Lang() == "de", "a real engine language is not overridden")
writefile(INI, "[Internationalization]\nCulture=en\n")
lang = "en"; CLK = CLK + 10
check(Kit.Lang() == "en", "ini en -> en")
os.remove(INI); Kit.GameIni = nil

-- the menu shows the mod in the menu's language
package.loaded["MiseryMenu"] = nil
local Menu = require("MiseryMenu")
function IterateGameDirectories()
    return { Game = { Binaries = { Win64 = { ue4ss = { Mods = { TestMod = {} } } } } } }
end
local function find(list) for _, m in ipairs(list) do if m.name == "TestMod" then return m end end end
Menu.Lang = "en"
local m = find(Menu.Discover())
check(m and m.title == "Snow" and m.desc == "Deep snow", "menu title in English: " .. tostring(m and m.title))
check(m.settings[1].label == "Enabled" and m.settings[1].help == "Turns it all off" and m.settings[2].category == "Look", "menu settings in English")
Menu.Lang = "ru"
m = find(Menu.Discover())
check(m.title == "Снег" and m.settings[1].label == "Включён" and m.settings[1].help == "Выключает всё", "menu in Russian")
