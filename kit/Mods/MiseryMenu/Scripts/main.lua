-- Host of the mods menu (МОДЫ / MODS): main menu button, Esc menu button, the menu key (F9, or the key in key.txt).
-- Language: the game's own (Russian game -> Russian menu, anything else -> English). lang.txt in this mod's folder
-- ("ru" or "en") overrides it. Read again on every world change, so a language switch in the game settings follows.
-- The code is in shared/MiseryMenu.lua.
local Kit = require("MiseryKit")
local M = Kit.Mod("MiseryMenu", {})
local Menu = require("MiseryMenu")

local function Forced()
    local f = io.open(M.Dir .. "/lang.txt", "r")
    if not f then return nil end
    local s = (f:read("*l") or ""):lower():gsub("[^a-z]", "")
    f:close()
    if s == "en" or s == "ru" then return s end
end

local function GameLanguage()
    local lang
    pcall(function()
        local v = Kit.Static("/Script/Engine.Default__KismetInternationalizationLibrary"):GetCurrentLanguage()
        lang = type(v) == "string" and v or v:ToString()
    end)
    if type(lang) ~= "string" or lang == "" then return nil end
    return lang:lower():match("^ru") and "ru" or "en"
end

local function Pick()
    local lang = Forced() or GameLanguage() or Menu.Lang
    if lang ~= Menu.Lang then M.Log("menu language: " .. lang) end
    Menu.Lang = lang
end

Pick()
Menu.Start(M, { lang = Menu.Lang })
M:OnWorld(Pick)
