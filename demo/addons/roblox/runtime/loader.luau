--!nocheck
-- Scripts, require, Rojo-style place loading, boot and the frame loop.

local native = native
local vec = vector.create
local DATA = DATA

RUNNING = false
local SHARED_G = {}
local SHARED = {}

-------------------------------------------------------------------- script classes

local function script_location_ok(inst, d)
	if not d.in_game or d.destroyed then return false end
	local cls = d.cls.name
	local function under(service)
		local s = SERVICES[service]
		return s and inst:IsDescendantOf(s)
	end
	if under("ServerStorage") or under("StarterPlayer") or under("StarterGui") or under("StarterPack") then return false end
	if cls == "LocalScript" then
		local lp = LOCAL_PLAYER
		if lp and inst:IsDescendantOf(lp) then return true end
		local ch = lp and DATA[lp].p.Character
		if ch and inst:IsDescendantOf(ch) then return true end
		return under("ReplicatedFirst")
	end
	local rc = d.p.RunContext
	-- a networked client runs no server code: the host does
	if native.net_mode() == "client" and rc ~= Enum.RunContext.Client then return false end
	if rc == Enum.RunContext.Server or rc == Enum.RunContext.Client then return true end
	-- Legacy server Scripts run in Workspace and ServerScriptService.
	return under("Workspace") or under("ServerScriptService")
end

local function script_env(inst)
	return setmetatable({ script = inst, _G = SHARED_G, shared = SHARED }, { __index = _G })
end

local function stop_script(inst, d)
	if d.connections then
		for _, c in d.connections do c:Disconnect() end
		d.connections = nil
	end
	if d.thread and coroutine.status(d.thread) == "suspended" then coroutine.close(d.thread) end
	d.thread = nil
	d.ran = false
end

local function start_script(inst, d)
	if d.ran or d.p.Disabled then return end
	d.ran = true
	local fn, err = native.load(d.p.Source or "", "=" .. inst:GetFullName(), script_env(inst))
	if not fn then
		report(err)
		return
	end
	d.thread = spawn_thread(fn)
end

local function consider(inst, d)
	if not RUNNING then return end
	if script_location_ok(inst, d) and not d.p.Disabled then
		if not d.ran then defer_thread(function() if not d.ran and script_location_ok(inst, d) and not d.p.Disabled then start_script(inst, d) end end) end
	elseif d.ran and (d.destroyed or not d.in_game) then
		stop_script(inst, d)
	end
end

defclass("LuaSourceContainer", "Instance", {
	abstract = true,
	props = {
		Source = { default = "", type = "string" },
		LinkedSource = { default = "", type = "string" },
		ScriptGuid = { default = "", type = "string" },
	},
})
defclass("BaseScript", "LuaSourceContainer", {
	abstract = true,
	props = {
		Disabled = { default = false, type = "bool", changed = function(self, d, v)
			if v then stop_script(self, d) else consider(self, d) end
		end },
		Enabled = { type = "bool", clone = false, get = function(_, d) return not d.p.Disabled end,
			set = function(self, _, v) self.Disabled = not v end },
		RunContext = { default = function() return Enum.RunContext.Legacy end, type = "Enum:RunContext" },
	},
	ancestry = function(self, d) consider(self, d) end,
	destroyed = function(self, d) stop_script(self, d) end,
})
defclass("Script", "BaseScript", {})
defclass("LocalScript", "Script", {})
defclass("ModuleScript", "LuaSourceContainer", {})
defclass("CoreScript", "BaseScript", { creatable = false })

-- Connections made from a script die with it, like on Roblox.
local Signal_mt = getmetatable(new_signal("x"))
local raw_connect = Signal_mt.Connect
local function owning_script(fn)
	local ok, env = pcall(getfenv, fn)
	if ok and type(env) == "table" then
		local s = rawget(env, "script")
		if s and DATA[s] then return s end
	end
	return nil
end
Signal_mt.Connect = function(self, fn)
	local c = raw_connect(self, fn)
	local s = type(fn) == "function" and owning_script(fn)
	if s then
		local d = DATA[s]
		d.connections = d.connections or {}
		table.insert(d.connections, c)
	end
	return c
end
Signal_mt.connect = Signal_mt.Connect
Signal_mt.ConnectParallel = Signal_mt.Connect

-------------------------------------------------------------------- require

