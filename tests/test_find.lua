-- lookups: a miss is held for MISS_HOLD seconds (no second object scan), assets go through the registry first
local Kit = require("MiseryKit")
local P = "/Game/Gone/M_X.M_X"
local n0 = FIND_CALLS
check(not Kit.V(Kit.Find(P)), "miss returns an invalid handle")
check(not Kit.V(StaticFindObject(P)), "global is guarded too")
check(FIND_CALLS == n0 + 1, "second lookup within the hold did not reach the engine")
check(logged("lookup miss %(object scan%): /Game/Gone/M_X.M_X"), "miss logged once")
CLK = CLK + Kit.MISS_HOLD + 1
OBJECTS[P] = obj()
check(Kit.V(Kit.Find(P)), "found after the hold")

-- statics are cached while valid
local gs = obj()
OBJECTS["/Script/Engine.Default__GameplayStatics"] = gs
check(Kit.GS() == gs, "GS")
local c = FIND_CALLS
Kit.GS(); Kit.GS()
check(FIND_CALLS == c, "cached")

-- asset: registry, then LoadAsset; a failure is not retried for 10 s
local reg = obj()
local asset = obj()
reg.GetAsset = function(_, q) if q.AssetName.s == "M_Snow" then return asset end end
OBJECTS["/Script/AssetRegistry.Default__AssetRegistryHelpers"] = reg
check(Kit.Asset("/Game/Mods/M_Snow.M_Snow") == asset, "registry asset")
check(Kit.Asset("/Game/Mods/M_No.M_No") == nil, "missing asset")
local f = FIND_CALLS
check(Kit.Asset("/Game/Mods/M_No.M_No") == nil and FIND_CALLS == f, "missing asset not retried at once")

-- PathOf strips the class name
check(Kit.PathOf(obj({ _path = "/Game/A.B" })) == "/Game/A.B", "PathOf")
