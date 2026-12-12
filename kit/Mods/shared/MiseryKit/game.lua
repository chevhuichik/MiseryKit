-- MISERY helpers: the local player, camera, HUD, inventory, traces, host/guest, and small math.
--
-- The world and the local player controller are reached by reading properties from the engine object, which lives
-- as long as the game: Engine.GameViewport.World, then GameplayStatics:GetPlayerController(world, 0). No object
-- search is involved (UEHelpers.GetWorld / GetPlayerController walk the object list on every call). The controller
-- is kept for at most a second, and only while it is valid and the world is the same; everything hanging off it
-- (pawn, HUD, inventory, camera) is read from it on each call, because a respawn or a level change replaces them.
return function(Kit)
    local V = Kit.V
    local UEHelpers = require("UEHelpers")
    local NO_COLOR = { R = 0, G = 0, B = 0, A = 0 }

    -- walked = the property route has worked in this game, so "nothing there" is the answer and no search is needed.
    -- Until then (and in a build where it never works) the old search answers, and the log says so once.
    local engine, engineAt, walked, searchTold = nil, -math.huge, false, false
    local function Searched(what, o)
        if o and not searchTold then
            searchTold = true
            Kit.Print("[MiseryKit] " .. what .. " found by object search, not through the engine object (slower): report this line")
        end
        return o
    end
    function Kit.World()
        if not V(engine) and os.clock() - engineAt >= 1 then
            engineAt = os.clock()
            local ok, e = pcall(function() return UEHelpers.GetEngine() end)
            engine = ok and V(e) and e or nil
        end
        if V(engine) then
            local vp = engine.GameViewport
            if V(vp) then
                walked = true
                local w = vp.World
                return V(w) and w or nil
            end
        end
        if walked then return nil end
        local ok, w = pcall(UEHelpers.GetWorld)
        return Searched("world", ok and V(w) and w or nil)
    end
    local mine, mineWorld, mineAt = nil, nil, 0
    function Kit.PC()
        local w = Kit.World()
        local gs = walked and Kit.GS()
        if not gs then
            local ok, c = pcall(UEHelpers.GetPlayerController)
            return Searched("player controller", ok and V(c) and c or nil)
        end
        if not w then
            mine = nil
            return nil
        end
        local wa, now = w:GetAddress(), os.clock()
        if mine and mineWorld == wa and now - mineAt < 1 and V(mine) then return mine end
        mine = nil
        pcall(function()
            local c = gs:GetPlayerController(w, 0)
            if V(c) and c:IsLocalController() == false then       -- not ours: the local one is somewhere behind it
                for i = 1, 7 do
                    local o = gs:GetPlayerController(w, i)
                    if not V(o) then break end
                    if o:IsLocalController() == true then c = o break end
                end
            end
            if V(c) then mine, mineWorld, mineAt = c, wa, now end
        end)
        return mine
    end
    -- every player controller this machine has: all players on the host, only the local one on a guest
    function Kit.Controllers()
        local out, w = {}, Kit.World()
        local gs = walked and Kit.GS()
        if gs then
            if w then
                pcall(function()
                    for i = 0, 31 do
                        local c = gs:GetPlayerController(w, i)
                        if not V(c) then break end
                        out[#out + 1] = c
                    end
                end)
            end
            return out
        end
        for _, c in ipairs(FindAllOf("BP_SGKController_C") or {}) do if V(c) then out[#out + 1] = c end end
        return out
    end
    function Kit.Pawn()
        local pc = Kit.PC()
        local p = pc and pc.Pawn
        return V(p) and p or nil
    end
    function Kit.Alive(o) return V(o) end
    -- the local player's HUD widget (BP_SGKController.PlayerHUD) or nil
    function Kit.HUD()
        local pc = Kit.PC()
        local h = pc and pc.PlayerHUD
        return V(h) and h or nil
    end
    -- the local player's inventory component (BP_PlayerInventory) or nil
    function Kit.Inventory()
        local pc = Kit.PC()
        local inv = pc and pc.BP_PlayerInventory
        return V(inv) and inv or nil
    end
    -- true when the inventory screen is closed, false when open, nil when there is no player
    function Kit.InventoryClosed()
        local inv = Kit.Inventory()
        if not inv then return nil end
        local ok, open = pcall(function() return inv.InventoryOpen end)
        if not ok then return nil end
        return open ~= true
    end

    -- a survival stat of the local player: Kit.Stat("Health") -> current, max, or nothing while there is no player.
    -- Names: Health, Stamina, Hunger, Thirst, Radiation, Insanity. The stats live on the controller's inventory
    -- component, not on the pawn. Changing one only works on the host.
    function Kit.Stat(name)
        local inv = Kit.Inventory()
        if not inv then return nil end
        local ok, cur, max = pcall(function() return inv["Current" .. name], inv["Max" .. name] end)
        if ok and type(cur) == "number" and type(max) == "number" then return cur, max end
    end

    -- the player's first-person camera (the pawn also has a third-person one, picked by mistake ~1/3 of spawns once).
    -- A pawn without a FirstPersonCamera property gets its camera from a search over all cameras; the answer is kept
    -- for that pawn and a search that found nothing is not repeated for 5 s.
    local camPawn, camFound, camAt = nil, nil, -math.huge
    function Kit.Camera(pawn)
        pawn = pawn or Kit.Pawn()
        if not pawn then return nil end
        local ok, c = pcall(function() return pawn.FirstPersonCamera end)
        if ok and V(c) then return c end
        local key, any = pawn:GetAddress(), nil
        if camPawn == key then
            if V(camFound) then return camFound end
            if os.clock() - camAt < 5 then return nil end
        end
        camPawn, camFound, camAt = key, nil, os.clock()
        for _, cam in ipairs(FindAllOf("CameraComponent") or {}) do
            if V(cam) then
                local owner = cam:GetOwner()
                if V(owner) and owner:GetAddress() == key then
                    if cam:GetFName():ToString():find("FirstPerson", 1, true) then camFound = cam return cam end
                    any = any or cam
                end
            end
        end
        camFound = any
        return any
    end

    -- line trace on the Visibility channel; returns the hit result table or nil
    function Kit.Trace(ctx, a, b, ignore, complex)
        local hit = {}
        local ok, got = pcall(function()
            return Kit.KSL():LineTraceSingle(ctx or Kit.World(), a, b, 0, complex == true, ignore or {}, 0, hit, true, NO_COLOR, NO_COLOR, 0)
        end)
        if ok and got then return hit end
    end

    -- Kit.Role(): what this machine is in the session: "solo" (no network game), "host" (it is the server, guests
    -- or not), "guest" (joined someone), or nil while that cannot be told yet (no world or no local controller, as
    -- in a loading screen). Asked from the engine, nothing is counted.
    function Kit.Role()
        local w, ksl = Kit.World(), Kit.KSL()
        if not (w and ksl and Kit.PC()) then return nil end
        local ok, server, alone = pcall(function() return ksl:IsServer(w), ksl:IsStandalone(w) end)
        if not ok then return nil end
        if server == false then return "guest" end
        if alone == true then return "solo" end
        if server == true and alone == false then return "host" end
    end
    -- Kit.NetMode(): who else is here right now: "guest" (joined someone), "host" (this machine is the server AND
    -- another player is connected) or "solo" (nobody else: single player, or a host still waiting for guests; also
    -- the answer when it cannot be told). For "am I the server at all" use Kit.Role() or Kit.IsHost().
    function Kit.NetMode()
        local w = Kit.World()
        local ok, m = pcall(function() return Kit.KSL():IsServer(w) end)
        if not ok then return "solo" end
        if not m then return "guest" end
        return #Kit.Controllers() > 1 and "host" or "solo"
    end
    -- true on the host and in single player (this game decides; guests only show)
    function Kit.IsHost()
        local pc = Kit.PC()
        local ok, h = pcall(function() return pc:HasAuthority() end)
        return pc ~= nil and ok and h == true
    end
    function Kit.IsGuest() return Kit.PC() ~= nil and not Kit.IsHost() end

    -- true while the game window is in front, false when the player switched to another program or minimized the
    -- game, nil when it cannot be told. The engine shows scripts nothing about focus, so focus.dll next to this file
    -- asks Windows (its source is tools/focus in the kit repository). The library knows nothing about Lua: called
    -- with one argument it gives that argument back when the game is away and gives nothing back when it is in front.
    local away, awayTried
    function Kit.Focused()
        if not awayTried then
            awayTried = true
            local ok, f, why = pcall(function() return package.loadlib(Kit.ModsDir .. "/shared/MiseryKit/focus.dll", "focus") end)
            if ok and type(f) == "function" then away = f
            else Kit.Print("[MiseryKit] focus.dll did not load, Kit.Focused() is unknown: " .. tostring(why or f)) end
        end
        if not away then return nil end
        return away(true) ~= true
    end

    -- the player's language: "ru", "en", "de"... from MiseryMenu/lang.txt if the player set one, else the game's own.
    -- Read at most every 5 s. Kit.Text(t) picks from { ru = "...", en = "..." }: this language, else English, else any.
    local langAt, langVal = -math.huge, nil
    function Kit.Lang()
        local now = os.clock()
        if langVal and now - langAt < 5 then return langVal end
        langAt = now
        local l
        local f = io.open(Kit.ModsDir .. "/MiseryMenu/lang.txt", "r")
        if f then
            local s = (f:read("*l") or ""):lower():gsub("[^a-z]", "")
            f:close()
            if s ~= "" then l = s end
        end
        local forced = l
        if not l then
            pcall(function()
                local v = Kit.Static("/Script/Engine.Default__KismetInternationalizationLibrary"):GetCurrentLanguage()
                v = type(v) == "string" and v or v:ToString()
                l = v:lower():match("^%a+")
            end)
        end
        -- The engine reports "en" until the game's own settings widget applies the saved culture (InitCulture), which can be never in
        -- a session: a Russian player then sees English. The ini holds what the player chose, so it settles "en" and "unknown".
        if not forced and (not l or l == "en") then
            local la = os.getenv("LOCALAPPDATA")   -- the game saves settings here; the Saved folder next to the game can hold a stale copy
            local ini = (Kit.GameIni and io.open(Kit.GameIni, "r")) or (la and io.open(la .. "/MISERY/Saved/Config/Windows/GameUserSettings.ini", "r"))
                or io.open(Kit.ModsDir .. "/../../../../Saved/Config/Windows/GameUserSettings.ini", "r")
            if ini then
                local text = ini:read("a") or ""
                ini:close()
                local c = text:match("%[Internationalization%][^%[]-Culture%s*=%s*(%a+)")
                if c then l = c:lower() end
            end
        end
        langVal = l or langVal or "en"
        return langVal
    end
    function Kit.Text(t)
        if type(t) ~= "table" then return t end
        local v = t[Kit.Lang()]
        if v == nil then v = t.en end
        if v == nil then v = Kit.Config.Plain(t) end
        return v
    end

    -- small math
    function Kit.Clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
    function Kit.Lerp(a, b, k) return a + (b - a) * Kit.Clamp(k, 0, 1) end
    function Kit.Wrap(deg) return (deg + 180) % 360 - 180 end
    function Kit.Dist(a, b)
        local dx, dy, dz = a.X - b.X, a.Y - b.Y, (a.Z or 0) - (b.Z or 0)
        return math.sqrt(dx * dx + dy * dy + dz * dz)
    end
    -- frame-rate independent smoothing: move toward target with a half-life in seconds
    function Kit.Approach(cur, target, halfLife, dt)
        if halfLife <= 0 then return target end
        return target + (cur - target) * 0.5 ^ (dt / halfLife)
    end

    -- bodycam lens for mod HUD widgets: one full-screen RetainerBox in the game HUD canvas whose effect material
    -- bends what is inside like the scene. Widgets put into the inner canvas bend with the picture. Needs the
    -- material from the BetterSnow pak; without it the HUD canvas itself is returned. Found again every call.
    Kit.LENS_UI = "/Game/Mods/BetterSnow/M_BodycamFishUI.M_BodycamFishUI"
    function Kit.Lens(hud)
        hud = hud or Kit.HUD()
        local cp = V(hud) and hud.HUDCanvasPanel
        if not V(cp) then return nil end
        for i = 0, cp:GetChildrenCount() - 1 do
            local w = cp:GetChildAt(i)
            if V(w) and w:GetFName():ToString() == "MiseryLens" then
                local inner = w:GetChildAt(0)
                if V(inner) then return w, inner end
            end
        end
        local base = Kit.Asset(Kit.LENS_UI)
        if not base then return nil end
        local rb = StaticConstructObject(Kit.Find("/Script/UMG.RetainerBox"), hud.WidgetTree, FName("MiseryLens"))
        local inner = StaticConstructObject(Kit.Find("/Script/UMG.CanvasPanel"), hud.WidgetTree)
        rb:SetEffectMaterial(base); rb:SetTextureParameter(FName("Texture")); rb:SetRetainRendering(false)
        rb:SetContent(inner)
        rb:SetVisibility(3); inner:SetVisibility(3)          -- HitTestInvisible: never swallow inventory clicks
        local slot = cp:AddChildToCanvas(rb)
        slot:SetZOrder(-5)                                    -- above the helmet and gas mask overlays (-10)
        slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 1, Y = 1 } })
        slot:SetOffsets({ Left = 0, Top = 0, Right = 0, Bottom = 0 })
        return rb, inner
    end
    function Kit.LensCanvas(hud)
        hud = hud or Kit.HUD()
        local ok, _, inner = pcall(Kit.Lens, hud)
        if ok and V(inner) then return inner end
        return V(hud) and hud.HUDCanvasPanel or nil
    end
end
