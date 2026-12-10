-- Finding engine objects without crashing the game.
--
-- What is known about UE4SS StaticFindObject in this build:
--   * a lookup that finds a top-level object (a class, a default object, an asset) answers from the engine's hash
--     tables in about 0.1 ms
--   * a lookup that MISSES falls back to a walk over the whole object array (about 2.3 ms) with no lock against the
--     engine's loading and garbage-collection threads. Seven crash dumps all ended there, each with the missing path
--     on the stack (a collected material ~64 s after start, a dead pawn, an overlay material 9 s after start). The
--     danger is that race, not the time.
--   * a lookup of a nested path ("...:PersistentLevel.Actor_0.Component") can take 2 ms and more even when it finds
--     the object. Whether that slow road is the same unlocked walk is not known, so it is not called safe here: such
--     paths are logged once as "slow lookup" and should be replaced by reading the property from the owner.
-- So:
--   * Kit.Find  looks a path up, and a path that missed is not looked up again for 10 s; each miss is logged once
--   * Kit.Asset gets assets through the asset registry first, which never scans
--   * for something that lives in the level, keep the owner and read the property again (pawn.FirstPersonCamera),
--     or keep the object and check Kit.V before every use; a stored path of a dead actor is a guaranteed miss
return function(Kit)
    local V = Kit.V
    local UEHelpers = require("UEHelpers")
    local rawFind = StaticFindObject
    Kit.MISS_HOLD = 10
    local missed, missCount, told = {}, 0, {}

    local function Tell(kind, path)
        if told[path] then return end
        told[path] = true
        Kit.Print("[MiseryKit] " .. kind .. ": " .. path)
    end

    function Kit.Find(path, ...)
        if type(path) ~= "string" or select("#", ...) > 0 then return rawFind(path, ...) end
        local m = missed[path]
        if m and os.clock() - m.t < Kit.MISS_HOLD then return m.o end   -- the invalid handle of the first miss
        local t0 = os.clock()
        local o = rawFind(path)
        if V(o) then
            missed[path] = nil
            -- found, but as slow as a walk over all objects (seen with nested paths). Not proven safe: worth removing.
            if os.clock() - t0 >= 0.002 then Tell("slow lookup (scan?)", path) end
            return o
        end
        if missCount > 400 then missed, missCount, told = {}, 0, {} end -- paths of dead actors pile up
        if not m then missCount = missCount + 1 end
        missed[path] = { t = os.clock(), o = o }
        Tell("lookup miss (object scan)", path)
        return o
    end
    -- this Lua state only: older code in the same mod that calls StaticFindObject gets the guard too
    StaticFindObject = Kit.Find

    -- default objects (CDOs) and other objects that live as long as the game: cached while valid
    local statics = {}
    function Kit.Static(path)
        if not V(statics[path]) then statics[path] = Kit.Find(path) end
        return V(statics[path]) and statics[path] or nil
    end
    function Kit.GS() return Kit.Static("/Script/Engine.Default__GameplayStatics") end
    function Kit.KSL() return Kit.Static("/Script/Engine.Default__KismetSystemLibrary") end
    function Kit.KML() return Kit.Static("/Script/Engine.Default__KismetMathLibrary") end
    function Kit.KMatL() return Kit.Static("/Script/Engine.Default__KismetMaterialLibrary") end
    function Kit.WBL() return Kit.Static("/Script/UMG.Default__WidgetBlueprintLibrary") end
    function Kit.Class(path) return Kit.Static(path) end

    -- an asset by full object path ("/Game/X/M_Foo.M_Foo"), found again on every call: the garbage collector frees an
    -- asset nothing in the level holds, so a cached handle goes stale. A path that could not be loaded is not tried
    -- again for 10 s.
    local missAt = {}
    function Kit.Asset(path)
        if missAt[path] and os.clock() - missAt[path] < 10 then return nil end
        local o
        pcall(function()
            local pkg, name = path:match("^(.-)%.([^%.]+)$")
            o = Kit.Static("/Script/AssetRegistry.Default__AssetRegistryHelpers"):GetAsset({
                PackageName = UEHelpers.FindOrAddFName(pkg), AssetName = UEHelpers.FindOrAddFName(name) })
        end)
        if not V(o) then pcall(function() o = LoadAsset(path) end) end
        if not V(o) then o = Kit.Find(path) end            -- last: an object that is no asset (guarded above)
        missAt[path] = not V(o) and os.clock() or nil
        return V(o) and o or nil
    end

    -- the path of an object, for logs and for finding a long-lived object again. For actors and components of the
    -- level a lookup by path is slow even when it finds them and a miss once they are gone: keep those by reference
    -- with a Kit.V check, or read them from their owner.
    function Kit.PathOf(o)
        local n = o:GetFullName()
        return n:match("^%S+%s+(.+)$") or n
    end
end
