--!nocheck
-- Signals, the task scheduler, typeof and output.

local native = native
local clock = native.clock
START_CLOCK = clock()

function now()
	return clock() - START_CLOCK
end

-------------------------------------------------------------------- output

local function joined(...)
	local n = select("#", ...)
	local parts = table.create(n)
	for i = 1, n do
		parts[i] = tostring((select(i, ...)))
	end
	return table.concat(parts, " ")
end

EXPORT.print = function(...) native.print(0, joined(...)) end
EXPORT.warn = function(...) native.print(1, joined(...)) end

function report(err, thread)
	local text = tostring(err)
	if thread then
		local trace = debug.traceback(thread)
		if trace and trace ~= "" then text = text .. "\nStack Begin\n" .. trace .. "\nStack End" end
	end
	native.print(2, text)
end

-------------------------------------------------------------------- typeof

local luau_typeof = typeof
TYPES = setmetatable({}, { __mode = "k" }) -- metatable -> Roblox type name

EXPORT.typeof = function(v)
	local t = type(v)
	if t == "vector" then return "Vector3" end
	if t == "table" or t == "userdata" then
		local mt = getmetatable(v)
		local name = mt ~= nil and TYPES[mt]
		if name then return name end
	end
	return luau_typeof(v)
end
rbx_typeof = EXPORT.typeof

-------------------------------------------------------------------- scheduler

local waiting = {} -- { thread, wake_time, start }
local deferred = {} -- { thread, args }
local resuming = 0

local function resume(thread, ...)
	if coroutine.status(thread) ~= "suspended" then return end
	resuming += 1
	local ok, err = coroutine.resume(thread, ...)
	resuming -= 1
	if not ok then report(err, thread) end
end
resume_thread = resume

local function spawn(fn, ...)
	local thread = type(fn) == "thread" and fn or coroutine.create(fn)
	resume(thread, ...)
	return thread
end
spawn_thread = spawn

local function defer(fn, ...)
	local thread = type(fn) == "thread" and fn or coroutine.create(fn)
	table.insert(deferred, { thread, table.pack(...) })
	return thread
end
defer_thread = defer

local function in_coroutine(what)
	if not coroutine.isyieldable() then
		error(what .. " can only be called from a script thread", 3)
	end
end

local function wait_seconds(t)
	in_coroutine("task.wait")
	t = tonumber(t) or 0
	local start = now()
	table.insert(waiting, { coroutine.running(), start + t, start })
	return coroutine.yield()
end

function flush_deferred()
	local passes = 0
	while #deferred > 0 do
		passes += 1
		if passes > 80 then
			report("Maximum re-entrancy depth (80) exceeded calling task.defer")
			table.clear(deferred)
			return
		end
		local batch = deferred
		deferred = {}
		for _, item in batch do
			resume(item[1], table.unpack(item[2], 1, item[2].n))
		end
	end
end

