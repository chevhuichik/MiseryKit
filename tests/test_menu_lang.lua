-- the menu follows the game's language; lang.txt overrides it
local function host()
    CLK = CLK + 10                               -- Kit.Lang caches for 5 s
    package.loaded["MiseryMenu"] = nil
    local f = assert(io.open(KIT_ROOT .. "/kit/Mods/MiseryMenu/Scripts/main.lua", "r")); local src = f:read("a"); f:close()
    assert(load(src, "@MiseryMenu/Scripts/main.lua"))()
    return package.loaded["MiseryMenu"]
end
local lang = "en-US"
OBJECTS["/Script/Engine.Default__KismetInternationalizationLibrary"] = obj({ GetCurrentLanguage = function() return lang end })
check(host().Lang == "en", "English game -> English menu")
check(host().IsOurButton("МОДЫ") and host().IsOurButton("MODS") and not host().IsOurButton("ВЫХОД"), "button in both languages")
lang = "ru"
check(host().Lang == "ru", "Russian game -> Russian menu")
lang = "ru-RU"
local Menu = host()
lang = "de"; CLK = CLK + 10; OBJECTS.world = obj(); tick(2)
check(Menu.Lang == "en", "language switch followed on world change: " .. Menu.Lang)
writefile("ue4ss/Mods/MiseryMenu/lang.txt", "RU\n")
check(host().Lang == "ru", "lang.txt wins")
