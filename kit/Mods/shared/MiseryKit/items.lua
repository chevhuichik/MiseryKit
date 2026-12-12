-- Items and inventories: struct field names, item table rows, new items, counting, repairing, dropping.
--
-- The game's structs name their fields with a GUID suffix (Amount_5_62DB...). Kit.Fields reads the real names from the
-- struct once, so no GUID is typed by hand. Everything here can be called when the data is not there (title menu,
-- tables not loaded): the answer is nil / false / 0, never an error. Changing inventories only works on the host.
return function(Kit)
    local V = Kit.V
    local STRUCTS = "/Game/SurvivalGameKitV2/Blueprints/Other/Structs/"
    local ITEM_TABLES = {
        "/Game/SurvivalGameKitV2/Blueprints/Items/ItemList.ItemList",
        "/Game/SurvivalGameKitV2/Blueprints/Items/MasterLists/MasterItemList.MasterItemList",
    }

    -- Kit.Fields("S_InvItem") -> { ID = "ID_2_84C2...", Amount = "Amount_5_...", ... } (short name -> engine name), or nil
    -- while the struct cannot be read. Use it as item[f.Amount]. A short name that does not exist reads as nil.
    local fields = {}
    function Kit.Fields(struct)
        local f = fields[struct]
        if f then return f end
        local st = Kit.Asset(STRUCTS .. struct .. "." .. struct)
        if not st then return nil end
        f = {}
        pcall(function()
            st:ForEachProperty(function(p)
                local n = p:GetFName():ToString()
                f[n:match("^(.-)_%d+_%x+$") or n] = n
            end)
        end)
        if next(f) == nil then return nil end
        fields[struct] = f
        return f
    end

    -- the item table row of an item id (S_ItemDetails, fields through Kit.Fields) or nil
    function Kit.ItemRow(id)
        if type(id) ~= "string" or id == "" or id == "None" then return nil end
        for _, path in ipairs(ITEM_TABLES) do
            local dt = Kit.Asset(path)
            if dt then
                local ok, row = pcall(function() return dt:FindRow(id) end)
                if ok and row then return row end
            end
        end
        return nil
    end

    -- the name the game shows for an item id, or nil
    function Kit.ItemName(id)
        local row, f = Kit.ItemRow(id), Kit.Fields("S_ItemDetails")
        if not (row and f) then return nil end
        local ok, s = pcall(function() return row[f.Name]:ToString() end)
        if ok and type(s) == "string" and s ~= "" then return s end
        return nil
    end

    -- a bare S_InvItem for the id, nothing but the plain fields: no magazine, no scope slots. Kit.NewItem is the
    -- game's own way and the better one; this is for when the factory is not there.
    function Kit.Item(id, amount, durability)
        local f = Kit.Fields("S_InvItem")
        if not f or type(id) ~= "string" then return nil end
        local it = {}
        for key, v in pairs({ ID = FName(id), Amount = amount or 1, Durability = durability or 100.0, QuickBindIndex = -1, UseAmount = 1 }) do
            if f[key] then it[f[key]] = v end
        end
        return it
    end

    -- an item made by the game's item factory (the global inventory manager, found through the game mode), so a gun
    -- comes with its magazine and attachment slots. Host only; nil on a guest or when the factory is not found.
    function Kit.NewItem(id, amount)
        local f = Kit.Fields("S_InvItem")
        if not f then return nil end
        local item
        pcall(function()
            local gm = Kit.GS():GetGameMode(Kit.World())
            local got = {}
            gm["SGK GetGlobalInventory"](gm, got)
            local factory = got.GlobalInventory
            if not V(factory) then return end
            local made = {}
            factory:CreateNewItem(FName(id), amount or 1, false, false, false, true, 0, made)
            local name = made[f.ID]
            if name and name:ToString() == id then item = made end
        end)
        if item and f.QuickBindIndex then item[f.QuickBindIndex] = -1 end
        return item
    end

    local function Slots(inv, fn)
        local sf, f = Kit.Fields("S_InvSlot"), Kit.Fields("S_InvItem")
        if not (sf and f) then return end
        pcall(function()
            inv.Inventory:ForEach(function(_, e)
                pcall(function()   -- one unreadable slot must not hide the rest
                    local s = e:get()
                    if s[sf.Occupied] then fn(s, s[sf.Item], sf, f) end
                end)
            end)
        end)
    end

    -- how many of item `id` the inventories in the list hold (Kit.CarriedInventories gives the list for a player)
    function Kit.CountItem(invs, id)
        local total = 0
        for _, inv in ipairs(invs or {}) do
            Slots(inv, function(s, item, sf, f)
                if s[sf.RootIndex] == s[sf.SelfIndex] and (id == nil or item[f.ID]:ToString() == id) then
                    total = total + (tonumber(item[f.Amount]) or 0)
                end
            end)
        end
        return total
    end

    -- Kit.TopUpStacks(inv, want, id): keeps at least `want` of one item in the inventory by raising the stacks in place
    -- (up to the row's MaxStack), then adding a new stack for the rest. `id` is the item to keep; without it the first
    -- stack's item. Returns { slots = root stacks, id = item id or nil, total = amount before, added = amount put in }.
    -- Use it for a magazine: the rounds a gun fires are the stacks in the magazine inventory, not its ItemCount.
    function Kit.TopUpStacks(inv, want, id)
        local r = { slots = 0, total = 0, added = 0 }
        local roots = {}
        Slots(inv, function(s, item, sf, f)
            if s[sf.RootIndex] ~= s[sf.SelfIndex] then return end
            r.slots = r.slots + 1
            id = id or item[f.ID]:ToString()
            r.id = id
            if item[f.ID]:ToString() == id then
                roots[#roots + 1] = item
                r.total = r.total + (tonumber(item[f.Amount]) or 0)
            end
        end)
        r.id = id
        local f, missing = Kit.Fields("S_InvItem"), want - r.total
        if not (f and id) or missing <= 0 then return r end
        local row, df = Kit.ItemRow(id), Kit.Fields("S_ItemDetails")
        local top = df and row and tonumber(row[df.MaxStack]) or want
        for _, item in ipairs(roots) do
            local have = tonumber(item[f.Amount]) or 0
            local put = math.min(missing, top - have)
            if put > 0 and pcall(function() item[f.Amount] = have + put end) then
                missing = missing - put
                r.added = r.added + put
            end
        end
        while missing > 0 do   -- the rest as new stacks; an inventory without room stops the loop
            local n = math.min(missing, top)
            local made = Kit.NewItem(id, n) or Kit.Item(id, n)
            local oa, ob, oc = {}, {}, {}
            if not (made and pcall(function() inv:AttemptToAddItem(made, false, false, oa, ob, oc) end)) or oa.RemainingItem then break end
            missing = missing - n
            r.added = r.added + n
        end
        return r
    end

    -- the player's own inventory plus the inventory inside every worn item (backpack, vest, pockets)
    function Kit.CarriedInventories(pinv)
        local list, seen = {}, {}
        local function Add(inv)
            if not V(inv) then return end
            local a = inv:GetAddress()
            if not seen[a] then seen[a] = true; list[#list + 1] = inv end
        end
        if not V(pinv) then return list end
        Add(pinv)
        local ef, f = Kit.Fields("S_EquipmentSlot"), Kit.Fields("S_InvItem")
        if ef and f then
            for slot = 0, 13 do
                pcall(function() Add(pinv:SelectEquipmentSlot(slot)[ef.Item][f.MasterInventory]) end)
            end
        end
        return list
    end

    -- Kit.SetHeldDurability(pinv, 100.0): the durability of the item in the player's hands. false when nothing is held.
    function Kit.SetHeldDurability(pinv, value)
        local sf, f = Kit.Fields("S_InvSlot"), Kit.Fields("S_InvItem")
        if not (sf and f and V(pinv)) then return false end
        local done = false
        pcall(function()
            local held = pinv.HoldingInvSlot
            if not held[sf.Occupied] then return end
            local id, at = held[sf.Item][f.ID]:ToString(), held[sf.RootIndex]
            local inv = held[sf.Inventory]
            if not V(inv) then inv = pinv end
            Slots(inv, function(s, item)
                if not done and s[sf.SelfIndex] == at and item[f.ID]:ToString() == id then
                    item[f.Durability] = value
                    done = true
                end
            end)
        end)
        return done
    end

    -- Kit.DropItemAt(pinv, item, at): puts the item on the ground as a world item, at `at` ({X,Y,Z}) when given,
    -- otherwise where the game drops it. Returns the dropped actor (true when it could not be found), nil on failure.
    local DROPPED = { "BP_StaticMasterItem_C", "BP_SkeletalMasterItem_C" }
    function Kit.DropItemAt(pinv, item, at)
        if not (item and V(pinv)) then return nil end
        local before = {}
        if at then
            for _, cls in ipairs(DROPPED) do
                for _, a in ipairs(FindAllOf(cls) or {}) do if V(a) then before[a:GetAddress()] = true end end
            end
        end
        if not pcall(function() pinv:SpawnDroppedItem(item, false, nil) end) then return nil end
        if not at then return true end
        local made
        for _, cls in ipairs(DROPPED) do
            for _, a in ipairs(FindAllOf(cls) or {}) do
                if V(a) and not before[a:GetAddress()] then made = made or a end
            end
        end
        if not made then return true end
        pcall(function() made:K2_SetActorLocation({ X = at.X, Y = at.Y, Z = at.Z }, false, {}, true) end)
        return made
    end
end
