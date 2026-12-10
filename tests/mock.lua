-- A fake UE4SS for tests: just enough of its globals for the kit and small mods to run outside the game.
-- tick(n, dt) advances the fake clock and runs every scheduled loop; fire(path, ...) calls the hooks on a function.
-- It copies the real quirks the kit depends on: loops ignore what their callback returns and stop only through
-- CancelDelayedAction; a Blueprint hook runs after the function and its third argument is never called; RegisterHook
-- throws when the function's class is not loaded (and counts it: in the game that is an unsafe lookup miss);
-- FindFirstOf gives an invalid object, FindAllOf gives nil; a hook parameter can only be read with :get().
LOG, LOOPS, HOOKS, KEYS, SHARED, OBJECTS, NOTIFY = {}, {}, {}, {}, {}, {}, {}
CLK, FRAME, SEARCHES, HOOK_MISSES, CANCELLED = 0, 0, 0, 0, 0
function print(s) LOG[#LOG + 1] = tostring(s):gsub("\n$", "") end
-- the clock stub carries a kit chunk name, so the kit's loop guard does not count it as mod code
os.clock = load("return CLK", "@MiseryKit.clock")

function FName(s) return { s = s, ToString = function(self) return self.s end } end
function FText(s) return s end

-- an engine object: any unknown field is a child object, any method call returns one
function obj(fields)
    local o = fields or {}
    local mt = {
        __index = function(t, k)
            if k == "IsValid" then return function() return not rawget(t, "_dead") end end
            if k == "GetAddress" then return function() return tostring(t) end end
            if k == "GetFullName" then return function() return "Object " .. (rawget(t, "_path") or "/Temp/x") end end
            if k == "GetFName" then return function() return FName(rawget(t, "_name") or "x") end end
            local c = obj(); rawset(t, k, c); return c
        end,
        __call = function() return obj() end,
    }
    return setmetatable(o, mt)
end
INVALID = obj({ _dead = true })

FIND_CALLS = 0
function StaticFindObject(p) FIND_CALLS = FIND_CALLS + 1; return OBJECTS[p] or INVALID end
function FindAllOf(cls) SEARCHES = SEARCHES + 1; return OBJECTS["all:" .. cls] end
function FindFirstOf(cls) SEARCHES = SEARCHES + 1; local a = OBJECTS["all:" .. cls]; return a and a[1] or INVALID end
function LoadAsset(p) return OBJECTS[p] end
function StaticConstructObject() return obj() end

local handles = 0
function LoopInGameThreadWithDelay(ms, fn) handles = handles + 1; LOOPS[#LOOPS + 1] = { fn = fn, h = handles }; return handles end
LoopInGameThreadAfterFrames = LoopInGameThreadWithDelay
function CancelDelayedAction(h)
    for i, l in ipairs(LOOPS) do if l.h == h then table.remove(LOOPS, i); CANCELLED = CANCELLED + 1; return true end end
    return false
end
function ExecuteInGameThread(fn) fn() end

-- a class is "loaded" when OBJECTS has its path; loaded(classPath) loads it and tells the waiting notifiers, like
-- the first object of that class appearing in the game. Native /Script/ functions are always there.
local function Native(path) return path:sub(1, 8) == "/Script/" end
function NotifyOnNewObject(class, fn) NOTIFY[#NOTIFY + 1] = { class = class, fn = fn } end
function loaded(class, quiet)
    OBJECTS[class] = OBJECTS[class] or obj()
    if quiet then return end
    for i = #NOTIFY, 1, -1 do
        if NOTIFY[i].class == class and NOTIFY[i].fn(obj()) == true then table.remove(NOTIFY, i) end
    end
end
local ids = 0
function RegisterHook(path, pre, post)
    local class = path:match("^(.-):")
    if OBJECTS["nohook:" .. path] or not (Native(path) or OBJECTS[class]) then
        HOOK_MISSES = HOOK_MISSES + 1
        error("no such function")
    end
    HOOKS[path] = HOOKS[path] or {}
    ids = ids + 1
    if Native(path) then
        table.insert(HOOKS[path], { id = ids, pre = pre, post = post })
        return ids, ids + 1000
    end
    table.insert(HOOKS[path], { id = ids, post = pre })             -- Blueprint: one callback, after the function
    return ids, ids
end
function UnregisterHook(path, pre)
    for i, h in ipairs(HOOKS[path] or {}) do if h.id == pre then table.remove(HOOKS[path], i); return end end
end
function fire(path, ...)
    for _, h in ipairs(HOOKS[path] or {}) do
        local ctx = obj()
        if h.pre then h.pre(ctx, ...) end
        ORDER = (ORDER or 0) + 1                                     -- the hooked function itself runs here
        if h.post then h.post(ctx, ...) end
    end
end
-- a hook parameter as UE4SS hands it over: only :get() and :set() exist, anything else raises
function param(v)
    return setmetatable({}, { __index = function(_, k)
        if k == "get" then return function() return v end end
        if k == "set" then return function(_, x) v = x end end
        error("attempt to index a RemoteUnrealParam with '" .. tostring(k) .. "'")
    end })
end
Key = setmetatable({}, { __index = function(_, k) if k:match("^F%d+$") or #k == 1 then return k end end })
ModifierKey = { CONTROL = "ctrl", SHIFT = "shift", ALT = "alt" }
function RegisterKeyBind(key, a, b)
    KEYS[#KEYS + 1] = { key = key, fn = b or a, mods = b and a or nil }
end
function press(key) for _, k in ipairs(KEYS) do if k.key == key then k.fn() end end end

ModRef = {
    GetSharedVariable = function(_, k) return SHARED[k] end,
    SetSharedVariable = function(_, k, v) SHARED[k] = v end,
}

-- the world and the players the way the engine exposes them without a search: Engine.GameViewport.World and
-- GameplayStatics:GetPlayerController(world, index). PLAYER.pc is the local one, PLAYER.others the host's guests.
-- NET.server / NET.alone are what IsServer / IsStandalone answer. The UEHelpers searches still work and are counted.
PLAYER = { pc = nil, others = {} }
OBJECTS.world = obj()
NET = { server = true, alone = true }
ENGINE = obj({ GameViewport = setmetatable({}, { __index = function(_, k)
    if k == "IsValid" then return function() return true end end
    if k == "World" then return OBJECTS.world or INVALID end
end }) })
OBJECTS["/Script/Engine.Default__GameplayStatics"] = obj({
    GetPlayerController = function(_, world, i)
        if i == 0 then return PLAYER.pc or INVALID end
        return PLAYER.others[i] or INVALID
    end,
})
OBJECTS["/Script/Engine.Default__KismetSystemLibrary"] = obj({
    GetFrameCount = function() return FRAME end,
    IsServer = function() return NET.server end,
    IsStandalone = function() return NET.alone end,
    LineTraceSingle = function() return false end,
})
package.preload["UEHelpers"] = function()
    return {
        GetEngine = function() return ENGINE end,
        GetWorld = function() SEARCHES = SEARCHES + 1; return OBJECTS.world end,
        GetPlayerController = function() SEARCHES = SEARCHES + 1; return PLAYER.pc end,
        FindOrAddFName = FName,
    }
end

function tick(n, dt)
    for _ = 1, n or 1 do
        CLK = CLK + (dt or 0.05)
        FRAME = FRAME + 1
        local now = {}
        for i, l in ipairs(LOOPS) do now[i] = l end
        for _, l in ipairs(now) do l.fn() end                        -- whatever the callback returns is ignored
    end
end
function logged(pat)
    for _, l in ipairs(LOG) do if l:find(pat) then return l end end
end
function check(cond, msg) if not cond then error(msg or "check failed", 2) end end
function readfile(p) local f = io.open(p, "r"); if not f then return nil end; local t = f:read("a"); f:close(); return t end
function writefile(p, t) local f = assert(io.open(p, "w")); f:write(t); f:close() end
