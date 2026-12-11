--!nocheck
-- DataModel, Workspace and the server-side services.

local native = native
local vec = vector.create
local vmag = vector.magnitude
local DATA = DATA
local ZERO = vec(0, 0, 0)

local function service(name, def)
	def = def or {}
	def.service = true
	return defclass(name, def.super or "Instance", def)
end

local function any(default) return { default = default, type = "any" } end

-- Data-only classes accept any property, so scripts that configure visuals
-- we do not render keep running.
function loose_class(name, super, props, extra)
	local def = extra or {}
	def.loose = true
	def.props = props or {}
	for k, v in def.props do
		if type(v) ~= "table" or getmetatable(v) ~= nil then def.props[k] = any(v) end
	end
	return defclass(name, super or "Instance", def)
end

-------------------------------------------------------------------- CollectionService

local TAGGED = {} -- tag -> { instance = true }
local tag_added, tag_removed = {}, {}
local function tag_signal(map, tag)
	map[tag] = map[tag] or new_signal(tag)
	return map[tag]
end
function tag_add(inst, tag)
	local d = DATA[inst]
	if d.tags[tag] then return end
	d.tags[tag] = true
	TAGGED[tag] = TAGGED[tag] or {}
	TAGGED[tag][inst] = true
	if tag_added[tag] and d.in_game then tag_added[tag]:Fire(inst) end
end
function tag_remove(inst, tag)
	local d = DATA[inst]
	if not d.tags[tag] then return end
	d.tags[tag] = nil
	if TAGGED[tag] then TAGGED[tag][inst] = nil end
	if tag_removed[tag] then tag_removed[tag]:Fire(inst) end
end

service("CollectionService", {
	events = { "TagAdded", "TagRemoved", "ItemAdded", "ItemRemoved" },
	methods = {
		AddTag = function(_, inst, tag) tag_add(inst, tag) end,
		RemoveTag = function(_, inst, tag) tag_remove(inst, tag) end,
		HasTag = function(_, inst, tag) return DATA[inst].tags[tag] == true end,
		GetTags = function(_, inst) return inst:GetTags() end,
		GetTagged = function(_, tag)
			local out = {}
			for inst in TAGGED[tag] or {} do
				local d = DATA[inst]
				if d.in_game and not d.destroyed then table.insert(out, inst) end
			end
			return out
		end,
		GetAllTags = function()
			local out = {}
			for t in TAGGED do table.insert(out, t) end
			return out
		end,
		GetInstanceAddedSignal = function(_, tag) return tag_signal(tag_added, tag) end,
		GetInstanceRemovedSignal = function(_, tag) return tag_signal(tag_removed, tag) end,
	},
})

-------------------------------------------------------------------- collision groups

local GROUPS = { Default = 0 }
local GROUP_NAMES = { [0] = "Default" }
local NOCOLLIDE = {} -- "a|b" -> true
local function group_mask(id)
	local mask = 0
	for gid in GROUP_NAMES do
		local a, b = GROUP_NAMES[id], GROUP_NAMES[gid]
		if not NOCOLLIDE[a .. "|" .. b] then mask = bit32.bor(mask, bit32.lshift(1, gid)) end
	end
	return mask
end
function apply_collision_group(d)
	local id = GROUPS[d.p.CollisionGroup] or 0
	native.body_set_layers(d.body, bit32.lshift(1, id), group_mask(id))
end
local function refresh_groups()
	for p in WORLD_PARTS do apply_collision_group(DATA[p]) end
end
function groups_collide(a, b) return not NOCOLLIDE[(a or "Default") .. "|" .. (b or "Default")] end
CLASSES.BasePart.own_props.CollisionGroup.changed = function(_, d) apply_collision_group(d) end

service("PhysicsService", {
	methods = {
		RegisterCollisionGroup = function(_, name)
			if GROUPS[name] then return end
			local id = 0
			for _ in GROUP_NAMES do id += 1 end
			if id > 29 then error("Cannot register more than 30 collision groups", 2) end
			GROUPS[name] = id
			GROUP_NAMES[id] = name
		end,
		CreateCollisionGroup = function(self, name) self:RegisterCollisionGroup(name) return GROUPS[name] end,
		UnregisterCollisionGroup = function(_, name)
			local id = GROUPS[name]
			if not id or id == 0 then return end
			GROUPS[name] = nil
			GROUP_NAMES[id] = nil
			refresh_groups()
		end,
		RenameCollisionGroup = function(_, old, new)
			local id = GROUPS[old]
			if not id then return end
			GROUPS[old], GROUPS[new], GROUP_NAMES[id] = nil, id, new
		end,
		CollisionGroupSetCollidable = function(_, a, b, collide)
			if not GROUPS[a] or not GROUPS[b] then error("Collision group does not exist", 2) end
			NOCOLLIDE[a .. "|" .. b] = not collide or nil
			NOCOLLIDE[b .. "|" .. a] = not collide or nil
			refresh_groups()
		end,
		CollisionGroupsAreCollidable = function(_, a, b) return groups_collide(a, b) end,
		IsCollisionGroupRegistered = function(_, name) return GROUPS[name] ~= nil end,
		GetRegisteredCollisionGroups = function()
			local out = {}
			for id, name in GROUP_NAMES do table.insert(out, { name = name, id = id, mask = group_mask(id) }) end
			return out
		end,
		GetMaxCollisionGroups = function() return 30 end,
		SetPartCollisionGroup = function(_, part, name) part.CollisionGroup = name end,
		GetCollisionGroupName = function(_, id) return GROUP_NAMES[id] end,
		GetCollisionGroupId = function(_, name) return GROUPS[name] or -1 end,
	},
})

-------------------------------------------------------------------- Workspace and queries

local function filter_set(params)
	local set = {}
	local list = params and params.FilterDescendantsInstances or {}
	for _, inst in list do
		if is_instance(inst) and not DATA[inst].destroyed then
			set[inst] = true
			for_each_descendant(inst, function(x) set[x] = true end)
		end
	end
	return set
end

local function include_mode(params)
	return params and (params.FilterType == Enum.RaycastFilterType.Include)
end

local function part_allowed(part, params, set, include)
	local d = DATA[part]
	if not d or d.destroyed or not d.p.CanQuery then return false end
	if include then
		if not set[part] then return false end
	elseif set[part] then
		return false
	end
	if params then
		if params.RespectCanCollide and not d.p.CanCollide then return false end
		if params.IgnoreWater and d.p.Material == Enum.Material.Water then return false end
		if params.CollisionGroup and not groups_collide(params.CollisionGroup, d.p.CollisionGroup) then return false end
	end
	return true
end

function world_raycast(origin, direction, params)
	if type(origin) ~= "vector" then arg_error(1, "Raycast", "Vector3", origin) end
	if type(direction) ~= "vector" then arg_error(2, "Raycast", "Vector3", direction) end
	local set = filter_set(params)
	local include = include_mode(params)
	local exclude = {}
	if not include then
		for inst in set do
			if WORLD_PARTS[inst] then table.insert(exclude, DATA[inst].body) end
		end
	end
	local start = origin
	for _ = 1, 64 do
		local id, pos, normal = native.raycast(start, direction - (start - origin), false, exclude, false)
		if not id then return nil end
		local part = BODY_PART[id]
		if part and part_allowed(part, params, set, include) then
			return raycast_result(part, pos, normal, vmag(pos - origin), DATA[part].p.Material)
		end
		table.insert(exclude, id)
	end
	return nil
end

local function parts_from_ids(ids, params)
	local set = filter_set(params)
	local include = include_mode(params)
	local out, seen = {}, {}
	local max = params and params.MaxParts or 0
	for _, id in ids do
		local part = BODY_PART[id]
		if part and not seen[part] and part_allowed(part, params, set, include) then
			seen[part] = true
			table.insert(out, part)
			if max > 0 and #out >= max then break end
		end
	end
	return out
end

local function in_box(cf, size, params)
	return parts_from_ids(native.overlap_box(cf[1], cf[2], cf[3], cf[4], cf[5], cf[6], cf[7], cf[8], cf[9], cf[10], cf[11], cf[12], size), params)
end

local function legacy_ray(ray, ignore, whitelist)
	local params = EXPORT.RaycastParams.new()
	params.FilterDescendantsInstances = ignore or {}
	if whitelist then params.FilterType = Enum.RaycastFilterType.Include end
	local r = world_raycast(ray.Origin, ray.Direction, params)
	if not r then return nil, ray.Origin + ray.Direction, ZERO, Enum.Material.Air end
	return r.Instance, r.Position, r.Normal, r.Material
end

local function shapecast(origin, size, direction, params)
	-- A center ray is a good stand-in for small casts.
	local r = world_raycast(origin, direction, params)
	if r then
		local back = vunit(direction) * math.min(size, r.Distance)
		return raycast_result(r.Instance, r.Position - back, r.Normal, math.max(0, r.Distance - size), r.Material)
	end
	return nil
end

