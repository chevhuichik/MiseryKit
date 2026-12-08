-- Host of the mods menu (МОДЫ / MODS): main menu button, Esc menu button, the menu key (F9, or the key in key.txt).
-- Language: lang.txt next to this mod's folder holds "ru" or "en"; Russian when the file is missing.
-- The code is in shared/MiseryMenu.lua.
local Kit = require("MiseryKit")
local M = Kit.Mod("MiseryMenu", {})
local lang = "ru"
local f = io.open(M.Dir .. "/lang.txt", "r")
if f then
    local s = (f:read("*l") or ""):lower():gsub("[^a-z]", "")
    f:close()
    if s == "en" or s == "ru" then lang = s end
end
require("MiseryMenu").Start(M, { lang = lang })
