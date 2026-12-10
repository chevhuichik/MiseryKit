-- player helpers
local Kit = require("MiseryKit")
check(Kit.Pawn() == nil and Kit.InventoryClosed() == nil, "no player")
local fp = obj({ _name = "FirstPersonCamera" })
local pawn = obj({ FirstPersonCamera = fp })
local inv = obj({ InventoryOpen = false })
PLAYER.pc = obj({ Pawn = pawn, BP_PlayerInventory = inv, PlayerHUD = obj() })
check(Kit.Pawn() == pawn, "pawn")
check(Kit.Camera() == fp, "first-person camera")
check(Kit.InventoryClosed() == true, "closed")
inv.InventoryOpen = true
check(Kit.InventoryClosed() == false, "open")
-- the world and the controller come from the engine object, never from an object search, however often asked
local searches = SEARCHES
for _ = 1, 50 do Kit.World(); Kit.PC(); Kit.Pawn(); Kit.HUD(); Kit.Inventory() end
check(SEARCHES == searches, "world/controller searched objects " .. (SEARCHES - searches) .. " times")
-- the kept controller is dropped when it dies and when the world changes
local pc1 = PLAYER.pc
pc1._dead = true
PLAYER.pc = obj({ Pawn = obj() })
check(Kit.PC() == PLAYER.pc, "a dead controller is not handed out")
OBJECTS.world = obj()
PLAYER.pc = obj({ Pawn = pawn, BP_PlayerInventory = inv, PlayerHUD = obj() })
check(Kit.PC() == PLAYER.pc and Kit.Pawn() == pawn, "a new world gives its own controller at once")
OBJECTS.world = nil
check(Kit.World() == nil and Kit.PC() == nil and Kit.Pawn() == nil, "no world, no player")
OBJECTS.world = obj()
-- on a host the first controller may be a guest's: the local one is taken
local guestPc = obj({ IsLocalController = function() return false end })
local localPc = obj({ IsLocalController = function() return true end })
local own = PLAYER.pc
PLAYER.pc, PLAYER.others[1] = guestPc, localPc
check(Kit.PC() == localPc, "local controller preferred")
PLAYER.pc, PLAYER.others[1] = own, nil
CLK = CLK + 2
check(Kit.PC() == own, "kept for a second at most")

-- stats live on the controller's inventory component
inv.CurrentHealth, inv.MaxHealth = 40, 100
local cur, max = Kit.Stat("Health")
check(cur == 40 and max == 100 and Kit.Stat("Nonsense") == nil, "Kit.Stat")

-- role: asked from the engine. NetMode keeps its old meaning: "host" only while a guest is connected
NET.server, NET.alone = true, true
check(Kit.Role() == "solo" and Kit.NetMode() == "solo", "single player")
NET.alone = false
check(Kit.Role() == "host" and Kit.NetMode() == "solo", "a host without guests is a host by role: " .. tostring(Kit.Role()))
PLAYER.others[1] = obj()
check(Kit.Role() == "host" and Kit.NetMode() == "host" and #Kit.Controllers() == 2, "host with a guest")
PLAYER.others[1] = nil
NET.server = false
check(Kit.Role() == "guest" and Kit.NetMode() == "guest", "guest")
NET.server, NET.alone = true, true
PLAYER.pc = nil
CLK = CLK + 2
check(Kit.Role() == nil, "role unknown without a local controller")
PLAYER.pc = own
check(SEARCHES == searches, "roles searched objects")

-- camera fallback: scan, first-person preferred; the answer is kept for that pawn
local p2 = obj()
p2.FirstPersonCamera = INVALID
local tp = obj({ _name = "ThirdPersonCamera", GetOwner = function() return p2 end })
local fp2 = obj({ _name = "FirstPersonCamera", GetOwner = function() return p2 end })
OBJECTS["all:CameraComponent"] = { tp, fp2 }
check(Kit.Camera(p2) == fp2, "scan prefers first person")
searches = SEARCHES
for _ = 1, 20 do check(Kit.Camera(p2) == fp2, "kept camera") end
check(SEARCHES == searches, "camera scan repeated " .. (SEARCHES - searches) .. " times")
local p3 = obj()
p3.FirstPersonCamera = INVALID
for _ = 1, 20 do check(Kit.Camera(p3) == nil, "pawn without a camera") end
check(SEARCHES == searches + 1, "a scan that found nothing is not repeated at once")
check(math.abs(Kit.Wrap(350) - (-10)) < 1e-9 and Kit.Clamp(5, 0, 3) == 3 and Kit.Lerp(0, 10, 2) == 10, "math")
check(math.abs(Kit.Approach(0, 10, 1, 1) - 5) < 1e-9, "approach half-life")
-- window focus: unknown without the library, then whatever the library says
local realLoad = package.loadlib
package.loadlib = function() return nil, "no such file" end
check(Kit.Focused() == nil, "focus unknown without focus.dll")
package.loaded["MiseryKit.game"] = nil
local Kit2, AWAY = {}, false
for k, v in pairs(Kit) do Kit2[k] = v end
package.loadlib = function(path, name)
    check(path == "ue4ss/Mods/shared/MiseryKit/focus.dll" and name == "focus", "focus.dll path")
    return function(x) if AWAY then return x end end
end
require("MiseryKit.game")(Kit2)
check(Kit2.Focused() == true, "in front")
AWAY = true
check(Kit2.Focused() == false, "away")
package.loadlib = realLoad