function resume_waiting()
	local t = now()
	local due = {}
	local i = 1
	while i <= #waiting do
		local w = waiting[i]
		if t >= w[2] then
			table.insert(due, w)
			waiting[i] = waiting[#waiting]
			waiting[#waiting] = nil
		else
			i += 1
		end
	end
	table.sort(due, function(a, b) return a[2] < b[2] end)
	for _, w in due do
		if w.callback then
			spawn(w.callback, table.unpack(w.args, 1, w.args.n))
		else
			resume(w[1], t - w[3], t)
		end
	end
	flush_deferred()
end

local function cancel(thread)
	for i = #waiting, 1, -1 do
		if waiting[i][1] == thread then table.remove(waiting, i) end
	end
	for i = #deferred, 1, -1 do
		if deferred[i][1] == thread then table.remove(deferred, i) end
	end
	if coroutine.status(thread) == "suspended" then coroutine.close(thread) end
end

local task = {
	wait = wait_seconds,
	spawn = spawn,
	defer = defer,
	delay = function(t, fn, ...)
		local thread = type(fn) == "thread" and fn or coroutine.create(fn)
		local start = now()
		table.insert(waiting, { thread, start + (tonumber(t) or 0), start, callback = thread, args = table.pack(...) })
		return thread
	end,
	cancel = cancel,
	synchronize = function() end,
	desynchronize = function() end,
}
EXPORT.task = task

EXPORT.wait = function(t)
	local elapsed = wait_seconds(math.max(tonumber(t) or 0.03, 0.03))
	return elapsed, now()
end
EXPORT.delay = task.delay
EXPORT.spawn = function(fn) return task.delay(0, fn) end
EXPORT.tick = function() return native.unix() end
EXPORT.time = function() return now() end
EXPORT.elapsedTime = function() return now() end
EXPORT.ElapsedTime = EXPORT.elapsedTime
EXPORT.version = function() return "0.660.0.0" end
-- settings().Rendering.QualityLevel (1..10): 3D render scale, MSAA, shadow atlas.
local rendering_state = { QualityLevel = 0 }
local function apply_quality(q)
	q = math.clamp(math.floor(q), 1, 10)
	local _, mobile = native.fps()
	local scale = q <= 1 and 0.7 or (q == 2 and 0.85 or 1)
	if mobile then scale = math.min(scale, q <= 3 and 0.6 or (q <= 6 and 0.72 or 0.85)) end
	native.render_quality(scale, q >= 9, q < 6 and 1024 or 2048, mobile)
end
local Rendering = setmetatable({}, {
	__index = function(_, k)
		if k == "FrameRate" then return (native.fps()) end
		return rendering_state[k]
	end,
	__newindex = function(_, k, v)
		if k == "QualityLevel" then
			local q = type(v) == "number" and v or (v and v.Value) or 0
			rendering_state.QualityLevel = q
			if q > 0 then apply_quality(q) end
		else
			rendering_state[k] = v
		end
	end,
})
local SETTINGS = { Rendering = Rendering }
EXPORT.settings = function() return SETTINGS end
EXPORT.UserSettings = function() return nil end
EXPORT.stats = function() return nil end
EXPORT.gcinfo = gcinfo

-------------------------------------------------------------------- signals

local Connection = {}
Connection.__index = Connection
TYPES[Connection] = "RBXScriptConnection"

function Connection:Disconnect()
	if not self.Connected then return end
	self.Connected = false
	local list = self._signal._connections
	local idx = table.find(list, self)
	if idx then table.remove(list, idx) end
	local on_change = self._signal._on_change
	if on_change then on_change(#list) end
end
Connection.disconnect = Connection.Disconnect
Connection.__tostring = function() return "Connection" end

local Signal = {}
Signal.__index = Signal
Signal.__tostring = function(self) return "Signal " .. (self._name or "Event") end
TYPES[Signal] = "RBXScriptSignal"

function new_signal(name, on_change)
	return setmetatable({ _connections = {}, _waiting = {}, _name = name, _on_change = on_change }, Signal)
end

function Signal:Connect(fn)
	if type(fn) ~= "function" then error("Attempt to connect failed: Passed value is not a function", 2) end
	local c = setmetatable({ Connected = true, _fn = fn, _signal = self }, Connection)
	table.insert(self._connections, c)
	if self._on_change then self._on_change(#self._connections) end
	return c
end
Signal.connect = Signal.Connect
Signal.ConnectParallel = Signal.Connect

function Signal:Once(fn)
	local c
	c = self:Connect(function(...)
		c:Disconnect()
		fn(...)
	end)
	return c
end

function Signal:Wait()
	in_coroutine("Signal:Wait")
	table.insert(self._waiting, coroutine.running())
	if self._on_change then self._on_change(#self._connections + 1) end
	return coroutine.yield()
end
Signal.wait = Signal.Wait

function Signal:Fire(...)
	if #self._connections > 0 then
		local list = table.clone(self._connections)
		for _, c in list do
			if c.Connected then spawn(c._fn, ...) end
		end
	end
	if #self._waiting > 0 then
		local waiters = self._waiting
		self._waiting = {}
		for _, thread in waiters do
			resume(thread, ...)
		end
		if self._on_change then self._on_change(#self._connections) end
	end
end

function Signal:HasConnections()
	return #self._connections > 0 or #self._waiting > 0
end

function Signal:DisconnectAll()
	for _, c in table.clone(self._connections) do
		c:Disconnect()
	end
	self._waiting = {}
end

-------------------------------------------------------------------- helpers

function deep_copy(v, seen)
	if type(v) ~= "table" or getmetatable(v) ~= nil then return v end
	seen = seen or {}
	if seen[v] then return seen[v] end
	local out = {}
	seen[v] = out
	for k, x in v do
		out[deep_copy(k, seen)] = deep_copy(x, seen)
	end
	return out
end

function clamp(x, a, b)
	return if x < a then a elseif x > b then b else x
end

function arg_error(n, fname, expected, got)
	error(string.format("invalid argument #%d to '%s' (%s expected, got %s)", n, fname, expected, rbx_typeof(got)), 3)
end