service("Workspace", {
	super = "Model",
	props = {
		Gravity = { default = 196.2, type = "number", changed = function(_, _, g) GRAVITY = g native.set_gravity(g) end },
		CurrentCamera = { default = nil, type = "Instance" },
		FallenPartsDestroyHeight = { default = -500, type = "number" },
		DistributedGameTime = { readonly = true, get = function() return now() end },
		Terrain = { readonly = true, get = function(_, d) return d.terrain end },
		StreamingEnabled = { default = false, type = "bool" },
		FilteringEnabled = { default = true, type = "bool" },
		AllowThirdPartySales = { default = false, type = "bool" },
		GlobalWind = { default = ZERO, type = "Vector3" },
		AirDensity = { default = 0.0012, type = "number" },
		TouchesUseCollisionGroups = { default = false, type = "bool" },
		SignalBehavior = any("Default"),
		StreamingMinRadius = { default = 64, type = "number" },
		StreamingTargetRadius = { default = 1024, type = "number" },
		ClientAnimatorThrottling = any("Default"),
		InterpolationThrottling = any("Default"),
		PhysicsSteppingMethod = any("Default"),
		Retargeting = any("Default"),
		ModelStreamingBehavior = any("Default"),
	},
	methods = {
		Raycast = function(_, o, d, p) return world_raycast(o, d, p) end,
		Spherecast = function(_, o, r, d, p) return shapecast(o, r, d, p) end,
		Blockcast = function(_, cf, size, d, p) return shapecast(cf.Position, math.min(size.X, size.Y, size.Z) / 2, d, p) end,
		Shapecast = function(_, part, d, p) return shapecast(part.Position, math.min(part.Size.X, part.Size.Y, part.Size.Z) / 2, d, p) end,
		GetPartBoundsInBox = function(_, cf, size, params) return in_box(cf, size, params) end,
		GetPartBoundsInRadius = function(_, pos, r, params) return parts_from_ids(native.overlap_sphere(pos, r), params) end,
		GetPartsInPart = function(_, part, params)
			local d = DATA[part]
			local list
			if d.cls.name == "Part" and d.p.Shape == Enum.PartType.Ball then
				list = parts_from_ids(native.overlap_sphere(part.Position, d.p.Size.X / 2), params)
			else
				list = in_box(part.CFrame, d.p.Size, params)
			end
			local i = table.find(list, part)
			if i then table.remove(list, i) end
			return list
		end,
		FindPartOnRay = function(_, ray, ignore) return legacy_ray(ray, ignore and { ignore } or nil) end,
		FindPartOnRayWithIgnoreList = function(_, ray, list) return legacy_ray(ray, list) end,
		FindPartOnRayWithWhitelist = function(_, ray, list) return legacy_ray(ray, list, true) end,
		FindPartsInRegion3 = function(_, region, ignore, max)
			local p = EXPORT.OverlapParams.new()
			p.FilterDescendantsInstances = ignore and { ignore } or {}
			p.MaxParts = max or 20
			return in_box(region.CFrame, region.Size, p)
		end,
		FindPartsInRegion3WithIgnoreList = function(_, region, list, max)
			local p = EXPORT.OverlapParams.new()
			p.FilterDescendantsInstances = list or {}
			p.MaxParts = max or 20
			return in_box(region.CFrame, region.Size, p)
		end,
		FindPartsInRegion3WithWhiteList = function(_, region, list, max)
			local p = EXPORT.OverlapParams.new()
			p.FilterDescendantsInstances = list or {}
			p.FilterType = Enum.RaycastFilterType.Include
			p.MaxParts = max or 20
			return in_box(region.CFrame, region.Size, p)
		end,
		IsRegion3Empty = function(self, region, ignore) return #self:FindPartsInRegion3(region, ignore, 1) == 0 end,
		ArePartsTouchingOthers = function(_, parts)
			for _, p in parts do if #p:GetTouchingParts() > 0 then return true end end
			return false
		end,
		BulkMoveTo = function(_, parts, frames)
			for i, p in parts do set_part_cframe(p, DATA[p], frames[i]) end
		end,
		GetServerTimeNow = function() return native.unix() end,
		GetRealPhysicsFPS = function() return 60 end,
		GetNumAwakeParts = function() local n = 0 for _ in WORLD_PARTS do n += 1 end return n end,
		GetPhysicsThrottling = function() return 100 end,
		PGSIsEnabled = function() return true end,
		ExperimentalSolverIsEnabled = function() return true end,
		JoinToOutsiders = function() end,
		UnjoinFromOutsiders = function() end,
		SetInsertPoint = function() end,
		ZoomToExtents = function() end,
		GetPartsInRegion = function(_, region) return in_box(region.CFrame, region.Size) end,
	},
	events = { "PersistentLoaded" },
})

-------------------------------------------------------------------- Lighting

function apply_lighting(d)
	local fog = d.p.FogColor
	local amb = d.p.Ambient
	local out = d.p.OutdoorAmbient
	native.lighting(d.p.ClockTime, d.p.Brightness, d.p.FogStart, d.p.FogEnd, fog.R, fog.G, fog.B,
		math.max(amb.R, out.R * 0.6), math.max(amb.G, out.G * 0.6), math.max(amb.B, out.B * 0.6))
end
local function light_changed(_, d) apply_lighting(d) end
service("Lighting", {
	props = {
		ClockTime = { default = 14, type = "number", changed = function(self, d, v)
			d.p.ClockTime = v % 24
			apply_lighting(d)
			notify_changed(self, d, "TimeOfDay")
		end },
		TimeOfDay = { type = "string", clone = false,
			get = function(_, d)
				local t = d.p.ClockTime
				local h = math.floor(t)
				local m = math.floor((t - h) * 60)
				local s = math.floor(((t - h) * 60 - m) * 60)
				return string.format("%02d:%02d:%02d", h, m, s)
			end,
			set = function(self, d, v)
				local h, m, s = v:match("^(%d+):?(%d*):?(%d*)")
				self.ClockTime = (tonumber(h) or 0) + (tonumber(m) or 0) / 60 + (tonumber(s) or 0) / 3600
			end },
		Brightness = { default = 2, type = "number", changed = light_changed },
		Ambient = { default = function() return Color3.fromRGB(70, 70, 70) end, type = "Color3", changed = light_changed },
		OutdoorAmbient = { default = function() return Color3.fromRGB(128, 128, 128) end, type = "Color3", changed = light_changed },
		FogColor = { default = function() return Color3.fromRGB(192, 192, 192) end, type = "Color3", changed = light_changed },
		FogEnd = { default = 100000, type = "number", changed = light_changed },
		FogStart = { default = 0, type = "number", changed = light_changed },
		ColorShift_Top = { default = function() return Color3.new(0, 0, 0) end, type = "Color3" },
		ColorShift_Bottom = { default = function() return Color3.new(0, 0, 0) end, type = "Color3" },
		EnvironmentDiffuseScale = { default = 1, type = "number" },
		EnvironmentSpecularScale = { default = 1, type = "number" },
		ExposureCompensation = { default = 0, type = "number" },
		GeographicLatitude = { default = 41.7, type = "number" },
		GlobalShadows = { default = true, type = "bool" },
		ShadowSoftness = { default = 0.2, type = "number" },
		Technology = { default = function() return Enum.Technology.Future end, type = "Enum:Technology" },
		LightingStyle = any("Realistic"),
		PrioritizeLightingQuality = { default = true, type = "bool" },
	},
	events = { "LightingChanged" },
	methods = {
		GetMinutesAfterMidnight = function(self) return DATA[self].p.ClockTime * 60 end,
		SetMinutesAfterMidnight = function(self, m) self.ClockTime = m / 60 end,
		GetSunDirection = function(self)
			local a = (DATA[self].p.ClockTime - 6) / 12 * math.pi
			return vunit(vec(math.cos(a), math.sin(a), 0))
		end,
		GetMoonDirection = function(self) return -self:GetSunDirection() end,
		GetMoonPhase = function() return 0.75 end,
	},
})
for _, n in { "Sky", "Atmosphere", "Clouds", "BloomEffect", "BlurEffect", "ColorCorrectionEffect", "SunRaysEffect",
	"DepthOfFieldEffect", "ColorGradingEffect" } do
	loose_class(n, "Instance", { Enabled = true })
end

-------------------------------------------------------------------- Values

local function value(name, t, default)
	defclass(name, "ValueBase", { props = { Value = { default = default, type = t } }, value_prop = "Value" })
end
defclass("ValueBase", "Instance", { abstract = true, value_prop = "Value" })
value("StringValue", "string", "")
value("NumberValue", "number", 0)
value("IntValue", "int", 0)
value("BoolValue", "bool", false)
value("ObjectValue", "Instance", nil)
value("Vector3Value", "Vector3", ZERO)
value("CFrameValue", "CFrame", function() return CF_IDENTITY end)
value("Color3Value", "Color3", function() return Color3.new(0, 0, 0) end)
value("BrickColorValue", "BrickColor", function() return BrickColor.new("Medium stone grey") end)
value("RayValue", "Ray", function() return EXPORT.Ray.new() end)
defclass("IntConstrainedValue", "ValueBase", { props = {
	MinValue = { default = 0, type = "int" }, MaxValue = { default = 10, type = "int" },
	Value = { default = 0, type = "int", changed = function(self, d, v) d.p.Value = math.clamp(v, d.p.MinValue, d.p.MaxValue) end },
	ConstrainedValue = { type = "int", clone = false, get = function(_, d) return d.p.Value end, set = function(self, _, v) self.Value = v end },
} })
defclass("DoubleConstrainedValue", "ValueBase", { props = {
	MinValue = { default = 0, type = "number" }, MaxValue = { default = 1, type = "number" },
	Value = { default = 0, type = "number", changed = function(self, d, v) d.p.Value = math.clamp(v, d.p.MinValue, d.p.MaxValue) end },
	ConstrainedValue = { type = "number", clone = false, get = function(_, d) return d.p.Value end, set = function(self, _, v) self.Value = v end },
} })

