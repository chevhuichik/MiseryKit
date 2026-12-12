-- items and players: struct field names, item rows, the factory, counting, dropping, players, line hits, weather
local Kit = require("MiseryKit")
local S = "/Game/SurvivalGameKitV2/Blueprints/Other/Structs/"
local function Struct(name, list)
    OBJECTS[S .. name .. "." .. name] = obj({ ForEachProperty = function(_, fn)
        for _, n in ipairs(list) do fn({ GetFName = function() return FName(n) end }) end
    end })
end
check(Kit.Fields("S_InvItem") == nil, "no struct, no fields")
CLK = CLK + 11
Struct("S_InvItem", { "ID_2_84C2CB8945979246059C568DCD463423", "Amount_5_62DB2267439500D86A52E0B2266494D2", "Durability_9_AA", "QuickBindIndex_3_BB" })
Struct("S_InvSlot", { "Occupied_1_AA", "RootIndex_2_AA", "SelfIndex_3_AA", "Item_4_AA", "Inventory_5_AA" })
Struct("S_ItemDetails", { "Name_1_AA" })
local f = Kit.Fields("S_InvItem")
check(f and f.ID == "ID_2_84C2CB8945979246059C568DCD463423" and f.Amount:match("^Amount_5_") and rawget(f, "Nope") == nil, "field names")
local sf = Kit.Fields("S_InvSlot")

-- item rows: first table that has it
OBJECTS["/Game/SurvivalGameKitV2/Blueprints/Items/ItemList.ItemList"] = obj({ FindRow = function(_, id)
    if id == "Food_Bread" then return { [Kit.Fields("S_ItemDetails").Name] = { ToString = function() return "Bread" end } } end
end })
check(Kit.ItemName("Food_Bread") == "Bread" and Kit.ItemName("Nope") == nil and Kit.ItemRow("") == nil and Kit.ItemRow(nil) == nil, "item name")

-- bare item
local it = Kit.Item("Food_Bread", 3)
check(it[f.Amount] == 3 and it[f.ID].s == "Food_Bread" and it[f.Durability] == 100.0 and it[f.QuickBindIndex] == -1, "bare item")

-- the factory goes through the game mode; a wrong id answer is refused
local made = nil
OBJECTS["/Script/Engine.Default__GameplayStatics"].GetGameMode = function()
    return { ["SGK GetGlobalInventory"] = function(_, out) out.GlobalInventory = obj({ CreateNewItem = function(_, id, n, _, _, _, _, _, out2)
        if made then out2[f.ID] = FName(made); out2[f.Amount] = n end
    end }) end }
end
made = "Food_Bread"
local n = Kit.NewItem("Food_Bread", 2)
check(n and n[f.Amount] == 2 and n[f.QuickBindIndex] == -1, "factory item")
made = "Other"
check(Kit.NewItem("Food_Bread", 2) == nil, "factory gave another item")
made = nil
check(Kit.NewItem("Food_Bread", 2) == nil, "factory gave nothing")

-- counting: only the root slot of an item counts
local function Slot(id, amount, at, root)
    return { [sf.Occupied] = true, [sf.RootIndex] = root or at, [sf.SelfIndex] = at,
        [sf.Item] = { [f.ID] = FName(id), [f.Amount] = amount, [f.Durability] = 50 } }
end
local function Inv(slots)
    return obj({ GetAddress = function() return tostring(slots) end,
        Inventory = { ForEach = function(_, fn) for i, s in ipairs(slots) do fn(i, { get = function() return s end }) end end } })
end
local bag = Inv({ Slot("Food_Bread", 2, 1), Slot("Food_Bread", 2, 2, 1), Slot("Drink_Water", 1, 3) })
check(Kit.CountItem({ bag }, "Food_Bread") == 2 and Kit.CountItem({ bag }, "Drink_Water") == 1 and Kit.CountItem({ bag }) == 3, "count")
check(Kit.CountItem(nil, "x") == 0 and Kit.CountItem({ INVALID }, "x") == 0, "count of nothing")