local function require_module(module)
	if type(module) == "number" then
		error("require(" .. module .. "): loading modules by asset id is not supported offline", 2)
	end
	if not is_instance(module) or DATA[module].cls.name ~= "ModuleScript" then
		error("Attempted to call require with invalid argument(s).", 2)
	end
	local d = DATA[module]
	if d.native_module then return d.native_module end
	if d.loaded then return d.value end
	if d.failed then error("Requested module experienced an error while loading", 2) end
	if d.loading then
		if d.loading == coroutine.running() then error("Requested module was required recursively", 2) end
		while d.loading do task.wait() end
		if d.failed then error("Requested module experienced an error while loading", 2) end
		return d.value
	end
	d.loading = coroutine.running() or true
	local fn, err = native.load(d.p.Source or "", "=" .. module:GetFullName(), script_env(module))
	if not fn then
		d.loading = nil
		d.failed = err
		report(err)
		error("Requested module experienced an error while loading", 2)
	end
	local res = table.pack(pcall(fn))
	d.loading = nil
	if not res[1] then
		d.failed = res[2]
		report(res[2])
		error("Requested module experienced an error while loading", 2)
	end
	if res.n ~= 2 then
		d.failed = true
		error("Module code did not return exactly one value", 2)
	end
	d.loaded = true
	d.value = res[2]
	return d.value
end
EXPORT.require = require_module

EXPORT.loadstring = function() return nil, "loadstring() is not available" end
EXPORT.getfenv = getfenv
EXPORT.setfenv = setfenv

-------------------------------------------------------------------- the DataModel

game = new_instance("DataModel")
DATA[game].p.Name = "Game"
local function gs(name) return game:GetService(name) end
game_service = gs

WORKSPACE = gs("Workspace")
local terrain = new_instance("Terrain")
DATA[terrain].p.Name = "Terrain"
set_parent(terrain, DATA[terrain], WORKSPACE)
DATA[terrain].locked = true
DATA[WORKSPACE].terrain = terrain
CAMERA = new_instance("Camera")
DATA[CAMERA].p.Name = "Camera"
DATA[CAMERA].p.CameraType = Enum.CameraType.Custom
set_parent(CAMERA, DATA[CAMERA], WORKSPACE)
DATA[WORKSPACE].p.CurrentCamera = CAMERA

PLAYERS = gs("Players")
for _, n in { "Lighting", "ReplicatedFirst", "ReplicatedStorage", "ServerScriptService", "ServerStorage",
	"StarterGui", "StarterPack", "StarterPlayer", "Teams", "SoundService", "Chat", "RunService", "UserInputService",
	"ContextActionService", "TweenService", "Debris", "CollectionService", "HttpService", "PhysicsService",
	"ProximityPromptService", "LocalizationService", "TextChatService", "MaterialService" } do
	gs(n)
end
STARTER_PLAYER = SERVICES.StarterPlayer
STARTER_GUI = SERVICES.StarterGui
STARTER_PACK = SERVICES.StarterPack
for _, n in { "StarterPlayerScripts", "StarterCharacterScripts" } do
	local c = new_instance(n)
	DATA[c].p.Name = n
	set_parent(c, DATA[c], STARTER_PLAYER)
end

-- The local player exists from the start; it joins once server scripts ran.
LOCAL_PLAYER = new_instance("Player")
do
	local pd = DATA[LOCAL_PLAYER]
	pd.p.Name = "Player1"
	pd.p.DisplayName = "Player1"
	local function child(cls, name)
		local c = new_instance(cls)
		DATA[c].p.Name = name
		set_parent(c, DATA[c], LOCAL_PLAYER)
		return c
	end
	pd.backpack = child("Backpack", "Backpack")
	pd.gui = child("PlayerGui", "PlayerGui")
	pd.scripts = child("PlayerScripts", "PlayerScripts")
	local pm = new_instance("ModuleScript")
	DATA[pm].p.Name = "PlayerModule"
	DATA[pm].native_module = {
		GetControls = function() return CONTROLS end,
		GetCameras = function() return CAMERAS end,
	}
	set_parent(pm, DATA[pm], pd.scripts)
end
LOCAL_MOUSE = new_instance("PlayerMouse")
DATA[LOCAL_MOUSE].p.Name = "Instance"

native.set_gravity(196.2)
apply_lighting(DATA[SERVICES.Lighting])

EXPORT.game = game
EXPORT.Game = game
EXPORT.workspace = WORKSPACE
EXPORT.Workspace = WORKSPACE
EXPORT.shared = SHARED

-------------------------------------------------------------------- property decoding (Rojo)

