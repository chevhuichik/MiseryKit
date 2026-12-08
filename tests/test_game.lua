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
-- camera fallback: scan, first-person preferred
local p2 = obj()
p2.FirstPersonCamera = INVALID
local tp = obj({ _name = "ThirdPersonCamera", GetOwner = function() return p2 end })
local fp2 = obj({ _name = "FirstPersonCamera", GetOwner = function() return p2 end })
OBJECTS["all:CameraComponent"] = { tp, fp2 }
check(Kit.Camera(p2) == fp2, "scan prefers first person")
check(math.abs(Kit.Wrap(350) - (-10)) < 1e-9 and Kit.Clamp(5, 0, 3) == 3 and Kit.Lerp(0, 10, 2) == 10, "math")
check(math.abs(Kit.Approach(0, 10, 1, 1) - 5) < 1e-9, "approach half-life")
