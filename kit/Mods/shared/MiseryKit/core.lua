-- MiseryKit core: the mod object, its scheduler and the guard around every piece of mod code.
--
-- One UE4SS mod = one Lua state, so every mod loads its own copy of the kit; nothing here is shared between mods
-- except through ModRef shared variables (settings change counter, duplicate check, time used in this frame).
--
-- The rules this file enforces, each one learned from a real crash or freeze:
--   * mod code runs in named steps; an error, a slow run or an endless loop switches that step off, never the game
--   * a hook handler that does real work runs on the next tick, not inside the engine call that fired it
--   * every step writes its name to <mod>/step.txt before it runs and "idle" after, so a freeze names its culprit
--   * all kit mods together spend at most LIMITS.budgetMs of one frame on steps; the rest wait for the next tick
--   * a hook is registered only when its function is known to be loaded: asking for a missing one is an unsafe lookup
local Kit = {
    VERSION = 210,             -- compare with opts.needs; 210 = 2.1.0
    VERSION_TEXT = "2.1.0",
    LIMITS = {
        errors = 10,           -- errors before a step or hook is switched off
        slowMs = 40,           -- a run longer than this counts as slow
        slowRuns = 8,          -- slow runs in a row before the step is switched off
        instructions = 5e6,    -- Lua instructions in one run before it counts as an endless loop
        budgetMs = 6,          -- step time per frame for all kit mods together; steps over it move to the next tick
        queue = 256,           -- deferred hook calls kept per mod; older ones are dropped
        hookTries = 3,         -- failed registrations of a hook whose class is loaded before it is given up
        hookProbe = 15,        -- seconds before a Blueprint class that never announced itself is looked up; doubles up to 300
        netBytes = 16e6,       -- message text one mod may send to guests per session; each new text stays in memory
    },
}