local function decode_value(inst, prop, raw)
	local d = DATA[inst]
	local spec = d.cls.props[prop]
	local t = spec and spec.type
	if type(raw) == "table" and not raw[1] then
		local k, v = next(raw)
		if type(k) == "string" and next(raw, k) == nil and k:match("^%u") then
			-- Explicit form, e.g. { "Vector3": [1, 2, 3] }.
			local explicit = { Vector3 = "Vector3", Vector2 = "Vector2", Color3 = "Color3", Color3uint8 = "Color3uint8",
				CFrame = "CFrame", UDim2 = "UDim2", UDim = "UDim", BrickColor = "BrickColor", NumberRange = "NumberRange", Enum = "Enum" }
			if explicit[k] then t, raw = explicit[k], v
			elseif k == "String" or k == "Bool" or k == "Float32" or k == "Float64" or k == "Int32" or k == "Int64" or k == "Content" then return v end
		end
	end
	if t == "Vector3" then return vec(raw[1], raw[2], raw[3]) end
	if t == "Vector2" then return Vector2.new(raw[1], raw[2]) end
	if t == "Color3" then return Color3.new(raw[1], raw[2], raw[3]) end
	if t == "Color3uint8" then return Color3.fromRGB(raw[1], raw[2], raw[3]) end
	if t == "UDim" then return EXPORT.UDim.new(raw[1], raw[2]) end
	if t == "UDim2" then return EXPORT.UDim2.new(raw[1][1], raw[1][2], raw[2][1], raw[2][2]) end
	if t == "NumberRange" then return EXPORT.NumberRange.new(raw[1], raw[2]) end
	if t == "BrickColor" then return BrickColor.new(raw) end
	if t == "CFrame" then
		if raw.position then
			local p, o = raw.position, raw.orientation or { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
			return CFrame.new(p[1], p[2], p[3], o[1][1], o[1][2], o[1][3], o[2][1], o[2][2], o[2][3], o[3][1], o[3][2], o[3][3])
		end
		return CFrame.new(table.unpack(raw))
	end
	if t and t:sub(1, 5) == "Enum:" then return coerce_enum(t:sub(6), raw) end
	return raw
end

local function apply_properties(inst, props)
	for k, raw in props or {} do
		local ok, err = pcall(function() inst[k] = decode_value(inst, k, raw) end)
		if not ok then EXPORT.warn("Could not set " .. tostring(k) .. " on " .. inst:GetFullName() .. ": " .. tostring(err)) end
	end
end

local function apply_attributes(inst, attrs, tags)
	for k, v in attrs or {} do pcall(function() inst:SetAttribute(k, v) end) end
	for _, t in tags or {} do tag_add(inst, t) end
end

local function from_model_json(t)
	local cls = t.ClassName or t.className or "Folder"
	local ok, inst = pcall(new_instance, cls)
	if not ok or not CLASSES[cls] then
		EXPORT.warn("Unknown class " .. tostring(cls) .. " in model file; using Folder")
		inst = new_instance("Folder")
	end
	if t.Name or t.name then DATA[inst].p.Name = t.Name or t.name end
	apply_properties(inst, t.Properties or t.properties)
	apply_attributes(inst, t.Attributes or t.attributes, t.Tags or t.tags)
	for _, c in t.Children or t.children or {} do
		local child = from_model_json(c)
		child.Parent = inst
	end
	return inst
end

local function strip(name, suffixes)
	for _, s in suffixes do
		if name:sub(-#s) == s then return name:sub(1, -#s - 1), s end
	end
	return nil
end

local SCRIPT_SUFFIXES = { ".server.luau", ".server.lua", ".client.luau", ".client.lua", ".legacy.luau", ".legacy.lua", ".luau", ".lua" }

local function script_class(suffix)
	if suffix:find("server") or suffix:find("legacy") then return "Script" end
	if suffix:find("client") then return "LocalScript" end
	return "ModuleScript"
end

local load_path

local function read_json(path)
	local raw = native.fs_read(path)
	if not raw then return nil end
	local ok, t = pcall(native.json_decode, raw)
	if not ok then EXPORT.warn("Bad JSON in " .. path .. ": " .. tostring(t)) return nil end
	return t
end

local function load_dir_children(dir, inst, skip)
	for _, entry in native.fs_list(dir) do
		local n = entry.name
		if not skip[n] and not n:match("%.meta%.json$") and n:sub(1, 1) ~= "." then
			local child = load_path(dir .. "/" .. n, n, entry.dir)
			if child then child.Parent = inst end
		end
	end
end

load_path = function(path, filename, is_dir)
	local inst
	if is_dir then
		local skip = {}
		for _, s in SCRIPT_SUFFIXES do
			local init = "init" .. s
			if not inst and native.fs_exists(path .. "/" .. init) then
				inst = new_instance(script_class(s))
				DATA[inst].p.Source = native.fs_read(path .. "/" .. init)
				skip[init] = true
			end
		end
		local meta = read_json(path .. "/init.meta.json")
		if not inst then
			local cls = meta and meta.className or "Folder"
			inst = new_instance(CLASSES[cls] and cls or "Folder")
		end
		DATA[inst].p.Name = filename
		if meta then
			apply_properties(inst, meta.properties)
			apply_attributes(inst, meta.attributes, meta.tags)
		end
		load_dir_children(path, inst, skip)
		return inst
	end
	local base, suffix = strip(filename, SCRIPT_SUFFIXES)
	if base then
		inst = new_instance(script_class(suffix))
		DATA[inst].p.Source = native.fs_read(path)
	else
		base = strip(filename, { ".model.json" })
		if base then
			local t = read_json(path)
			if not t then return nil end
			inst = from_model_json(t)
		else
			base = strip(filename, { ".json" })
			if base then
				inst = new_instance("ModuleScript")
				DATA[inst].p.Source = "return game:GetService(\"HttpService\"):JSONDecode([==[" .. (native.fs_read(path) or "null") .. "]==])"
			else
				base = strip(filename, { ".txt" })
				if base then
					inst = new_instance("StringValue")
					DATA[inst].p.Value = native.fs_read(path) or ""
				else
					if filename:match("%.rbxmx?$") then
						EXPORT.warn("Skipping " .. filename .. ": binary/XML Roblox models are not supported yet; export them with Rojo's .model.json")
					end
					return nil
				end
			end
		end
	end
	DATA[inst].p.Name = base
	local meta = read_json(path:gsub("%.[%w%.]+$", "") .. ".meta.json")
	if meta then
		apply_properties(inst, meta.properties)
		apply_attributes(inst, meta.attributes, meta.tags)
	end
	return inst
end

local function container_for(parent, name)
	local pd = DATA[parent]
	if pd.cls.name == "DataModel" then
		local ok, s = pcall(gs, name)
		if ok then return s end
	end
	local existing = find_child_named(pd, name)
	if existing and (DATA[existing].locked or DATA[existing].cls.name == "StarterPlayerScripts" or DATA[existing].cls.name == "StarterCharacterScripts") then
		return existing
	end
	return nil
end

local function load_project_node(node, inst, root)
	if node["$properties"] then apply_properties(inst, node["$properties"]) end
	if node["$attributes"] then apply_attributes(inst, node["$attributes"]) end
	local p = node["$path"]
	if p then
		local full = root .. "/" .. p
		if native.fs_exists(full .. "/") or #native.fs_list(full) > 0 then
			load_dir_children(full, inst, {})
		end
	end
	for name, child in node do
		if name:sub(1, 1) ~= "$" and type(child) == "table" then
			local target = container_for(inst, name)
			if not target then
				local cp = child["$path"]
				if cp and not child["$className"] then
					local full = root .. "/" .. cp
					local filename = cp:match("[^/]+$")
					local is_dir = #native.fs_list(full) > 0
					target = load_path(full, filename, is_dir)
					if target then DATA[target].p.Name = name end
					local stripped = table.clone(child)
					stripped["$path"] = nil
					if target then
						load_project_node(stripped, target, root)
						target.Parent = inst
					end
					target = nil
				else
					local cls = child["$className"] or "Folder"
					target = new_instance(CLASSES[cls] and cls or "Folder")
					DATA[target].p.Name = name
					load_project_node(child, target, root)
					target.Parent = inst
					target = nil
				end
			else
				load_project_node(child, target, root)
			end
		end
	end
end

local function load_place(path)
	if not native.fs_exists(path) and #native.fs_list(path) == 0 then
		EXPORT.warn("Place folder " .. path .. " not found; starting an empty place")
		return
	end
	local project = read_json(path .. "/default.project.json")
	if project and project.tree then
		load_project_node(project.tree, game, path)
		return
	end
	-- Plain layout: each top-level folder is a service.
	for _, entry in native.fs_list(path) do
		if entry.dir then
			local service = container_for(game, entry.name)
			if service then
				local sub = path .. "/" .. entry.name
				for _, e in native.fs_list(sub) do
					local container = container_for(service, e.name)
					if container and e.dir then
						load_dir_children(sub .. "/" .. e.name, container, {})
					elseif not e.name:match("%.meta%.json$") then
						local child = load_path(sub .. "/" .. e.name, e.name, e.dir)
						if child then child.Parent = service end
					end
				end
				local meta = read_json(sub .. "/init.meta.json")
				if meta then apply_properties(service, meta.properties) end
			else
				EXPORT.warn("Unknown service folder '" .. entry.name .. "' in place")
			end
		end
	end
end

-------------------------------------------------------------------- boot

local function copy_into(from, to)
	for _, c in DATA[from].children do
		local copy = clone_instance(c)
		if copy then copy.Parent = to end
	end
end

local function start_all()
	RUNNING = true
	local function visit(inst)
		local d = DATA[inst]
		if class_is_a(d.cls, "BaseScript") then consider(inst, d) end
		for _, c in d.children do visit(c) end
	end
	visit(SERVICES.ReplicatedFirst)
	for _, c in DATA[game].children do
		if c ~= SERVICES.ReplicatedFirst then visit(c) end
	end
	flush_deferred()
end

local function join()
	local pd = DATA[LOCAL_PLAYER]
	table.insert(PLAYERS_LIST, LOCAL_PLAYER)
	set_parent(LOCAL_PLAYER, pd, PLAYERS)
	fire_event(DATA[PLAYERS], "PlayerAdded", LOCAL_PLAYER)
	local sps = find_child_named(DATA[STARTER_PLAYER], "StarterPlayerScripts")
	if sps then copy_into(sps, pd.scripts) end
	if not pd.gui_loaded then
		copy_into(STARTER_GUI, pd.gui)
		pd.gui_loaded = true
	end
	if DATA[PLAYERS].p.CharacterAutoLoads then
		local model = load_character(LOCAL_PLAYER)
		reset_camera_behind(model)
	end
	fire_event(DATA[game], "Loaded")
end

function __boot(place)
	load_place(place)
	start_all()
	spawn_thread(join)
	flush_deferred()
end
EXPORT.__boot = __boot

-------------------------------------------------------------------- frame loop

local function run_service() return DATA[SERVICES.RunService] end

local function dispatch_touches()
	local t = native.poll_touches()
	for i = 1, #t, 3 do
		local a, b, began = BODY_PART[t[i]], BODY_PART[t[i + 1]], t[i + 2] == 1
		if a and b then
			local ad, bd = DATA[a], DATA[b]
			if not ad.destroyed and not bd.destroyed and ad.p.CanTouch and bd.p.CanTouch
				and (ad.root or a) ~= (bd.root or b) and not (ad.p.Anchored and bd.p.Anchored) then
				fire_event(ad, began and "Touched" or "TouchEnded", b)
				if began then
					local hum = humanoid_of_part(a)
					if hum then fire_event(DATA[hum], "Touched", b, a) end
				end
			end
		end
	end
end

local function cleanup_fallen()
	local limit = DATA[WORKSPACE].p.FallenPartsDestroyHeight
	for p in table.clone(WORLD_PARTS) do
		local d = DATA[p]
		if d and not d.destroyed and not d.root and not d.p.Anchored then
			local c = part_cframe(p, d)
			if c[2] < limit then
				local hum = humanoid_of_part(p)
				if hum and DATA[hum].parent then
					hum.Health = 0
					local model = DATA[hum].parent
					task.defer(function() if not DATA[model].destroyed then destroy_instance(model) end end)
				else
					destroy_instance(p)
				end
			end
		end
	end
end

local physics_frames = 0
function __physics_step(dt)
	ensure_assemblies()
	dispatch_touches()
	local rs = run_service()
	fire_event(rs, "Stepped", now(), dt)
	fire_event(rs, "PreSimulation", dt)
	step_humanoids(dt)
	step_movers(dt)
	step_tweens(dt)
	physics_frames += 1
	if physics_frames % 15 == 0 then cleanup_fallen() end
	fire_event(rs, "PostSimulation", dt)
	fire_event(rs, "Heartbeat", dt)
	resume_waiting()
	flush_deferred()
end
EXPORT.__physics_step = __physics_step

function __render_step(dt)
	step_client(dt)
	local rs = run_service()
	local camera_done = false
	for _, b in table.clone(rs.bound) do
		if not camera_done and b.priority > Enum.RenderPriority.Camera.Value then
			step_camera()
			camera_done = true
		end
		local ok, err = pcall(b.fn, dt)
		if not ok then report(err) end
	end
	if not camera_done then step_camera() end
	fire_event(rs, "PreRender", dt)
	fire_event(rs, "RenderStepped", dt)
	step_gui()
	flush_deferred()
end
EXPORT.__render_step = __render_step
