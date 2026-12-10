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
loaded("/Game/SurvivalGameKitV2/Components/BP_PlayerInventory.BP_PlayerInventory_C")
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
PLAYER.pc = obj({ HasAuthority = function() return true end, IsLocalController = function() return true end })
PLAYER.others[1] = guest
CLK = CLK + 2                                                -- the guest-side controller was kept for a second
local searches = SEARCHES
local items = {}
for i = 1, 300 do items[i] = string.rep("x", 9) .. i end
Net:ToClients("d", table.concat(items, ";"))
tick(10)
check(#sent >= 3, "split into several messages: " .. #sent)
for _, s in ipairs(sent) do check(#s <= Kit.NET_MAX + 20, "message size " .. #s) end
check(SEARCHES == searches, "guests found without an object search")
-- every new text stays in the engine's name table for the session, so a mod's total is capped and the log says so
check(Net.sentBytes > 3000, "sent bytes counted: " .. Net.sentBytes)
Kit.LIMITS.netBytes = Net.sentBytes + 60
local before = #sent
Net:ToClients("d", string.rep("y", 40)); tick(10)
check(#sent == before + 1, "under the cap it goes out")
Net:ToClients("d", string.rep("z", 40)); tick(10)
Net:ToClients("d", string.rep("w", 40)); tick(10)
check(#sent == before + 1 and logged("net: .* MB of messages sent"), "over the cap it is dropped and logged")