-------------------------------------------------------------------- remotes and bindables

local function copy_args(...)
	local n = select("#", ...)
	local t = table.pack(...)
	for i = 1, n do t[i] = deep_copy(t[i]) end
	return t, n
end

local function wait_callback(d, name)
	local t0 = now()
	while not (d.callbacks and d.callbacks[name]) do
		if not coroutine.isyieldable() then error(name .. " is not set", 3) end
		if now() - t0 > 5 and not d.warned then
			d.warned = true
			EXPORT.warn("Infinite yield possible waiting for " .. name)
		end
		task.wait()
	end
	return d.callbacks[name]
end

local function invoke(d, name, ...)
	local fn = wait_callback(d, name)
	local args, n = copy_args(...)
	local res = table.pack(fn(table.unpack(args, 1, n)))
	for i = 1, res.n do res[i] = deep_copy(res[i]) end
	return table.unpack(res, 1, res.n)
end

local function deferred_fire(d, event, ...)
	local args, n = copy_args(...)
	task.defer(function() fire_event(d, event, table.unpack(args, 1, n)) end)
end

NET_FIRE = deferred_fire -- used by net.luau for messages from the network
local remote_methods = {
	FireServer = function(self, ...)
		if NET and NET.fire_server(self, ...) then return end
		deferred_fire(DATA[self], "OnServerEvent", LOCAL_PLAYER, ...)
	end,
	FireClient = function(self, player, ...)
		if not player or DATA[player].cls.name ~= "Player" then error("FireClient: player argument must be a Player object", 2) end
		if NET and NET.fire_client(self, player, ...) then return end
		deferred_fire(DATA[self], "OnClientEvent", ...)
	end,
	FireAllClients = function(self, ...)
		if NET then NET.fire_all(self, ...) end
		deferred_fire(DATA[self], "OnClientEvent", ...)
	end,
}
defclass("BaseRemoteEvent", "Instance", { abstract = true, events = { "OnServerEvent", "OnClientEvent" }, methods = remote_methods })
defclass("RemoteEvent", "BaseRemoteEvent", {})
defclass("UnreliableRemoteEvent", "BaseRemoteEvent", {})
defclass("RemoteFunction", "Instance", {
	callbacks = { "OnServerInvoke", "OnClientInvoke" },
	methods = {
		InvokeServer = function(self, ...) return invoke(DATA[self], "OnServerInvoke", LOCAL_PLAYER, ...) end,
		InvokeClient = function(self, _, ...) return invoke(DATA[self], "OnClientInvoke", ...) end,
	},
})
defclass("BindableEvent", "Instance", {
	events = { "Event" },
	methods = { Fire = function(self, ...)
		local args, n = copy_args(...)
		fire_event(DATA[self], "Event", table.unpack(args, 1, n))
	end },
})
defclass("BindableFunction", "Instance", {
	callbacks = { "OnInvoke" },
	methods = { Invoke = function(self, ...) return invoke(DATA[self], "OnInvoke", ...) end },
})

-------------------------------------------------------------------- RunService

service("RunService", {
	events = { "Heartbeat", "Stepped", "RenderStepped", "PreRender", "PreAnimation", "PreSimulation", "PostSimulation" },
	init = function(_, d) d.bound = {} end,
	methods = {
		IsClient = function() return true end, -- the host also runs its own client
		IsServer = function() return not NET or NET.mode ~= "client" end,
		IsStudio = function() return false end,
		IsRunning = function() return true end,
		IsRunMode = function() return false end,
		IsEdit = function() return false end,
		BindToRenderStep = function(self, name, priority, fn)
			local list = DATA[self].bound
			for i, b in list do if b.name == name then table.remove(list, i) break end end
			table.insert(list, { name = name, priority = priority, fn = fn })
			table.sort(list, function(a, b) return a.priority < b.priority end)
		end,
		UnbindFromRenderStep = function(self, name)
			local list = DATA[self].bound
			for i, b in list do if b.name == name then table.remove(list, i) return end end
		end,
		GetPredictionStatus = function() return nil end,
		Set3dRenderingEnabled = function() end,
		Pause = function() end, Run = function() end, Stop = function() end,
	},
})

-------------------------------------------------------------------- TweenService

local function bounce_out(t)
	local n, d = 7.5625, 2.75
	if t < 1 / d then return n * t * t
	elseif t < 2 / d then t -= 1.5 / d return n * t * t + 0.75
	elseif t < 2.5 / d then t -= 2.25 / d return n * t * t + 0.9375 end
	t -= 2.625 / d
	return n * t * t + 0.984375
end
local EASE_IN = {
	Linear = function(t) return t end,
	Sine = function(t) return 1 - math.cos(t * math.pi / 2) end,
	Quad = function(t) return t * t end,
	Cubic = function(t) return t * t * t end,
	Quart = function(t) return t ^ 4 end,
	Quint = function(t) return t ^ 5 end,
	Exponential = function(t) return t == 0 and 0 or 2 ^ (10 * t - 10) end,
	Circular = function(t) return 1 - math.sqrt(1 - t * t) end,
	Back = function(t) local c1 = 1.70158 return (c1 + 1) * t ^ 3 - c1 * t * t end,
	Elastic = function(t)
		if t == 0 or t == 1 then return t end
		return -(2 ^ (10 * t - 10)) * math.sin((t * 10 - 10.75) * (2 * math.pi / 3))
	end,
	Bounce = function(t) return 1 - bounce_out(1 - t) end,
}
function ease(alpha, style, dir)
	local f = EASE_IN[style.Name] or EASE_IN.Linear
	alpha = math.clamp(alpha, 0, 1)
	local n = dir.Name
	if n == "In" then return f(alpha) end
	if n == "Out" then return 1 - f(1 - alpha) end
	if alpha < 0.5 then return f(alpha * 2) / 2 end
	return 1 - f(2 - alpha * 2) / 2
end

local function interpolate(a, b, t)
	local ta = rbx_typeof(a)
	if ta == "number" then return a + (b - a) * t end
	if ta == "Vector3" then return a + (b - a) * t end
	if ta == "CFrame" or ta == "Color3" or ta == "Vector2" or ta == "UDim2" then return a:Lerp(b, t) end
	if ta == "UDim" then return EXPORT.UDim.new(a.Scale + (b.Scale - a.Scale) * t, a.Offset + (b.Offset - a.Offset) * t) end
	return t >= 1 and b or a
end

local TWEENS = {}
local PS = Enum.PlaybackState
local tween = defclass("Tween", "Instance", {
	creatable = false,
	props = {
		Instance = { default = nil, type = "Instance", readonly = true },
		TweenInfo = { default = nil, type = "TweenInfo", readonly = true },
		PlaybackState = { default = function() return PS.Begin end, type = "Enum:PlaybackState", readonly = true },
	},
	events = { "Completed" },
	methods = {
		Play = function(self)
			local d = DATA[self]
			if d.p.PlaybackState == PS.Playing then return end
			if d.p.PlaybackState ~= PS.Paused then
				d.elapsed = 0
				d.reps = 0
				d.reverse = false
				d.from = nil
			end
			-- A newer tween on the same property wins (Roblox cancels the old one).
			for other in TWEENS do
				local od = DATA[other]
				if other ~= self and od.p.Instance == d.p.Instance then
					for k in d.goals do
						if od.goals[k] ~= nil then
							od.goals[k] = nil
						end
					end
				end
			end
			set_prop(self, d, "PlaybackState", d.p.TweenInfo.DelayTime > 0 and PS.Delayed or PS.Playing, true)
			TWEENS[self] = true
		end,
		Pause = function(self)
			local d = DATA[self]
			if d.p.PlaybackState ~= PS.Playing then return end
			TWEENS[self] = nil
			set_prop(self, d, "PlaybackState", PS.Paused, true)
		end,
		Cancel = function(self)
			local d = DATA[self]
			TWEENS[self] = nil
			d.elapsed = 0
			d.from = nil
			set_prop(self, d, "PlaybackState", PS.Cancelled, true)
			fire_event(d, "Completed", PS.Cancelled)
		end,
	},
})

