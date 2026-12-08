-- Host of the mods menu (МОДЫ / MODS): main menu button, Esc menu button, the menu key (F9, or the key in key.txt).
-- Language: Kit.Lang(), i.e. lang.txt in this mod's folder ("ru" or "en") if present, else the game's own. Russian
-- for a Russian game, English for any other. Read again on every world change, so a switch in the game follows.
-- The code is in shared/MiseryMenu.lua.
local Kit = require("MiseryKit")
local M = Kit.Mod("MiseryMenu", {})
local Menu = require("MiseryMenu")

local function Pick()
    local lang = Kit.Lang() == "ru" and "ru" or "en"
    if lang ~= Menu.Lang then M.Log("menu language: " .. lang) end
    Menu.Lang = lang
end

Pick()
Menu.Start(M, { lang = Menu.Lang })
M:OnWorld(Pick)
