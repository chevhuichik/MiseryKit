-- Players and actors: who is in the game, where they look, moving, hurting, kicking, the weather manager, the toast.
-- Every call answers nil / false when the thing is not there (title menu, loading); none raises. Moving, damage and
-- kicking only work on the host.
return function(Kit)
    local V = Kit.V

    -- Kit.PawnOf(inventory) -> the pawn of the controller that owns this player inventory, or nil
    function Kit.PawnOf(inv)
        local ok, pawn = pcall(function() return inv:GetOwner().Pawn end)
        return ok and V(pawn) and pawn or nil
    end

    -- Kit.PawnView(pawn) -> eye position {X,Y,Z}, unit view direction {X,Y,Z}; nil when the pawn cannot say
    function Kit.PawnView(pawn)
        local ok, x, y, z, pitch, yaw = pcall(function()
            local at, aim = pawn:K2_GetActorLocation(), pawn:GetBaseAimRotation()
            return at.X, at.Y, at.Z + (pawn.BaseEyeHeight or 0), aim.Pitch or 0, aim.Yaw or 0
        end)
        if not (ok and type(x) == "number" and type(pitch) == "number") then return nil end
        local flat = math.cos(math.rad(pitch))
        return { X = x, Y = y, Z = z }, { X = flat * math.cos(math.rad(yaw)), Y = flat * math.sin(math.rad(yaw)), Z = math.sin(math.rad(pitch)) }
    end

    -- Kit.LineHit(from, to, ignore, complex) -> first thing the line meets as plain numbers {X,Y,Z}, and the hit
    -- struct; nil when the line is free. `ignore` is a list of actors to look through.
    function Kit.LineHit(from, to, ignore, complex)
        local hit = Kit.Trace(nil, from, to, ignore, complex)
        local p = hit and hit.ImpactPoint
        if type(p) ~= "table" and type(p) ~= "userdata" then return nil end
        local ok, x, y, z = pcall(function() return p.X, p.Y, p.Z end)
        if not (ok and type(x) == "number") then return nil end
        return { X = x, Y = y, Z = z }, hit
    end

    -- Kit.NavPoint(at, reach) -> the nearest spot on the navigation mesh within `reach` ({X,Y,Z} half-size box), or nil
    function Kit.NavPoint(at, reach)
        local out = {}
        local ok, found = pcall(function()
            return Kit.Static("/Script/NavigationSystem.Default__NavigationSystemV1")
                :K2_ProjectPointToNavigation(Kit.World(), at, out, nil, nil, reach or { X = 50, Y = 50, Z = 250 })
        end)
        if ok and found and type(out.X) == "number" then return { X = out.X, Y = out.Y, Z = out.Z } end
        return nil
    end

    -- Kit.MovePlayer(pawn, to): put the pawn at `to` ({X,Y,Z}); true when it moved
    function Kit.MovePlayer(pawn, to)
        local ok, moved = pcall(function() return pawn:K2_SetActorLocation(to, false, {}, true) end)
        return ok and moved == true
    end

    -- Kit.Damage(target, amount, by, causer) -> the damage that was dealt (0 when none). `by` is the pawn that hurts.
    function Kit.Damage(target, amount, by, causer)
        amount = tonumber(amount)
        if not amount or amount <= 0 or not V(target) then return 0 end
        local ok, dealt = pcall(function()
            local controller = V(by) and by.Controller or nil
            if not V(controller) then controller = nil end
            return Kit.GS():ApplyDamage(target, amount, controller, causer or by, nil)
        end)
        return ok and tonumber(dealt) or 0
    end

    -- Kit.Kick(inventory) -> true when the kick was sent; the player is the owner of that player inventory
    function Kit.Kick(inv)
        local ok = pcall(function()
            local pc = inv:GetOwner()
            pc:KickThePlayer()
        end)
        return ok
    end

    local function NameOf(pc, pawn, inv)
        local name
        pcall(function() name = pc.PlayerState:GetPlayerName():ToString() end)
        if type(name) ~= "string" or name == "" then pcall(function() name = pawn.CustomPlayerName:ToString() end) end
        if type(name) ~= "string" or name == "" then pcall(function() name = inv.PlayerName:ToString() end) end
        return type(name) == "string" and name ~= "" and name or nil
    end

    -- Kit.Players(out) -> list of { inv = player inventory, pawn = pawn or nil, name = string or nil, isLocal = bool }.
    -- The host sees everybody, a guest only itself. `out` is reused when given.
    function Kit.Players(out)
        out = out or {}
        for i = #out, 1, -1 do out[i] = nil end
        for _, pc in ipairs(Kit.Controllers()) do
            local ok, inv, pawn, here = pcall(function() return pc.BP_PlayerInventory, pc.Pawn, pc:IsLocalController() end)
            if ok and V(inv) then
                if not V(pawn) then pawn = nil end
                out[#out + 1] = { inv = inv, pawn = pawn, name = NameOf(pc, pawn, inv), isLocal = here == true }
            end
        end
        return out
    end

    -- Kit.WeatherManager() -> the world's weather manager (time of day, weather, season) or nil. A lookup that finds
    -- nothing is not repeated for 2 s: the search walks every object.
    local weather, weatherAt = nil, -math.huge
    function Kit.WeatherManager()
        if V(weather) then return weather end
        weather = nil
        if os.clock() - weatherAt < 2 then return nil end
        weatherAt = os.clock()
        for _, w in ipairs(FindAllOf("BP_MultiplayerDynamicWeatherManager_C") or {}) do
            if V(w) and not w:GetFName():ToString():find("^Default__") then weather = w break end
        end
        return weather
    end

    -- Kit.Notify(inventory, text, warning): the game's own toast in the corner for that player. nil inventory = this player.
    local WARNING_ICON = "/Game/SurvivalGameKitV2/Textures/UI/T_WarningIcon_UI.T_WarningIcon_UI"
    function Kit.Notify(inv, text, warning)
        pcall(function()
            inv = inv or Kit.Inventory()
            local f = Kit.Fields("S_NotificationDetails")
            if not (V(inv) and f) then return end
            local d = {}
            d[f.Message] = FText(tostring(text))
            d[f.TextColor] = warning and { R = 1.0, G = 0.25, B = 0.2, A = 1.0 } or { R = 0.85, G = 0.85, B = 0.85, A = 1.0 }
            if warning then d[f.IconImage] = Kit.Asset(WARNING_ICON) end
            if inv:GetOwner():IsLocalController() then inv:CreateNotificationInChild(d) else inv:ClientCreateNotification(d) end
        end)
    end
end