-- a chunk is "ours" when it comes from shared/MiseryKit.lua or shared/MiseryKit/*.lua. The loop guard never fires
-- inside kit code, so the bookkeeping after a step always runs.
local function IsKit(src)
    return type(src) == "string" and (src:find("shared[/\\]MiseryKit[/\\%.]") ~= nil or src:find("^@MiseryKit[/\\%.]") ~= nil)
end
Kit.IsKitSource = IsKit

-- true for a live engine object, false for everything else. A hook parameter that was not unwrapped with :get()
-- raises when it is indexed, so the question is asked under pcall and such a parameter is simply "not an object".
local function Valid(o)
    local f = o.IsValid
    return f ~= nil and f(o)
end
function Kit.V(o)
    local t = type(o)
    if t ~= "userdata" and t ~= "table" then return false end
    local ok, v = pcall(Valid, o)
    return ok and v and true or false
end
local V = Kit.V

local function Shared(key)
    local ok, v = pcall(function() return ModRef:GetSharedVariable(key) end)
    if ok then return v end
end
local function SetShared(key, v) pcall(function() ModRef:SetSharedVariable(key, v) end) end
Kit.Shared, Kit.SetShared = Shared, SetShared

local function Print(s) (rawget(_G, "MISERY_QuietPrint") or print)(s .. "\n") end
Kit.Print = Print

-- Where the Mods folder is. The game normally starts in its Win64 folder and "ue4ss/Mods" is right; when that is not
-- so (started from elsewhere) the folder this very file was loaded from is used, if Lua can open it. Returns the
-- folder and false when neither works, so the caller can say so instead of silently losing settings and data.
function Kit.ResolveMods(src, readable)
    local probe, rel = "/shared/MiseryKit/core.lua", "ue4ss/Mods"
    if readable(rel .. probe) then return rel, true end
    local abs = type(src) == "string" and src:gsub("\\", "/"):match("^@(.+)/shared/MiseryKit/core%.lua$")
    if abs and readable(abs .. probe) then return abs, true end
    return rel, false
end
Kit.ModsDir, Kit.ModsDirFound = Kit.ResolveMods(debug.getinfo(1, "S").source, function(p)
    local f = io.open(p, "r")
    if f then f:close() end
    return f ~= nil
end)

-- Time the kit mods already spent in this frame. All mods' timers run one after another inside one frame, so the
-- budget has to be one for all of them: two shared numbers, the frame and the milliseconds used in it. The frame is
-- the engine's frame counter; without it, ticks less than a millisecond apart count as one frame.
local FRAME, USED = "MiseryKit/frame", "MiseryKit/frameMs"
local function FrameUsed(now)
    local id
    pcall(function() id = Kit.KSL():GetFrameCount() end)
    if type(id) ~= "number" then id = nil end
    local stamp, used = Shared(FRAME), Shared(USED)
    local same
    if id then same = stamp == id
    else same = type(stamp) == "number" and now >= stamp and now - stamp < 0.001 end
    return id, same and type(used) == "number" and used or 0
end

local Mod = {}
Mod.__index = Mod
Kit.ModClass = Mod

-- a mod that cannot start (kit too old): every method does nothing and returns the stand-in again, so chained calls
-- (M:Every(...):Off(), M:Data("x"):Get("k", 0)) still work; Get gives back its default
local function Dummy(name)
    local d
    d = setmetatable({ name = name, title = name, Dir = Kit.ModsDir .. "/" .. name, Log = function() end, Debug = function() end,
        Get = function(_, _, default) return default end, Keys = function() return {} end },
        { __index = function() return function() return d end end })
    d.Settings = d
    return d
end

local function Here()
    local src = debug.getinfo(3, "S")
    return src and src.source or "?"
end

-- every mod made in this Lua state, and one unload handler for all of them: UE4SS calls ModRef.OnUnload right before
-- it restarts or removes the mod. It takes the timers and hooks away itself; what is ours to do is stop the tick, let
-- the mod clean up what it put into the game (M:OnUnload) and save its data.
local mods = {}
Kit.Mods = mods
local function WatchUnload()
    if Kit.unloadSet then return end
    Kit.unloadSet = true
    local prev
    pcall(function() prev = ModRef.OnUnload end)
    pcall(function()
        ModRef.OnUnload = function()
            for _, m in ipairs(mods) do pcall(m.Stop, m, true) end
            if type(prev) == "function" then pcall(prev) end
        end
    end)
end

-- Kit.Mod(name, opts) -> mod
--   opts.title, opts.description, opts.version, opts.author  shown in the in-game menu and the launcher
--   opts.config    table of defaults; settings write the live values into it
--   opts.settings  what the menu shows (see docs/settings.md)
--   opts.needs     lowest kit version this mod works with (200 = 2.0.0)
--   opts.tickMs    how often the scheduler runs (50 ms)
--   opts.debug     print M.Debug lines
function Kit.Mod(name, opts)
    opts = opts or {}
    assert(type(name) == "string" and name:match("^[%w_%-]+$"), "Kit.Mod: name must be the mod's folder name")
    if opts.needs and Kit.VERSION < opts.needs then
        Print(string.format("[%s] needs MiseryKit %d.%d or newer, this game has %s. Update MiseryKit; the mod stays off.",
            name, opts.needs // 100, opts.needs % 100 // 10, Kit.VERSION_TEXT))
        return Dummy(name)
    end
    local self = setmetatable({
        name = name, title = Kit.Config and Kit.Config.Plain(opts.title) or opts.title or name, opts = opts,
        Dir = Kit.ModsDir .. "/" .. name,
        steps = {}, hooks = {}, queue = {}, worldFns = {}, playerFns = {}, settingFns = {}, unloadFns = {},
        depth = 0, first = 1, classSeen = {}, classWait = {},
    }, Mod)
    self.Log = function(s) Print("[" .. name .. "] " .. tostring(s)) end
    self.Debug = function(s) if self.debug then self.Log(s) end end
    self.debug = opts.debug == true

    -- two folders with the same mod name (an old copy left next to a Workshop one) both run and fight
    local key, me = "MiseryKit/mod/" .. name, Here()
    local other = Shared(key)
    if type(other) == "string" and other ~= me then
        self.Log("WARNING: another copy of this mod is running from " .. other .. "; remove one of them")
    end
    SetShared(key, me)

    self.Settings = { Poll = function() end }
    if opts.config then
        local ok, s = pcall(Kit.Config.New, {
            dir = self.Dir, title = opts.title or name, config = opts.config, settings = opts.settings or {},
            description = opts.description, version = opts.version, author = opts.author,
            onChange = function(k, new, old) self:Changed(k, new, old) end,
        })
        if ok and type(s) == "table" then self.Settings = s
        else self.Log("settings off (" .. tostring(s) .. "), defaults used") end
    end

    local f = io.open(self.Dir .. "/step.txt", "w")
    if f then f:setvbuf("no")                                -- unbuffered: each mark is one small write
    else self.Log("cannot write into " .. self.Dir .. " (is the mod's folder named '" .. name
        .. "', was the game started from its Win64 folder?): no freeze marker, settings and data may not load") end
    self.stepFile = f
    mods[#mods + 1] = self
    WatchUnload()
    -- what the callback returns means nothing to UE4SS: the loop runs until its handle is cancelled (M:Stop)
    self.loop = LoopInGameThreadWithDelay(opts.tickMs or 50, function()
        if self.stopped then return end
        local ok, err = pcall(self.Tick, self)
        if not ok then
            self.tickErrors = (self.tickErrors or 0) + 1
            if self.tickErrors <= 3 then self.Log("tick error: " .. tostring(err)) end
        end
    end)
    return self
end

-- M:OnUnload(fn): fn runs once when the mod is stopped, restarted or removed. Take out what the mod put into the
-- game (widgets, spawned actors, changed console variables); timers, hooks and keys go away by themselves.
function Mod:OnUnload(fn) self.unloadFns[#self.unloadFns + 1] = fn end

-- M:Stop(): stop the mod for good: no more ticks, hooks and keys do nothing, M:OnUnload handlers run, data is saved.
-- unloading = true when UE4SS is taking the mod down and removes the hooks itself.
function Mod:Stop(unloading)
    if self.stopped then return end
    self.stopped = true
    local cancel = rawget(_G, "CancelDelayedAction")
    if cancel and self.loop ~= nil then pcall(cancel, self.loop) end
    local unhook = rawget(_G, "UnregisterHook")
    for _, h in ipairs(self.hooks) do
        if h.bound and h.ids and unhook and not unloading then pcall(unhook, h.path, h.ids[1], h.ids[2]) end
        h.bound, h.dead = false, true
    end
    for _, fn in ipairs(self.unloadFns) do
        local ok, err = self:Run("unload", fn)
        if not ok then self.Log("unload handler error: " .. tostring(err)) end
    end
    for _, st in pairs(self.stores or {}) do pcall(st.Save, st) end
    self:Mark("stopped")
    if self.stepFile then pcall(self.stepFile.close, self.stepFile); self.stepFile = nil end
end

-- step.txt holds what the mod is running right now, or "idle". One mark is one unbuffered write of one line
-- (about 4 microseconds measured). The name is always on disk before the code runs. Inside the scheduler the "idle"
-- is written once, when the tick is over, not after each step.
function Mod:Mark(s)
    local f = self.stepFile
    if not f or s == self.marked then return end
    self.marked = s
    pcall(f.seek, f, "set")
    pcall(f.write, f, string.format("%-48s %12.3f\n", s, os.clock()))
end

-- run fn guarded; returns ok, err, ms, runaway. A hook can fire inside a step (engine call -> Blueprint -> our hook):
-- only the outermost Run arms the loop guard, and the outer step's name goes back into step.txt afterwards.
function Mod:Run(label, fn, ...)
    self.depth = self.depth + 1
    local outer = self.label
    self.label = label
    self:Mark(label)
    if self.depth == 1 then
        self.runaway = false
        local limit = Kit.LIMITS.instructions
        local function Stop()
            if IsKit(debug.getinfo(2, "S").source) then return end
            error("runaway: more than " .. math.floor(limit) .. " Lua instructions", 2)
        end
        debug.sethook(function()
            if IsKit(debug.getinfo(2, "S").source) then return end
            -- from now on fail at every instruction, so a pcall inside the loop cannot swallow it and keep spinning
            if not self.runaway then self.runaway = true; debug.sethook(Stop, "", 1) end
            Stop()
        end, "", limit)
    end
    local t0 = os.clock()
    local ok, err = pcall(fn, ...)
    local ms = (os.clock() - t0) * 1000
    self.depth = self.depth - 1
    self.label = outer
    if self.depth > 0 then self:Mark(outer)
    else
        debug.sethook()
        if not self.inTick then self:Mark("idle") end        -- in a tick the next step or the tick's end overwrites it
    end
    return ok, err, ms, self.depth == 0 and self.runaway
end

local function Judge(self, s, ok, err, ms, runaway)
    if runaway then                                          -- even if an inner pcall swallowed the error
        s.off = true
        self.Log(s.name .. " switched off: endless loop (" .. tostring(err) .. ")")
    elseif not ok then
        s.errors = s.errors + 1
        if s.errors <= 3 then self.Log(s.name .. " error: " .. tostring(err)) end
        if s.errors >= Kit.LIMITS.errors then
            s.off = true
            self.Log(s.name .. " switched off after " .. s.errors .. " errors; the rest of the mod keeps running")
        end
    elseif ms > Kit.LIMITS.slowMs then
        s.slow = s.slow + 1
        if not s.slowTold then                               -- the first time, so a stutter has a name in the log
            s.slowTold = true
            self.Log(string.format("%s took %.0f ms (more than %d ms is a visible hitch)", s.name, ms, Kit.LIMITS.slowMs))
        end
        if s.slow >= Kit.LIMITS.slowRuns then
            s.off = true
            self.Log(string.format("%s switched off: %d runs in a row over %d ms (last %.0f ms)", s.name, s.slow, Kit.LIMITS.slowMs, ms))
        end
    else
        s.slow = 0
    end
end
Kit.Judge = Judge

-- M:Every(seconds, name, fn(now)) -> step. step:Off() / step:On() pause and resume it.
local Step = {}
Step.__index = Step
function Step:Off() self.paused = true end
function Step:On() self.paused = false; self.off = false; self.errors = 0; self.slow = 0 end
function Mod:Every(seconds, name, fn)
    if type(name) == "function" and fn == nil then name, fn = "step " .. (#self.steps + 1), name end
    if type(seconds) ~= "number" or type(fn) ~= "function" then
        error("Every/After(seconds, name, fn): got " .. type(seconds) .. ", " .. type(name) .. ", " .. type(fn), 3)
    end
    name = tostring(name)
    local s = setmetatable({ name = name, every = seconds, fn = fn, at = 0, errors = 0, slow = 0, off = false }, Step)
    self.steps[#self.steps + 1] = s
    return s
end
-- M:After(seconds, name, fn(now)): run once
function Mod:After(seconds, name, fn)
    local s = self:Every(0, name, fn)
    s.at, s.once = os.clock() + seconds, true
    return s
end

function Mod:OnWorld(fn) self.worldFns[#self.worldFns + 1] = fn end
function Mod:OnPlayer(fn) self.playerFns[#self.playerFns + 1] = fn end
function Mod:OnSettings(fn) self.settingFns[#self.settingFns + 1] = fn end
function Mod:Changed(k, new, old)
    for _, fn in ipairs(self.settingFns) do
        local ok, err = self:Run("settings", fn, k, new, old)
        if not ok then self.Log("settings handler error: " .. tostring(err)) end
    end
end

-- M:Hook(path, fn(ctx, ...)): fn runs INSIDE the engine call. Keep it tiny: read params, return.
-- M:OnHook(path, capture, handler): capture(ctx, ...) runs inside the call and returns plain values (numbers,
-- strings, paths); handler(...) gets them on the next tick, outside the call. Loading assets, spawning or tracing in
-- the hook itself froze the game once; OnHook makes the safe way the short way.
--
-- When fn runs is decided by the kind of function, not by us:
--   * a Blueprint function (any path that does not start with /Script/): always AFTER the function has run
--   * a native function (/Script/...): BEFORE it, and a ctx/param :set() changes what it receives;
--     opts.post = true runs fn after it instead
-- opts.post on a Blueprint function changes nothing: fn runs after either way.
function Mod:Hook(path, fn, opts)
    local native = path:sub(1, 8) == "/Script/"
    local h = { path = path, fn = fn, post = opts and opts.post, native = native, class = not native and path:match("^(.-):") or nil,
        bound = false, errors = 0, tries = 0 }
    self.hooks[#self.hooks + 1] = h
    self.hookAt = nil                                        -- look at it on the next tick
    return h
end
function Mod:OnHook(path, capture, handler)
    local mod = self
    local label = "hook " .. (path:match(":(.+)$") or path)
    return self:Hook(path, function(ctx, ...)
        local args = capture and table.pack(capture(ctx, ...)) or { n = 0 }
        if capture and args[1] == nil and args.n <= 1 then return end   -- capture said "not interesting"
        local q = mod.queue
        if #q >= Kit.LIMITS.queue then
            table.remove(q, 1)
            if not mod.queueTold then
                mod.queueTold = true
                mod.Log(label .. ": more than " .. Kit.LIMITS.queue .. " calls waiting, the oldest are dropped")
            end
        end
        q[#q + 1] = { label = label, fn = handler, args = args }
    end)
end

-- RegisterHook looks the function up inside UE4SS, and a lookup that misses walks every object in memory with no
-- lock: the crash we have seven dumps of. So it is called only when the function's class is known to be loaded:
--   * native functions are always loaded
--   * a Blueprint class says so itself: NotifyOnNewObject fires when its first object appears (no lookup at all);
--     the hook goes on at the next tick, so calls made in that first object's first 50 ms are not seen
--   * a class that was loaded before we asked never announces itself: it is looked up through Kit.Find (which
--     remembers a miss). At once when the player is in a world (loading is over, the class is most likely there),
--     otherwise after LIMITS.hookProbe seconds; then at doubling intervals up to 5 minutes. For a class that is
--     in fact not loaded each of these is itself a miss: far fewer than before, not none
-- Where NotifyOnNewObject does not exist (a UE4SS older than the one this was written for) the hook is simply tried
-- every 2 s, as the kit did before.
local function Register(self, h, how, blind)
    local cb = function(ctx, ...)
        if self.stopped or h.errors >= Kit.LIMITS.errors then return end
        local ok, err = self:Run("hook " .. (h.path:match(":(.+)$") or h.path), h.fn, ctx, ...)
        if not ok then
            h.errors = h.errors + 1
            if h.errors <= 3 then self.Log("hook error: " .. tostring(err)) end
            if h.errors == Kit.LIMITS.errors then self.Log("hook " .. h.path .. " ignored from now on") end
        end
    end
    local ok, a, b
    if h.post and h.native then ok, a, b = pcall(RegisterHook, h.path, function() end, cb)
    else ok, a, b = pcall(RegisterHook, h.path, cb) end
    if ok then
        h.bound, h.ids = true, { a, b }
        self.Debug("hooked " .. h.path .. " (" .. how .. ")")
        return
    end
    if blind then return end
    h.tries = h.tries + 1
    if h.tries >= Kit.LIMITS.hookTries then
        h.dead = true
        self.Log("hook not set: " .. h.path .. " (its class is loaded, the function was not found: check the name)")
    end
end

local function BindHooks(self, now)
    local notify = rawget(_G, "NotifyOnNewObject")
    for _, h in ipairs(self.hooks) do
        if not h.bound and not h.dead then
            local class = h.class
            if not class then Register(self, h, "native")
            elseif self.classSeen[class] then Register(self, h, "class loaded")
            elseif not notify then Register(self, h, "tried", true)
            else
                if not self.classWait[class] then
                    self.classWait[class] = pcall(notify, class, function()
                        self.classSeen[class] = true         -- only a note: the hook is registered by the next tick
                        self.hookAt = nil
                        return true                          -- once is enough: the notifier is removed
                    end)
                end
                local waiting = self.classWait[class]
                if not h.probeAt then
                    h.probeIn = Kit.LIMITS.hookProbe
                    local inWorld = false
                    pcall(function() inWorld = Kit.Pawn() ~= nil end)
                    h.probeAt = (inWorld or not waiting) and now or now + h.probeIn
                end
                if now >= h.probeAt then
                    h.probeAt = now + h.probeIn
                    h.probeIn = math.min(h.probeIn * 2, 300)
                    local found = false
                    pcall(function() found = V(Kit.Find(class)) end)
                    if found then
                        self.classSeen[class] = true
                        Register(self, h, "class found by lookup")
                    end
                end
            end
        end
    end
end

local function Drain(self, t0, left)
    local q = self.queue
    if #q == 0 then return end
    self.queue = {}
    local budget = left / 2000                               -- half of what is left: steps keep the other half
    for i, c in ipairs(q) do
        if self.stopped or (i > 1 and os.clock() - t0 >= budget) then   -- out of time: the rest waits, in order
            for j = #q, i, -1 do table.insert(self.queue, 1, q[j]) end
            return
        end
        local ok, err = self:Run(c.label, c.fn, table.unpack(c.args, 1, c.args.n))
        if not ok then self.Log(c.label .. " error: " .. tostring(err)) end
    end
end

local function Watch(self)
    local got, wa = pcall(function() local w = Kit.World(); return V(w) and w:GetAddress() or nil end)
    if got and wa ~= self.world then
        self.world, self.pawn = wa, nil
        for _, fn in ipairs(self.worldFns) do
            local ok, err = self:Run("world change", fn)
            if not ok then self.Log("world change error: " .. tostring(err)) end
        end
    end
    if #self.playerFns == 0 then return end
    local pawn = Kit.Pawn()
    local pa = pawn and pawn:GetAddress() or nil
    if pa ~= self.pawn then
        self.pawn = pa
        if pawn then
            for _, fn in ipairs(self.playerFns) do
                local ok, err = self:Run("player", fn, pawn)
                if not ok then self.Log("player handler error: " .. tostring(err)) end
            end
        end
    end
end

-- One tick. The frame's budget is shared: what other kit mods used in this frame is taken off first. A mod that
-- finds the frame spent still handles one waiting hook call and one due step, so no mod starves behind a heavy one.
local function Work(self, t0, left)
    pcall(function() self.Settings:Poll() end)
    if not self.hookAt or t0 - self.hookAt > 2 then self.hookAt = t0; pcall(BindHooks, self, t0) end
    pcall(Watch, self)
    if self.input then pcall(self.input.Poll, self.input) end
    Drain(self, t0, left)
    if (self.spent or 0) > 32 then                           -- drop finished M:After steps now and then
        local keep = {}
        for _, s in ipairs(self.steps) do if not (s.once and s.at == math.huge) then keep[#keep + 1] = s end end
        self.steps, self.spent, self.first = keep, 0, 1
    end
    local n, budget, ran = #self.steps, left / 1000, 0
    if n == 0 then return end
    local start = self.first
    self.first = start % n + 1                              -- the step that waited longest goes first next time
    for i = 0, n - 1 do
        if self.stopped then return end                      -- a step called M:Stop
        local s = self.steps[(start + i - 1) % n + 1]
        local now = os.clock()
        if not s.off and not s.paused and now >= s.at + s.every then
            if ran > 0 and now - t0 >= budget then            -- over budget: this one waits and goes first next tick
                self.first = (start + i - 1) % n + 1
                return
            end
            ran = ran + 1
            s.at = s.once and math.huge or now
            if s.once then self.spent = (self.spent or 0) + 1 end
            Judge(self, s, self:Run(s.name, s.fn, now))
        end
    end
end

function Mod:Tick()
    local t0 = os.clock()
    local frame, used = FrameUsed(t0)
    self.inTick = true
    local ok, err = pcall(Work, self, t0, math.max(Kit.LIMITS.budgetMs - used, 0))
    self.inTick = false
    self:Mark("idle")
    local now = os.clock()
    SetShared(FRAME, frame or now)
    SetShared(USED, used + (now - t0) * 1000)
    if not ok then error(err, 0) end
end

return Kit