function step_tweens(dt)
	for tw in table.clone(TWEENS) do
		local d = DATA[tw]
		local info = d.p.TweenInfo
		local inst = d.p.Instance
		if not inst or DATA[inst].destroyed then
			TWEENS[tw] = nil
		else
			d.elapsed += dt
			local t = d.elapsed - info.DelayTime
			if t >= 0 then
				if d.p.PlaybackState == PS.Delayed then set_prop(tw, d, "PlaybackState", PS.Playing, true) end
				if not d.from then
					d.from = {}
					for k in d.goals do d.from[k] = inst[k] end
				end
				local alpha = info.Time > 0 and math.min(t / info.Time, 1) or 1
				local a = ease(d.reverse and 1 - alpha or alpha, info.EasingStyle, info.EasingDirection)
				for k, goal in d.goals do
					inst[k] = interpolate(d.from[k], goal, a)
				end
				if alpha >= 1 then
					if info.Reverses and not d.reverse then
						d.reverse = true
						d.elapsed = info.DelayTime
					elseif info.RepeatCount < 0 or d.reps < info.RepeatCount then
						d.reps += 1
						d.reverse = false
						d.elapsed = info.DelayTime
					else
						TWEENS[tw] = nil
						set_prop(tw, d, "PlaybackState", PS.Completed, true)
						fire_event(d, "Completed", PS.Completed)
					end
				end
			end
		end
	end
end

service("TweenService", {
	methods = {
		Create = function(_, inst, info, goals)
			if not is_instance(inst) then arg_error(1, "Create", "Instance", inst) end
			if rbx_typeof(info) ~= "TweenInfo" then arg_error(2, "Create", "TweenInfo", info) end
			for k in goals do
				if not DATA[inst].cls.props[k] then error(tostring(k) .. " is not a valid member of " .. DATA[inst].cls.name, 2) end
			end
			local tw = new_instance("Tween")
			local d = DATA[tw]
			d.p.Instance, d.p.TweenInfo = inst, info
			d.goals = table.clone(goals)
			d.elapsed = 0
			return tw
		end,
		GetValue = function(_, alpha, style, dir) return ease(alpha, style, dir) end,
		SmoothDamp = function(_, cur, target, vel, smooth, max, dt)
			dt = dt or 1 / 60
			smooth = math.max(0.0001, smooth)
			local omega = 2 / smooth
			local x = omega * dt
			local exp = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
			local change = cur - target
			local temp = (vel + change * omega) * dt
			local newvel = (vel - temp * omega) * exp
			return target + (change + temp) * exp, newvel
		end,
	},
})

-------------------------------------------------------------------- small services

service("Debris", {
	props = { MaxItems = { default = 1000, type = "int" } },
	methods = {
		AddItem = function(_, inst, life)
			task.delay(life or 10, function()
				if DATA[inst] and not DATA[inst].destroyed then destroy_instance(inst) end
			end)
		end,
		addItem = function(self, inst, life) self:AddItem(inst, life) end,
	},
})

local function guid(wrap)
	local t = {}
	for i = 1, 32 do t[i] = string.format("%X", math.random(0, 15)) end
	t[13] = "4"
	local s = table.concat(t, "", 1, 8) .. "-" .. table.concat(t, "", 9, 12) .. "-" .. table.concat(t, "", 13, 16) .. "-"
		.. table.concat(t, "", 17, 20) .. "-" .. table.concat(t, "", 21, 32)
	return wrap == false and s or "{" .. s .. "}"
end
service("HttpService", {
	props = { HttpEnabled = { default = false, type = "bool" } },
	methods = {
		JSONEncode = function(_, v) return native.json_encode(v) end,
		JSONDecode = function(_, s) return native.json_decode(s) end,
		GenerateGUID = function(_, wrap) return guid(wrap) end,
		UrlEncode = function(_, s)
			return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", string.byte(c)) end))
		end,
		GetAsync = function() error("Http requests are not enabled. Enable via game settings", 2) end,
		PostAsync = function() error("Http requests are not enabled. Enable via game settings", 2) end,
		RequestAsync = function() error("Http requests are not enabled. Enable via game settings", 2) end,
		GetSecret = function() error("Secrets are not available", 2) end,
	},
})

