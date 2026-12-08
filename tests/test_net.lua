-- host -> guest messages go through the RPC hook and are handled on the guest's next tick
local Kit = require("MiseryKit")
local RPC = "/Game/SurvivalGameKitV2/Components/BP_PlayerInventory.BP_PlayerInventory_C:ClientStartCraftingListingTimer"
local M = Kit.Mod("TestMod", {})
local Net = Kit.Net(M)
local got = {}
Net:OnClient("d", function(p) got[#got + 1] = p end)
M:Every(0, "net", function(now) Net:Poll(now) end)
PLAYER.pc = obj({ HasAuthority = function() return false end })
tick(1)
fire(RPC, { get = function() return FName("MK|TestMod|d|a;b") end })
fire(RPC, { get = function() return FName("MN|TestMod|d|other framework") end })
check(#got == 0, "not inside the RPC")
tick(1)
check(#got == 1 and got[1] == "a;b", "guest got the payload")
-- host side: items packed under NET_MAX per message
local sent = {}
local guestInv = obj({ ClientStartCraftingListingTimer = function(_, name) sent[#sent + 1] = name.s end })
local guest = obj({ IsLocalController = function() return false end, BP_PlayerInventory = guestInv })
OBJECTS["all:BP_SGKController_C"] = { guest }
PLAYER.pc = obj({ HasAuthority = function() return true end })
local items = {}
for i = 1, 300 do items[i] = string.rep("x", 9) .. i end
Net:ToClients("d", table.concat(items, ";"))
tick(10)
check(#sent >= 3, "split into several messages: " .. #sent)
for _, s in ipairs(sent) do check(#s <= Kit.NET_MAX + 20, "message size " .. #s) end