-- carried inventories: the player's own once, plus the worn ones
Struct("S_EquipmentSlot", { "Item_1_AA" })
Struct("S_InvItem", { "ID_2_84C2CB8945979246059C568DCD463423", "Amount_5_62DB2267439500D86A52E0B2266494D2", "Durability_9_AA", "QuickBindIndex_3_BB", "MasterInventory_6_AA" })
fields = nil
local pinv = Inv({})
local worn = Inv({})
pinv.SelectEquipmentSlot = function(_, e) return { [Kit.Fields("S_EquipmentSlot").Item] = { [Kit.Fields("S_InvItem").MasterInventory] = e == 3 and worn or INVALID } } end
check(#Kit.CarriedInventories(pinv) >= 1 and #Kit.CarriedInventories(INVALID) == 0, "carried")

-- repairing the held item writes the durability of the slot in the array
local held = Slot("Weapon_AK74", 1, 4)
local inv2 = Inv({ Slot("Food_Bread", 1, 1), held })
inv2.HoldingInvSlot = { [sf.Occupied] = true, [sf.RootIndex] = 4, [sf.Item] = { [f.ID] = FName("Weapon_AK74") }, [sf.Inventory] = inv2 }
check(Kit.SetHeldDurability(inv2, 100.0) and held[sf.Item][f.Durability] == 100.0, "held durability")
inv2.HoldingInvSlot = { [sf.Occupied] = false }
check(Kit.SetHeldDurability(inv2, 100.0) == false, "nothing held")

-- dropping: the new world item is moved to the spot
local before, spawned = {}, nil
local moved = nil
local actor = obj({ K2_SetActorLocation = function(_, at) moved = at; return true end })
OBJECTS["all:BP_StaticMasterItem_C"] = nil
local dropper = obj({ SpawnDroppedItem = function() OBJECTS["all:BP_StaticMasterItem_C"] = { actor } end })
check(Kit.DropItemAt(dropper, {}, { X = 1, Y = 2, Z = 3 }) == actor and moved.X == 1 and moved.Z == 3, "dropped at the spot")
check(Kit.DropItemAt(dropper, nil, nil) == nil, "no item")

-- players: host sees everybody, name from the player state
local pc1 = obj({ BP_PlayerInventory = obj(), Pawn = obj(), IsLocalController = function() return true end,
    PlayerState = { GetPlayerName = function() return { ToString = function() return "Me" end } end } })
local pc2 = obj({ BP_PlayerInventory = obj(), Pawn = INVALID, IsLocalController = function() return false end })
PLAYER.pc, PLAYER.others[1] = pc1, pc2
local list = Kit.Players({})
check(#list == 2 and list[1].isLocal and list[1].name == "Me" and list[2].pawn == nil and not list[2].isLocal, "players")
check(Kit.PawnOf(obj({ GetOwner = function() return pc1 end })) == pc1.Pawn and Kit.PawnOf({}) == nil, "pawn of")
PLAYER.pc, PLAYER.others[1] = nil, nil

-- view and line hit
local pawn = obj({ K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 100 } end, BaseEyeHeight = 60,
    GetBaseAimRotation = function() return { Pitch = 0, Yaw = 90 } end })
local eye, dir = Kit.PawnView(pawn)
check(eye.Z == 160 and math.abs(dir.Y - 1) < 1e-9 and math.abs(dir.X) < 1e-9, "view")
check(Kit.PawnView(INVALID) == nil, "view of nothing")
OBJECTS["/Script/Engine.Default__KismetSystemLibrary"].LineTraceSingle = function(_, _, _, _, _, _, _, _, hit)
    hit.ImpactPoint = { X = 5, Y = 6, Z = 7 }
    return true
end
local at, hit = Kit.LineHit(eye, { X = 0, Y = 500, Z = 160 }, { pawn })
check(at.X == 5 and at.Z == 7 and hit, "line hit")
OBJECTS["/Script/Engine.Default__KismetSystemLibrary"].LineTraceSingle = function() return false end
check(Kit.LineHit(eye, eye) == nil, "free line")

-- moving, damage, kick
local to
check(Kit.MovePlayer(obj({ K2_SetActorLocation = function(_, p) to = p; return true end }), { X = 1, Y = 2, Z = 3 }) and to.Y == 2, "move")
OBJECTS["/Script/Engine.Default__GameplayStatics"].ApplyDamage = function(_, t, amount) return amount end
check(Kit.Damage(obj(), 50, obj({ Controller = INVALID })) == 50 and Kit.Damage(obj(), 0, nil) == 0 and Kit.Damage(INVALID, 5, nil) == 0, "damage")
local kicked
check(Kit.Kick(obj({ GetOwner = function() return { KickThePlayer = function() kicked = true end } end })) and kicked, "kick")

-- weather manager: found once, a miss is not repeated for 2 s, the class default object is skipped
OBJECTS["all:BP_MultiplayerDynamicWeatherManager_C"] = nil
check(Kit.WeatherManager() == nil, "no weather yet")
local s0 = SEARCHES
check(Kit.WeatherManager() == nil and SEARCHES == s0, "a miss is held")
CLK = CLK + 3
local wm = obj({ _name = "BP_MultiplayerDynamicWeatherManager_C_1" })
OBJECTS["all:BP_MultiplayerDynamicWeatherManager_C"] = { obj({ _name = "Default__BP_MultiplayerDynamicWeatherManager_C" }), wm }
check(Kit.WeatherManager() == wm, "weather manager")

-- notify: warning gets the icon; a local owner takes the direct toast
local shown
local ninv = obj({ GetOwner = function() return { IsLocalController = function() return true end } end,
    CreateNotificationInChild = function(_, d) shown = d end })
Struct("S_NotificationDetails", { "Message_1_AA", "TextColor_2_AA", "IconImage_3_AA" })
CLK = CLK + 11
Kit.Notify(ninv, "hi", true)
check(shown and shown.Message_1_AA == "hi" and shown.TextColor_2_AA.R == 1.0, "notify")