-------------------------------------------------------------------- DataStoreService (persisted to user://)

local STORES = {}
local function store_file(name) return "user://datastore_" .. name:gsub("[^%w_%-]", "_") .. ".json" end
local function load_store(name)
	if STORES[name] then return STORES[name] end
	local raw = native.fs_read(store_file(name))
	local data = {}
	if raw and raw ~= "" then
		local ok, t = pcall(native.json_decode, raw)
		if ok and type(t) == "table" then data = t end
	end
	STORES[name] = data
	return data
end
local function save_store(name)
	native.fs_write(store_file(name), native.json_encode(STORES[name]))
end

local function make_store(class, name, scope)
	local key = name .. "|" .. (scope or "global")
	local ds = new_instance(class)
	DATA[ds].p.Name = name
	DATA[ds].store = key
	return ds
end

local store_methods = {
	GetAsync = function(self, key)
		local v = load_store(DATA[self].store)[tostring(key)]
		return deep_copy(v), nil
	end,
	SetAsync = function(self, key, value)
		local s = load_store(DATA[self].store)
		s[tostring(key)] = deep_copy(value)
		save_store(DATA[self].store)
		return "version"
	end,
	UpdateAsync = function(self, key, fn)
		local s = load_store(DATA[self].store)
		local new = fn(deep_copy(s[tostring(key)]), nil)
		if new ~= nil then
			s[tostring(key)] = deep_copy(new)
			save_store(DATA[self].store)
		end
		return new, nil
	end,
	IncrementAsync = function(self, key, delta)
		local s = load_store(DATA[self].store)
		local v = (tonumber(s[tostring(key)]) or 0) + (delta or 1)
		s[tostring(key)] = v
		save_store(DATA[self].store)
		return v
	end,
	RemoveAsync = function(self, key)
		local s = load_store(DATA[self].store)
		local old = s[tostring(key)]
		s[tostring(key)] = nil
		save_store(DATA[self].store)
		return old
	end,
	ListKeysAsync = function(self)
		local keys = {}
		for k in load_store(DATA[self].store) do table.insert(keys, { KeyName = k }) end
		return make_pages({ keys })
	end,
	GetVersionAsync = function(self, key) return self:GetAsync(key) end,
	ListVersionsAsync = function() return make_pages({ {} }) end,
}
defclass("GlobalDataStore", "Instance", { creatable = false, methods = store_methods })
defclass("DataStore", "GlobalDataStore", { creatable = false })
defclass("OrderedDataStore", "GlobalDataStore", { creatable = false, methods = {
	GetSortedAsync = function(self, ascending, size, min, max)
		local list = {}
		for k, v in load_store(DATA[self].store) do
			if type(v) == "number" and (not min or v >= min) and (not max or v <= max) then table.insert(list, { key = k, value = v }) end
		end
		table.sort(list, function(a, b) if ascending then return a.value < b.value end return a.value > b.value end)
		local pages = {}
		size = math.max(1, size or 50)
		for i = 1, #list, size do table.insert(pages, { table.unpack(list, i, math.min(#list, i + size - 1)) }) end
		if #pages == 0 then pages = { {} } end
		return make_pages(pages)
	end,
} })

local PAGES = {}
PAGES.__index = PAGES
TYPES[PAGES] = "Pages"
function make_pages(pages)
	return setmetatable({ _pages = pages, _i = 1, IsFinished = #pages <= 1 }, PAGES)
end
function PAGES:GetCurrentPage() return self._pages[self._i] or {} end
function PAGES:AdvanceToNextPageAsync()
	if self._i < #self._pages then self._i += 1 end
	self.IsFinished = self._i >= #self._pages
end

service("DataStoreService", {
	methods = {
		GetDataStore = function(_, name, scope) return make_store("DataStore", name, scope) end,
		GetGlobalDataStore = function() return make_store("DataStore", "global") end,
		GetOrderedDataStore = function(_, name, scope) return make_store("OrderedDataStore", name, scope) end,
		GetRequestBudgetForRequestType = function() return 100 end,
		ListDataStoresAsync = function() return make_pages({ {} }) end,
	},
})

-------------------------------------------------------------------- MessagingService / MemoryStoreService (in-process)

local TOPICS = {}
service("MessagingService", { methods = {
	PublishAsync = function(_, topic, msg)
		for _, fn in TOPICS[topic] or {} do
			task.spawn(fn, { Data = deep_copy(msg), Sent = native.unix() })
		end
	end,
	SubscribeAsync = function(_, topic, fn)
		TOPICS[topic] = TOPICS[topic] or {}
		table.insert(TOPICS[topic], fn)
		local list = TOPICS[topic]
		return setmetatable({ Connected = true, Disconnect = function(c)
			local i = table.find(list, fn)
			if i then table.remove(list, i) end
			c.Connected = false
		end }, {})
	end,
} })

local function memory_map()
	local data = {}
	return {
		GetAsync = function(_, k) return deep_copy(data[k]) end,
		SetAsync = function(_, k, v) data[k] = deep_copy(v) return true end,
		UpdateAsync = function(_, k, fn) local n = fn(deep_copy(data[k])) if n ~= nil then data[k] = n end return n end,
		RemoveAsync = function(_, k) data[k] = nil end,
		GetRangeAsync = function()
			local out = {}
			for k, v in data do table.insert(out, { key = k, value = v }) end
			return out
		end,
		AddAsync = function(_, v) table.insert(data, v) end,
		ReadAsync = function(_, n) local out = {} for i = 1, math.min(n or 1, #data) do out[i] = data[i] end return out, "id" end,
		RemoveAsyncId = function() end,
	}
end
service("MemoryStoreService", { methods = {
	GetSortedMap = function() return memory_map() end,
	GetHashMap = function() return memory_map() end,
	GetQueue = function() return memory_map() end,
} })

-------------------------------------------------------------------- PathfindingService (straight-line paths)

local WP = {}
TYPES[WP] = "PathWaypoint"
WP.__index = function(_, k) error(tostring(k) .. " is not a valid member of PathWaypoint", 2) end
local function waypoint(pos, action, label)
	return setmetatable({ Position = pos, Action = action or Enum.PathWaypointAction.Walk, Label = label or "" }, WP)
end
EXPORT.PathWaypoint = { new = waypoint }

defclass("Path", "Instance", {
	creatable = false,
	props = { Status = { default = function() return Enum.PathStatus.NoPath end, type = "Enum:PathStatus", readonly = true } },
	events = { "Blocked", "Unblocked" },
	methods = {
		ComputeAsync = function(self, start, finish)
			local d = DATA[self]
			d.points = {}
			local delta = finish - start
			local dist = vmag(delta)
			local spacing = d.spacing or 4
			local steps = math.max(1, math.ceil(dist / spacing))
			for i = 0, steps do
				local p = start + delta * (i / steps)
				-- Snap each waypoint to the ground below it.
				local hit = world_raycast(p + vec(0, 5, 0), vec(0, -50, 0))
				local action = Enum.PathWaypointAction.Walk
				if hit then
					if hit.Position.Y > (d.points[#d.points] and d.points[#d.points].Position.Y or hit.Position.Y) + 2 then
						action = Enum.PathWaypointAction.Jump
					end
					p = hit.Position
				end
				table.insert(d.points, waypoint(p, action))
			end
			set_prop(self, d, "Status", Enum.PathStatus.Success, true)
		end,
		GetWaypoints = function(self) return table.clone(DATA[self].points or {}) end,
		CheckOcclusionAsync = function() return -1 end,
	},
})
service("PathfindingService", { methods = {
	CreatePath = function(_, params)
		local p = new_instance("Path")
		DATA[p].spacing = params and params.WaypointSpacing or 4
		return p
	end,
	FindPathAsync = function(self, a, b)
		local p = self:CreatePath()
		p:ComputeAsync(a, b)
		return p
	end,
	ComputeRawPathAsync = function(self, a, b) return self:FindPathAsync(a, b) end,
	ComputeSmoothPathAsync = function(self, a, b) return self:FindPathAsync(a, b) end,
} })
loose_class("PathfindingModifier", "Instance", { Label = "", PassThrough = false })
loose_class("PathfindingLink", "Instance", { Label = "", IsBidirectional = true })

-------------------------------------------------------------------- teams

defclass("Team", "Instance", {
	props = {
		TeamColor = { default = function() return BrickColor.new("White") end, type = "BrickColor" },
		AutoAssignable = { default = true, type = "bool" },
		AutoColorCharacters = { default = true, type = "bool" },
	},
	events = { "PlayerAdded", "PlayerRemoved" },
	methods = {
		GetPlayers = function(self)
			local out = {}
			for _, p in PLAYERS_LIST do if DATA[p].p.Team == self then table.insert(out, p) end end
			return out
		end,
	},
})
service("Teams", { methods = {
	GetTeams = function(self)
		local out = {}
		for _, c in DATA[self].children do if DATA[c].cls.name == "Team" then table.insert(out, c) end end
		return out
	end,
	RebalanceTeams = function() end,
} })

-------------------------------------------------------------------- Players

PLAYERS_LIST = {}

local function starter_value(name, fallback)
	local sp = STARTER_PLAYER and DATA[STARTER_PLAYER]
	if sp and sp.p[name] ~= nil then return sp.p[name] end
	return fallback
end

local function spawn_cframe(player)
	local spawns = {}
	for_each_descendant(WORKSPACE, function(x)
		local d = DATA[x]
		if d.cls.name == "SpawnLocation" and d.p.Enabled then
			local team = DATA[player].p.Team
			if d.p.Neutral or (team and DATA[team].p.TeamColor == d.p.TeamColor) then table.insert(spawns, x) end
		end
	end)
	local rl = DATA[player].p.RespawnLocation
	if rl and DATA[rl] and not DATA[rl].destroyed then spawns = { rl } end
	if #spawns == 0 then return CFrame.new(0, 5, 0), nil end
	local s = spawns[math.random(1, #spawns)]
	local c = part_cframe(s, DATA[s])
	local top = DATA[s].p.Size.Y / 2 + 3.5
	return CFrame.new(c.Position + vec(math.random() * 2 - 1, top, math.random() * 2 - 1)) * CFrame.Angles(0, select(2, c:ToOrientation()), 0), s
end

function player_from_character(model)
	for _, p in PLAYERS_LIST do if DATA[p].p.Character == model then return p end end
	return nil
end

local function copy_children(from, to)
	if not from then return end
	for _, c in DATA[from].children do
		local copy = clone_instance(c)
		if copy then copy.Parent = to end
	end
end

function load_character(player)
	local pd = DATA[player]
	local old = pd.p.Character
	if old and DATA[old] and not DATA[old].destroyed then
		fire_event(pd, "CharacterRemoving", old)
		destroy_instance(old)
	end
	local at, spawn = spawn_cframe(player)
	local model, hum
	local custom = STARTER_PLAYER and find_child_named(DATA[STARTER_PLAYER], "StarterCharacter")
	if custom then
		model = clone_instance(custom)
		DATA[model].p.Name = pd.p.Name
		hum = model:FindFirstChildOfClass("Humanoid")
		model:PivotTo(at)
	else
		model, hum = build_r6(pd.p.Name, at)
	end
	if hum then
		hum.WalkSpeed = starter_value("CharacterWalkSpeed", 16)
		hum.UseJumpPower = starter_value("CharacterUseJumpPower", false)
		hum.JumpPower = starter_value("CharacterJumpPower", 50)
		hum.JumpHeight = starter_value("CharacterJumpHeight", 7.2)
		hum.MaxSlopeAngle = starter_value("CharacterMaxSlopeAngle", 89)
		hum.DisplayName = pd.p.DisplayName
		local hd = DATA[hum]
		hd.connections = hd.connections or {}
		signal_of(hum, hd, "Died"):Connect(function()
			if not DATA[PLAYERS].p.CharacterAutoLoads then return end
			task.wait(DATA[PLAYERS].p.RespawnTime)
			if DATA[player].p.Character == model and not DATA[player].destroyed then load_character(player) end
		end)
	end
	if spawn and DATA[spawn].p.Duration > 0 then
		local ff = new_instance("ForceField")
		ff.Parent = model
		task.delay(DATA[spawn].p.Duration, function() if not DATA[ff].destroyed then destroy_instance(ff) end end)
	end
	set_prop(player, pd, "Character", model, true)
	model.Parent = WORKSPACE
	if STARTER_PLAYER then
		local scs = find_child_named(DATA[STARTER_PLAYER], "StarterCharacterScripts")
		if scs then
			for _, c in DATA[scs].children do
				if DATA[c].p.Name == "Health" and hum then DATA[hum].custom_health = true end
			end
			copy_children(scs, model)
		end
	end
	if pd.backpack then
		pd.backpack:ClearAllChildren()
		copy_children(STARTER_PACK, pd.backpack)
	end
	if pd.gui and STARTER_GUI then
		for _, g in table.clone(DATA[pd.gui].children) do
			local gd = DATA[g]
			if gd.p.ResetOnSpawn ~= false then destroy_instance(g) end
		end
		for _, c in DATA[STARTER_GUI].children do
			local cd = DATA[c]
			if cd.p.ResetOnSpawn ~= false or not pd.gui_loaded then
				local copy = clone_instance(c)
				if copy then copy.Parent = pd.gui end
			end
		end
		pd.gui_loaded = true
	end
	if CAMERA and hum then
		CAMERA.CameraSubject = hum
		CAMERA.CameraType = Enum.CameraType.Custom
	end
	fire_event(pd, "CharacterAdded", model)
	fire_event(pd, "CharacterAppearanceLoaded", model)
	return model
end

defclass("Player", "Instance", {
	creatable = false,
	props = {
		Character = { default = nil, type = "Instance" },
		UserId = { default = 1, type = "number", readonly = true },
		userId = { readonly = true, get = function(_, d) return d.p.UserId end },
		DisplayName = { default = "Player1", type = "string" },
		AccountAge = { default = 365, type = "int", readonly = true },
		MembershipType = { default = function() return Enum.MembershipType.None end, type = "Enum:MembershipType", readonly = true },
		Team = { default = nil, type = "Instance", changed = function(self, d, t)
			if t then d.p.TeamColor = DATA[t].p.TeamColor d.p.Neutral = false end
		end },
		TeamColor = { default = function() return BrickColor.new("White") end, type = "BrickColor" },
		Neutral = { default = true, type = "bool" },
		RespawnLocation = { default = nil, type = "Instance" },
		CameraMaxZoomDistance = { default = 128, type = "number" },
		CameraMinZoomDistance = { default = 0.5, type = "number" },
		CameraMode = { default = function() return Enum.CameraMode.Classic end, type = "Enum:CameraMode" },
		DevEnableMouseLock = { default = true, type = "bool" },
		DevComputerMovementMode = { default = function() return Enum.DevComputerMovementMode.UserChoice end, type = "Enum:DevComputerMovementMode" },
		DevTouchMovementMode = { default = function() return Enum.DevTouchMovementMode.UserChoice end, type = "Enum:DevTouchMovementMode" },
		DevCameraOcclusionMode = { default = function() return Enum.DevCameraOcclusionMode.Zoom end, type = "Enum:DevCameraOcclusionMode" },
		HealthDisplayDistance = { default = 100, type = "number" },
		NameDisplayDistance = { default = 100, type = "number" },
		AutoJumpEnabled = { default = true, type = "bool" },
		CanLoadCharacterAppearance = { default = true, type = "bool" },
		CharacterAppearanceId = { default = 0, type = "number" },
		LocaleId = { default = "en-us", type = "string" },
		FollowUserId = { default = 0, type = "number", readonly = true },
		GameplayPaused = { default = false, type = "bool" },
		ReplicationFocus = { default = nil, type = "Instance" },
		SimulationRadius = { default = 1000, type = "number" },
		MaximumSimulationRadius = { default = 1000, type = "number" },
		PartyId = { default = "", type = "string", readonly = true },
		HasVerifiedBadge = { default = false, type = "bool", readonly = true },
	},
	events = { "CharacterAdded", "CharacterRemoving", "CharacterAppearanceLoaded", "Chatted", "Idled", "OnTeleport" },
	methods = {
		LoadCharacter = function(self) load_character(self) end,
		LoadCharacterAsync = function(self) load_character(self) end,
		LoadCharacterWithHumanoidDescription = function(self) load_character(self) end,
		GetMouse = function() return LOCAL_MOUSE end,
		Kick = function(self, msg)
			EXPORT.warn("Player kicked: " .. tostring(msg or ""))
			local c = DATA[self].p.Character
			if c then destroy_instance(c) end
		end,
		DistanceFromCharacter = function(self, point)
			local c = DATA[self].p.Character
			local head = c and find_child_named(DATA[c], "Head")
			if not head then return 0 end
			return vmag(part_cframe(head, DATA[head]).Position - point)
		end,
		IsInGroup = function() return false end,
		GetRankInGroup = function() return 0 end,
		GetRoleInGroup = function() return "Guest" end,
		IsFriendsWith = function() return false end,
		GetFriendsOnline = function() return {} end,
		HasAppearanceLoaded = function() return true end,
		ClearCharacterAppearance = function() end,
		GetJoinData = function() return {} end,
		RequestStreamAroundAsync = function() end,
		GetNetworkPing = function() return 0 end,
		IsVerified = function() return false end,
		SetSuperSafeChat = function() end,
		GetUnder13 = function() return false end,
	},
})

service("Players", {
	props = {
		LocalPlayer = { readonly = true, get = function() return LOCAL_PLAYER end },
		localPlayer = { readonly = true, get = function() return LOCAL_PLAYER end },
		CharacterAutoLoads = { default = true, type = "bool" },
		RespawnTime = { default = 5, type = "number" },
		MaxPlayers = { default = 1, type = "int", readonly = true },
		PreferredPlayers = { default = 1, type = "int", readonly = true },
		BubbleChat = { default = true, type = "bool" },
		ClassicChat = { default = false, type = "bool" },
		UseStrafingAnimations = { default = false, type = "bool" },
	},
	events = { "PlayerAdded", "PlayerRemoving", "PlayerMembershipChanged" },
	methods = {
		GetPlayers = function() return table.clone(PLAYERS_LIST) end,
		GetPlayerFromCharacter = function(_, model)
			if not model then return nil end
			return player_from_character(model)
		end,
		GetPlayerByUserId = function(_, id)
			for _, p in PLAYERS_LIST do if DATA[p].p.UserId == id then return p end end
			return nil
		end,
		GetNameFromUserIdAsync = function(_, id) return "Player" .. tostring(id) end,
		GetUserIdFromNameAsync = function() return 1 end,
		GetUserThumbnailAsync = function() return "rbxasset://textures/ui/GuiImagePlaceholder.png", true end,
		GetCharacterAppearanceAsync = function() return new_instance("Model") end,
		GetHumanoidDescriptionFromUserId = function() return new_instance("HumanoidDescription") end,
		GetFriendsAsync = function() return make_pages({ {} }) end,
		BanAsync = function() end,
		UnbanAsync = function() end,
		CreateHumanoidModelFromDescription = function() local m = build_r6("Character", CF_IDENTITY) return m end,
		CreateHumanoidModelFromUserId = function() local m = build_r6("Character", CF_IDENTITY) return m end,
	},
})

local starter_player_props = {
	CharacterWalkSpeed = { default = 16, type = "number" },
	CharacterJumpPower = { default = 50, type = "number" },
	CharacterJumpHeight = { default = 7.2, type = "number" },
	CharacterUseJumpPower = { default = false, type = "bool" },
	CharacterMaxSlopeAngle = { default = 89, type = "number" },
	CameraMaxZoomDistance = { default = 128, type = "number" },
	CameraMinZoomDistance = { default = 0.5, type = "number" },
	CameraMode = { default = function() return Enum.CameraMode.Classic end, type = "Enum:CameraMode" },
	AutoJumpEnabled = { default = true, type = "bool" },
	EnableMouseLockOption = { default = true, type = "bool" },
	HealthDisplayDistance = { default = 100, type = "number" },
	NameDisplayDistance = { default = 100, type = "number" },
	LoadCharacterAppearance = { default = true, type = "bool" },
	UserEmotesEnabled = { default = true, type = "bool" },
	DevComputerMovementMode = { default = function() return Enum.DevComputerMovementMode.UserChoice end, type = "Enum:DevComputerMovementMode" },
	DevTouchMovementMode = { default = function() return Enum.DevTouchMovementMode.UserChoice end, type = "Enum:DevTouchMovementMode" },
	DevCameraOcclusionMode = { default = function() return Enum.DevCameraOcclusionMode.Zoom end, type = "Enum:DevCameraOcclusionMode" },
	DevComputerCameraMovementMode = { default = function() return Enum.DevComputerCameraMovementMode.UserChoice end, type = "Enum:DevComputerCameraMovementMode" },
	CharacterBreakJointsOnDeath = { default = true, type = "bool" },
	AllowCustomAnimations = { default = true, type = "bool" },
	GameSettingsAssetIDFace = { default = 0, type = "number" },
	AvatarJointUpgrade = { default = "Default", type = "any" },
}
service("StarterPlayer", { props = starter_player_props })
defclass("StarterPlayerScripts", "Instance", { creatable = false })
defclass("StarterCharacterScripts", "StarterPlayerScripts", { creatable = false })
defclass("PlayerScripts", "Instance", { creatable = false })
service("StarterPack", {})
service("StarterGui", {
	props = {
		ShowDevelopmentGui = { default = true, type = "bool" },
		ResetPlayerGuiOnSpawn = { default = true, type = "bool" },
		ScreenOrientation = { default = "LandscapeSensor", type = "any" },
		RtlTextSupport = { default = "Default", type = "any" },
	},
	methods = {
		SetCoreGuiEnabled = function() end,
		GetCoreGuiEnabled = function() return true end,
		SetCore = function() end,
		GetCore = function() return nil end,
	},
})
defclass("PlayerGui", "Instance", {
	creatable = false,
	props = { ScreenOrientation = { default = "LandscapeSensor", type = "any" }, SelectionImageObject = { default = nil, type = "Instance" } },
	methods = { GetTopbarTransparency = function() return 0.5 end, SetTopbarTransparency = function() end },
})

-------------------------------------------------------------------- stub services

local function stub(name, methods, props)
	service(name, { loose = true, methods = methods or {}, props = props or {}, events = { "PromptPurchaseFinished",
		"PromptGamePassPurchaseFinished", "PromptProductPurchaseFinished", "MessageOut", "Error" } })
end
local function falsy() return false end
local function noop() end
stub("ReplicatedStorage")
stub("ReplicatedFirst", { RemoveDefaultLoadingScreen = noop, SetDefaultLoadingGuiEnabled = noop, IsFinishedReplicating = function() return true end })
stub("ServerScriptService", nil, { LoadStringEnabled = { default = false, type = "bool" } })
stub("ServerStorage")
stub("SoundService", { PlayLocalSound = noop, SetListener = noop, GetListener = function() return nil end },
	{ AmbientReverb = any("NoReverb"), DistanceFactor = any(3.33), DopplerScale = any(1), RolloffScale = any(1), RespectFilteringEnabled = any(true) })
stub("Chat", { Chat = function(_, part, msg) EXPORT.print("[Chat] " .. tostring(msg)) end,
	FilterStringForBroadcast = function(_, s) return s end, FilterStringAsync = function(_, s) return s end,
	CanUserChatAsync = function() return true end, CanUsersChatAsync = function() return true end,
	RegisterChatCallback = noop })
stub("TextChatService", { CanUserChatAsync = function() return true end, DisplayBubble = noop })
stub("MarketplaceService", { PromptPurchase = noop, PromptGamePassPurchase = noop, PromptProductPurchase = noop,
	PromptPremiumPurchase = noop, PromptBundlePurchase = noop, PromptSubscriptionPurchase = noop,
	UserOwnsGamePassAsync = falsy, PlayerOwnsAsset = falsy, PlayerOwnsBundle = falsy, IsPlayerSubscribed = falsy,
	GetProductInfo = function() return { Name = "", Description = "", PriceInRobux = 0, IsForSale = false, Creator = { Name = "", Id = 0 } } end,
	GetDeveloperProductsAsync = function() return make_pages({ {} }) end })
stub("TeleportService", { Teleport = function() EXPORT.warn("TeleportService is not available offline") end,
	TeleportAsync = function() EXPORT.warn("TeleportService is not available offline") end,
	TeleportToPlaceInstance = noop, TeleportToPrivateServer = noop, ReserveServer = function() return "", "" end,
	GetLocalPlayerTeleportData = function() return nil end, SetTeleportGui = noop, GetArrivingTeleportGui = function() return nil end })
stub("BadgeService", { AwardBadge = function() return true end, UserHasBadgeAsync = falsy, GetBadgeInfoAsync = function() return { Name = "", IsEnabled = true } end })
stub("GroupService", { GetGroupInfoAsync = function() return { Name = "", Id = 0, Roles = {} } end, GetGroupsAsync = function() return {} end })
stub("TextService", {
	GetTextSize = function(_, text, size) return Vector2.new(#tostring(text) * size * 0.5, size) end,
	FilterStringAsync = function(_, s) return { GetNonChatStringForBroadcastAsync = function() return s end,
		GetNonChatStringForUserAsync = function() return s end, GetChatForUserAsync = function() return s end } end,
	GetTextBoundsAsync = function(_, params) return Vector2.new(#tostring(params.Text or "") * (params.Size or 14) * 0.5, params.Size or 14) end,
})
stub("LocalizationService", { GetTranslatorForPlayerAsync = function() return { Translate = function(_, _, s) return s end, FormatByKey = function(_, k) return k end } end,
	GetCountryRegionForPlayerAsync = function() return "US" end }, { RobloxLocaleId = any("en-us"), SystemLocaleId = any("en-us") })
stub("GuiService", { GetGuiInset = function() return Vector2.new(0, 36), Vector2.new(0, 0) end, IsTenFootInterface = falsy,
	SetMenuIsOpen = noop, CloseInspectMenu = noop, InspectPlayerFromUserId = noop }, { MenuIsOpen = any(false), SelectedObject = any(nil), AutoSelectGuiEnabled = any(true), TopbarInset = any(nil) })
stub("ContentProvider", { PreloadAsync = function(_, list, cb) if cb then for _, a in list do cb(tostring(a)) end end end,
	GetAssetFetchStatus = function() return nil end }, { RequestQueueSize = any(0) })
stub("InsertService", { LoadAsset = function() error("InsertService:LoadAsset is not available offline", 2) end })
stub("AssetService", { CreateEditableMesh = function() error("not available", 2) end })
stub("PolicyService", { GetPolicyInfoForPlayerAsync = function() return { ArePaidRandomItemsRestricted = false, AllowedExternalLinkReferences = {}, IsSubjectToChinaPolicies = false, IsPaidItemTradingAllowed = true } end })
stub("SocialService", { PromptGameInvite = noop, CanSendGameInviteAsync = falsy })
stub("VRService", nil, { VREnabled = any(false) })
stub("HapticService", { IsVibrationSupported = falsy, SetMotor = noop, IsMotorSupported = falsy })
stub("AnalyticsService", { LogEconomyEvent = noop, LogFunnelStepEvent = noop, LogOnboardingFunnelStepEvent = noop, LogProgressionEvent = noop, LogCustomEvent = noop })
stub("ProximityPromptService", nil, { Enabled = any(true), MaxPromptsVisible = any(16) })
stub("ScriptContext")
stub("LogService", { GetLogHistory = function() return {} end, ClearOutput = noop })
stub("TestService", { Check = function(_, c, d) if not c then EXPORT.warn("Check failed: " .. tostring(d)) end end, Message = function(_, m) EXPORT.print(m) end })
stub("Stats", { GetTotalMemoryUsageMb = function() return gcinfo() / 1024 end, GetMemoryUsageMbForTag = function() return 0 end },
	{ HeartbeatTimeMs = any(16), PhysicsStepTimeMs = any(2) })
stub("AvatarEditorService")
stub("UserService", { GetUserInfosByUserIdsAsync = function() return {} end })
stub("VoiceChatService", { IsVoiceEnabledForUserIdAsync = falsy })
stub("ExperienceNotificationService", { CanPromptOptInAsync = falsy, PromptOptIn = noop })
stub("CaptureService")
stub("SafetyService")
stub("StyleService")
stub("NetworkClient")
stub("NetworkServer")
stub("PlayerEmulatorService")
stub("StudioService")
stub("Selection", { Get = function() return {} end, Set = noop })
stub("ChangeHistoryService", { SetWaypoint = noop })
stub("ControllerService")
stub("KeyframeSequenceProvider", { RegisterKeyframeSequence = function() return "" end, GetKeyframeSequenceAsync = function() return new_instance("KeyframeSequence") end })
stub("MaterialService")
stub("CoreGui")

-------------------------------------------------------------------- misc data classes

loose_class("Decal", "Instance", { Texture = "", Color3 = Color3.new(1, 1, 1), Transparency = 0, ZIndex = 1, Face = Enum.NormalId.Front, LocalTransparencyModifier = 0 })
loose_class("Texture", "Decal", { StudsPerTileU = 2, StudsPerTileV = 2, OffsetStudsU = 0, OffsetStudsV = 0 })
loose_class("SurfaceAppearance", "Instance", { ColorMap = "", NormalMap = "" })
loose_class("DataModelMesh", "Instance", { Scale = vec(1, 1, 1), Offset = ZERO, VertexColor = vec(1, 1, 1) }, { abstract = true })
loose_class("SpecialMesh", "DataModelMesh", { MeshType = Enum.MeshType.Head, MeshId = "", TextureId = "" })
loose_class("FileMesh", "DataModelMesh", { MeshId = "", TextureId = "" })
loose_class("BlockMesh", "DataModelMesh", {})
loose_class("CylinderMesh", "DataModelMesh", {})
loose_class("CharacterMesh", "Instance", { MeshId = 0, BodyPart = Enum.BodyPart.Head })
loose_class("Clothing", "Instance", { Color3 = Color3.new(1, 1, 1) }, { abstract = true })
loose_class("Shirt", "Clothing", { ShirtTemplate = "" })
loose_class("Pants", "Clothing", { PantsTemplate = "" })
loose_class("ShirtGraphic", "Instance", { Graphic = "", Color3 = Color3.new(1, 1, 1) })

local BODY_COLOR_PARTS = { HeadColor3 = "Head", TorsoColor3 = "Torso", LeftArmColor3 = "Left Arm", RightArmColor3 = "Right Arm",
	LeftLegColor3 = "Left Leg", RightLegColor3 = "Right Leg" }
local bc_props = {}
for prop, limb in BODY_COLOR_PARTS do
	bc_props[prop] = { default = function() return Color3.fromRGB(245, 205, 48) end, type = "Color3", changed = function(self, d, c)
		local model = d.parent
		local part = model and find_child_named(DATA[model], limb)
		if part then part.Color = c end
	end }
end
defclass("BodyColors", "Instance", { props = bc_props, ancestry = function(self, d)
	local model = d.parent
	if not model then return end
	for prop, limb in BODY_COLOR_PARTS do
		local part = find_child_named(DATA[model], limb)
		if part then part.Color = d.p[prop] end
	end
end })

local sound_events = { "Played", "Ended", "Stopped", "Paused", "Resumed", "Loaded", "DidLoop" }
defclass("Sound", "Instance", {
	loose = true,
	props = {
		SoundId = { default = "", type = "string" }, Volume = { default = 0.5, type = "number" },
		Looped = { default = false, type = "bool" }, PlaybackSpeed = { default = 1, type = "number" },
		Pitch = { default = 1, type = "number" }, TimePosition = { default = 0, type = "number" },
		TimeLength = { default = 0, type = "number", readonly = true },
		Playing = { default = false, type = "bool" }, IsPlaying = { readonly = true, get = function(_, d) return d.p.Playing end },
		IsPaused = { readonly = true, get = function(_, d) return not d.p.Playing end },
		IsLoaded = { readonly = true, get = function() return true end },
		PlayOnRemove = { default = false, type = "bool" }, RollOffMaxDistance = { default = 10000, type = "number" },
		RollOffMinDistance = { default = 10, type = "number" }, SoundGroup = { default = nil, type = "Instance" },
		PlaybackLoudness = { readonly = true, get = function() return 0 end },
		RollOffMode = { default = function() return Enum.RollOffMode.Inverse end, type = "Enum:RollOffMode" },
	},
	events = sound_events,
	methods = {
		Play = function(self)
			local d = DATA[self]
			d.p.Playing = true
			d.play_id = (d.play_id or 0) + 1
			local id = d.play_id
			fire_event(d, "Played", d.p.SoundId)
			if not d.p.Looped then
				-- No audio backend for rbxassetid: end shortly so waits complete.
				task.delay(0.1, function()
					if d.play_id == id and d.p.Playing then d.p.Playing = false fire_event(d, "Ended", d.p.SoundId) end
				end)
			end
		end,
		Stop = function(self) local d = DATA[self] d.p.Playing = false d.p.TimePosition = 0 fire_event(d, "Stopped", d.p.SoundId) end,
		Pause = function(self) local d = DATA[self] d.p.Playing = false fire_event(d, "Paused", d.p.SoundId) end,
		Resume = function(self) local d = DATA[self] d.p.Playing = true fire_event(d, "Resumed", d.p.SoundId) end,
	},
})
loose_class("SoundGroup", "Instance", { Volume = 0.5 })
for _, n in { "EchoSoundEffect", "ReverbSoundEffect", "EqualizerSoundEffect", "ChorusSoundEffect", "CompressorSoundEffect",
	"DistortionSoundEffect", "FlangeSoundEffect", "PitchShiftSoundEffect", "TremoloSoundEffect" } do
	loose_class(n, "Instance", { Enabled = true, Priority = 0 })
end
for _, n in { "AudioPlayer", "AudioEmitter", "AudioListener", "AudioDeviceOutput", "Wire" } do loose_class(n, "Instance", {}) end

loose_class("Light", "Instance", { Brightness = 1, Color = Color3.new(1, 1, 1), Enabled = true, Shadows = false }, { abstract = true })
loose_class("PointLight", "Light", { Range = 8 })
loose_class("SpotLight", "Light", { Range = 16, Angle = 90, Face = Enum.NormalId.Front })
loose_class("SurfaceLight", "Light", { Range = 16, Angle = 90, Face = Enum.NormalId.Front })
loose_class("ParticleEmitter", "Instance", { Enabled = true, Rate = 20, Lifetime = EXPORT.NumberRange.new(5, 10),
	Speed = EXPORT.NumberRange.new(5), Texture = "rbxasset://textures/particles/sparkles_main.dds", LightEmission = 0,
	Color = EXPORT.ColorSequence.new(Color3.new(1, 1, 1)), Size = EXPORT.NumberSequence.new(1), Transparency = EXPORT.NumberSequence.new(0),
	SpreadAngle = Vector2.new(0, 0), Acceleration = ZERO, Drag = 0, LockedToPart = false, TimeScale = 1, ZOffset = 0,
	Rotation = EXPORT.NumberRange.new(0), RotSpeed = EXPORT.NumberRange.new(0), EmissionDirection = Enum.NormalId.Top, Brightness = 1,
	Squash = EXPORT.NumberSequence.new(0), Orientation = Enum.ParticleOrientation.FacingCamera, Shape = "Box" },
	{ methods = { Emit = function() end, Clear = function() end } })
loose_class("Trail", "Instance", { Enabled = true, Lifetime = 2, Attachment0 = nil, Attachment1 = nil, Color = EXPORT.ColorSequence.new(Color3.new(1, 1, 1)), Transparency = EXPORT.NumberSequence.new(0), FaceCamera = false, WidthScale = EXPORT.NumberSequence.new(1), Texture = "", LightEmission = 0, MinLength = 0.1, MaxLength = 0 },
	{ methods = { Clear = function() end } })
loose_class("Beam", "Instance", { Enabled = true, Attachment0 = nil, Attachment1 = nil, Color = EXPORT.ColorSequence.new(Color3.new(1, 1, 1)), Transparency = EXPORT.NumberSequence.new(0.5), Width0 = 1, Width1 = 1, CurveSize0 = 0, CurveSize1 = 0, FaceCamera = false, Segments = 10, Texture = "", TextureSpeed = 1, LightEmission = 0 },
	{ methods = { SetTextureOffset = function() end } })
loose_class("Fire", "Instance", { Enabled = true, Size = 5, Heat = 9, Color = Color3.fromRGB(236, 139, 70), SecondaryColor = Color3.fromRGB(139, 80, 55), TimeScale = 1 })
loose_class("Smoke", "Instance", { Enabled = true, Size = 1, Opacity = 0.5, RiseVelocity = 1, Color = Color3.new(1, 1, 1), TimeScale = 1 })
loose_class("Sparkles", "Instance", { Enabled = true, SparkleColor = Color3.fromRGB(144, 25, 255), TimeScale = 1 })
loose_class("Highlight", "Instance", { Enabled = true, Adornee = nil, FillColor = Color3.fromRGB(255, 0, 0), FillTransparency = 0.5,
	OutlineColor = Color3.new(1, 1, 1), OutlineTransparency = 0, DepthMode = Enum.HighlightDepthMode.AlwaysOnTop })
for _, n in { "SelectionBox", "SelectionSphere", "BoxHandleAdornment", "SphereHandleAdornment", "CylinderHandleAdornment",
	"ConeHandleAdornment", "LineHandleAdornment", "ImageHandleAdornment", "WireframeHandleAdornment", "Handles", "ArcHandles", "SurfaceSelection" } do
	loose_class(n, "Instance", { Adornee = nil, Color3 = Color3.new(0, 0, 1), Transparency = 0, Visible = true, Size = vec(1, 1, 1), AlwaysOnTop = false, ZIndex = 0, CFrame = CF_IDENTITY })
end
loose_class("Dialog", "Instance", { InitialPrompt = "", GoodbyeDialog = "", InUse = false, Purpose = "Help", Tone = "Neutral", ConversationDistance = 25 }, { events = { "DialogChoiceSelected" } })
loose_class("DialogChoice", "Instance", { UserDialog = "", ResponseDialog = "", GoodbyeDialog = "" })
loose_class("WrapLayer", "Instance", {})
loose_class("WrapTarget", "Instance", {})
loose_class("Script Analysis", "Instance", {})
loose_class("Hint", "Instance", { Text = "" })
loose_class("Message", "Instance", { Text = "" })
loose_class("Flag", "Instance", {})
loose_class("SurfaceGuiBase", "Instance", {}, { abstract = true })
loose_class("TouchTransmitter", "Instance", {})
loose_class("Status", "Model", {})
loose_class("FloorWire", "Instance", {})
loose_class("Keyframe Marker", "Instance", {})
loose_class("KeyframeMarker", "Instance", { Value = "" })
loose_class("StringValueLegacy", "Instance", {})
loose_class("LocalizationTable", "Instance", { SourceLocaleId = "en-us" }, { methods = { GetTranslator = function() return { Translate = function(_, _, s) return s end } end, SetEntries = function() end, GetEntries = function() return {} end } })
loose_class("TextChannel", "Instance", {}, { methods = { DisplaySystemMessage = function(_, m) EXPORT.print("[System] " .. tostring(m)) end, SendAsync = function(_, m) EXPORT.print("[Chat] " .. tostring(m)) end } })

-------------------------------------------------------------------- DataModel

defclass("ServiceProvider", "Instance", { abstract = true })
defclass("DataModel", "ServiceProvider", {
	creatable = false,
	props = {
		PlaceId = { default = 0, type = "number", readonly = true },
		GameId = { default = 0, type = "number", readonly = true },
		JobId = { default = "", type = "string", readonly = true },
		PlaceVersion = { default = 1, type = "int", readonly = true },
		CreatorId = { default = 0, type = "number", readonly = true },
		CreatorType = { default = function() return Enum.CreatorType.User end, type = "Enum:CreatorType", readonly = true },
		PrivateServerId = { default = "", type = "string", readonly = true },
		PrivateServerOwnerId = { default = 0, type = "number", readonly = true },
		Workspace = { readonly = true, get = function() return WORKSPACE end },
		workspace = { readonly = true, get = function() return WORKSPACE end },
		Genre = { default = "All", type = "any" },
	},
	events = { "Loaded", "Close", "ServiceAdded", "ServiceRemoving", "GraphicsQualityChangeRequest" },
	methods = {
		GetService = function(self, name)
			local found = SERVICES[name]
			if found then return found end
			local cls = CLASSES[name]
			if not cls or not cls.service then error("'" .. tostring(name) .. "' is not a valid Service name", 2) end
			local s = new_instance(name)
			DATA[s].p.Name = name
			SERVICES[name] = s
			set_parent(s, DATA[s], self)
			DATA[s].locked = true
			return s
		end,
		FindService = function(self, name) return SERVICES[name] end,
		IsLoaded = function() return true end,
		BindToClose = function(_, fn) table.insert(CLOSE_HANDLERS, fn) end,
		GetJobsInfo = function() return {} end,
		GetObjects = function() return {} end,
		SetPlaceId = function() end,
		SetUniverseId = function() end,
		Shutdown = function() native.quit(0) end,
		GetMessage = function() return "" end,
		IsGearTypeAllowed = function() return true end,
	},
})
SERVICES = {}
CLOSE_HANDLERS = {}
CLASSES.DataModel.methods.service = CLASSES.DataModel.methods.GetService
