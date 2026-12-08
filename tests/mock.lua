-- A fake UE4SS for tests: just enough of its globals for the kit and small mods to run outside the game.
-- tick(n, dt) advances the fake clock and runs every scheduled loop; fire(path, ...) calls the hooks on a function.
LOG, LOOPS, HOOKS, KEYS, SHARED, OBJECTS = {}, {}, {}, {}, {}, {}
CLK = 0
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
function FindAllOf(cls) return OBJECTS["all:" .. cls] end
function FindFirstOf(cls) local a = OBJECTS["all:" .. cls]; return a and a[1] end
function LoadAsset(p) return OBJECTS[p] end
function StaticConstructObject() return obj() end

function LoopInGameThreadWithDelay(ms, fn) LOOPS[#LOOPS + 1] = fn end
function LoopInGameThreadAfterFrames(n, fn) LOOPS[#LOOPS + 1] = fn end
function ExecuteInGameThread(fn) fn() end
function RegisterHook(path, pre, post)
    if OBJECTS["nohook:" .. path] then error("no such function") end
    HOOKS[path] = HOOKS[path] or {}
    table.insert(HOOKS[path], { pre = pre, post = post })
    return 1, 2
end
function fire(path, ...)
    for _, h in ipairs(HOOKS[path] or {}) do
        local ctx = obj()
        h.pre(ctx, ...)
        if h.post then h.post(ctx, ...) end
    end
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

PLAYER = { pc = nil }
package.preload["UEHelpers"] = function()
    return {
        GetWorld = function() return OBJECTS.world end,
        GetPlayerController = function() return PLAYER.pc end,
        FindOrAddFName = FName,
    }
end

function tick(n, dt)
    for _ = 1, n or 1 do
        CLK = CLK + (dt or 0.05)
        for _, f in ipairs(LOOPS) do f() end
    end
end
function logged(pat)
    for _, l in ipairs(LOG) do if l:find(pat) then return l end end
end
function check(cond, msg) if not cond then error(msg or "check failed", 2) end end
function readfile(p) local f = io.open(p, "r"); if not f then return nil end; local t = f:read("a"); f:close(); return t end
function writefile(p, t) local f = assert(io.open(p, "w")); f:write(t); f:close() end
