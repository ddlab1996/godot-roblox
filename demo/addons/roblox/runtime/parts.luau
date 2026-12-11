--!nocheck
-- BaseParts are Godot rigid bodies. Welded parts become one compound body
-- (an "assembly", as on Roblox) rooted at the anchored part, the
-- HumanoidRootPart, or the largest part.

local native = native
local vec = vector.create
local DATA = DATA
local ZERO = vec(0, 0, 0)

BODY_PART = {}      -- native body id -> part proxy
WORLD_PARTS = {}    -- part proxy -> true while a descendant of Workspace
JOINTS = {}         -- joint proxy -> true
local assemblies_dirty = false

function mark_assemblies() assemblies_dirty = true end

local function cf_args(c) return table.unpack(c, 1, 12) end
local function read_cf(d) return cf_raw(native.body_get_cframe(d.body)) end

local function shape_index(d)
	local cn = d.cls.name
	if cn == "WedgePart" then return 3 end
	if cn == "Part" or cn == "SpawnLocation" or cn == "Seat" or cn == "VehicleSeat" then
		local s = d.p.Shape
		if s == Enum.PartType.Ball then return 1 end
		if s == Enum.PartType.Cylinder then return 2 end
		if s == Enum.PartType.Wedge then return 3 end
	end
	return 0
end

local function apply_shape(d)
	native.body_set_shape(d.body, shape_index(d), d.p.Size)
end

local function apply_transparency(d)
	local t = d.p.Transparency
	local m = d.p.LocalTransparencyModifier or 0
	native.body_set_transparency(d.body, 1 - (1 - t) * (1 - m))
end

local function apply_physical(d)
	local pp = d.p.CustomPhysicalProperties
	if pp then native.body_set_physical(d.body, pp.Friction, pp.Elasticity)
	else native.body_set_material(d.body, d.p.Material.Name) end
end

local offset_queue = {}

local function refresh_offsets(root)
	local rd = DATA[root]
	if not rd or not rd.members or rd.destroyed then return end
	local offsets = { [root] = CF_IDENTITY }
	local queue = { root }
	while #queue > 0 do
		local p = table.remove(queue, 1)
		for j in DATA[p].joints do
			local jd = DATA[j]
			if jd.active then
				local other = jd.p.Part0 == p and jd.p.Part1 or jd.p.Part0
				if other and not offsets[other] and (DATA[other].root == root) then
					offsets[other] = joint_relation(j, jd, p, offsets[p])
					table.insert(queue, other)
				end
			end
		end
	end
	for _, m in rd.members do
		local off = offsets[m]
		if off then
			local md = DATA[m]
			md.offset = off
			native.body_set_offset(md.body, table.unpack(off, 1, 12))
		end
	end
end

function ensure_assemblies()
	if assemblies_dirty then rebuild_assemblies() end
	if next(offset_queue) then
		local q = offset_queue
		offset_queue = {}
		for root in q do refresh_offsets(root) end
	end
end

-- A joint's C0/C1/Transform moved: re-pose its assembly in place if possible.
function joint_frame_changed(self, d)
	local p0, p1 = d.p.Part0, d.p.Part1
	if assemblies_dirty or not d.active or not p0 or not p1 then mark_assemblies() return end
	local r0, r1 = DATA[p0].root or p0, DATA[p1].root or p1
	if r0 == r1 then offset_queue[r0] = true else mark_assemblies() end
end

local function get_cframe(self, d)
	ensure_assemblies()
	return read_cf(d)
end
local function set_cframe(self, d, c)
	ensure_assemblies()
	native.body_set_cframe(d.body, cf_args(c))
	notify_changed(self, d, "CFrame")
	notify_changed(self, d, "Position")
end
part_cframe = get_cframe
set_part_cframe = set_cframe

local function deg(r) return math.deg(r) end

local function volume(d)
	local s = d.p.Size
	local idx = shape_index(d)
	if idx == 1 then local r = math.min(s.X, s.Y, s.Z) / 2 return 4.18879 * r * r * r end
	if idx == 2 then local r = math.min(s.Y, s.Z) / 2 return math.pi * r * r * s.X end
	if idx == 3 then return s.X * s.Y * s.Z / 2 end
	return s.X * s.Y * s.Z
end

local function part_density(d)
	local pp = d.p.CustomPhysicalProperties
	return pp and pp.Density or 0.7
end

function root_of(part)
	ensure_assemblies()
	local d = DATA[part]
	return d.root or part
end

local function surface(n) return { default = function() return Enum.SurfaceType.Smooth end, type = "Enum:SurfaceType" } end

defclass("PVInstance", "Instance", {
	abstract = true,
	props = {
		Origin = { readonly = true, get = function(self) return self:GetPivot() end },
	},
	methods = {},
})

defclass("BasePart", "PVInstance", {
	abstract = true,
	props = {
		Size = { default = vec(4, 1, 2), type = "Vector3",
			changed = function(self, d, v)
				d.p.Size = vector.max(v, vec(0.001, 0.001, 0.001))
				apply_shape(d)
			end },
		CFrame = { type = "CFrame", get = get_cframe, set = set_cframe },
		CoordinateFrame = { type = "CFrame", get = get_cframe, set = set_cframe, clone = false },
		Position = { type = "Vector3", clone = false,
			get = function(self, d) local c = get_cframe(self, d) return vec(c[1], c[2], c[3]) end,
			set = function(self, d, p)
				local c = get_cframe(self, d)
				set_cframe(self, d, cf_raw(p.X, p.Y, p.Z, table.unpack(c, 4, 12)))
			end },
		position = { type = "Vector3", clone = false,
			get = function(self, d) return read_cf(d).Position end,
			set = function(self, d, p) self.Position = p end },
		Orientation = { type = "Vector3", clone = false,
			get = function(self, d)
				local x, y, z = get_cframe(self, d):ToOrientation()
				return vec(deg(x), deg(y), deg(z))
			end,
			set = function(self, d, o)
				local c = get_cframe(self, d)
				local r = CFrame.fromOrientation(math.rad(o.X), math.rad(o.Y), math.rad(o.Z))
				set_cframe(self, d, cf_raw(c[1], c[2], c[3], table.unpack(r, 4, 12)))
			end },
		Rotation = { type = "Vector3", clone = false,
			get = function(self, d)
				local x, y, z = get_cframe(self, d):ToEulerAnglesXYZ()
				return vec(deg(x), deg(y), deg(z))
			end,
			set = function(self, d, o)
				local c = get_cframe(self, d)
				local r = CFrame.Angles(math.rad(o.X), math.rad(o.Y), math.rad(o.Z))
				set_cframe(self, d, cf_raw(c[1], c[2], c[3], table.unpack(r, 4, 12)))
			end },
		PivotOffset = { default = function() return CF_IDENTITY end, type = "CFrame" },
		Color = { default = function() return Color3.fromRGB(163, 162, 165) end, type = "Color3",
			changed = function(_, d, c) native.body_set_color(d.body, c.R, c.G, c.B) end },
		Color3uint8 = { type = "Color3", clone = false, get = function(self) return self.Color end, set = function(self, _, c) self.Color = c end },
		BrickColor = { type = "BrickColor", clone = false,
			get = function(_, d) return BrickColor.new(d.p.Color) end,
			set = function(self, d, b) set_prop(self, d, "Color", b.Color) notify_changed(self, d, "BrickColor") end },
		Transparency = { default = 0, type = "number", changed = function(_, d) apply_transparency(d) end },
		LocalTransparencyModifier = { default = 0, type = "number", clone = false, changed = function(_, d) apply_transparency(d) end },
		Reflectance = { default = 0, type = "number" },
		Anchored = { default = false, type = "bool",
			changed = function(_, d, v)
				native.body_set_anchored(d.body, v)
				if next(d.joints) then mark_assemblies() end
			end },
		CanCollide = { default = true, type = "bool", changed = function(_, d, v) native.body_set_cancollide(d.body, v) end },
		CanTouch = { default = true, type = "bool" },
		CanQuery = { default = true, type = "bool" },
		CastShadow = { default = true, type = "bool" },
		Locked = { default = false, type = "bool" },
		Massless = { default = false, type = "bool" },
		RootPriority = { default = 0, type = "int" },
		Material = { default = function() return Enum.Material.Plastic end, type = "Enum:Material",
			changed = function(_, d) apply_physical(d) end },
		MaterialVariant = { default = "", type = "string" },
		CustomPhysicalProperties = { default = nil, type = "PhysicalProperties?", changed = function(_, d) apply_physical(d) end },
		CurrentPhysicalProperties = { readonly = true, get = function(_, d) return d.p.CustomPhysicalProperties or PhysicalProperties.new(d.p.Material) end },
		CollisionGroup = { default = "Default", type = "string" },
		CollisionGroupId = { default = 0, type = "int" },
		EnableFluidForces = { default = true, type = "bool" },
		AudioCanCollide = { default = true, type = "bool" },
		TopSurface = surface(), BottomSurface = surface(), LeftSurface = surface(), RightSurface = surface(),
		FrontSurface = surface(), BackSurface = surface(),
		AssemblyLinearVelocity = { type = "Vector3", clone = false,
			get = function(_, d) return native.body_get_vel(d.body) end,
			set = function(_, d, v) native.body_set_vel(d.body, v) end },
		AssemblyAngularVelocity = { type = "Vector3", clone = false,
			get = function(_, d) return native.body_get_angvel(d.body) end,
			set = function(_, d, v) native.body_set_angvel(d.body, v) end },
		Velocity = { type = "Vector3", clone = false,
			get = function(_, d) return native.body_get_vel(d.body) end,
			set = function(_, d, v) native.body_set_vel(d.body, v) end },
		RotVelocity = { type = "Vector3", clone = false,
			get = function(_, d) return native.body_get_angvel(d.body) end,
			set = function(_, d, v) native.body_set_angvel(d.body, v) end },
		Mass = { readonly = true, get = function(_, d) return volume(d) * part_density(d) end },
		AssemblyMass = { readonly = true, get = function(_, d) ensure_assemblies() return native.body_mass(d.body) end },
		AssemblyRootPart = { readonly = true, get = function(self) return root_of(self) end },
		AssemblyCenterOfMass = { readonly = true, get = function(self) return DATA[root_of(self)].cls.props.Position.get(root_of(self), DATA[root_of(self)]) end },
		CenterOfMass = { readonly = true, get = function(self, d) return read_cf(d).Position end },
		ExtentsSize = { readonly = true, get = function(_, d) return d.p.Size end },
		ReceiveAge = { readonly = true, get = function() return 0 end },
		ResizeIncrement = { readonly = true, get = function() return 1 end },
		Elasticity = { default = 0.5, type = "number" },
		Friction = { default = 0.3, type = "number" },
	},
	events = {
		{ "Touched", function(_, d, n) d.touch_listeners = n; native.body_watch_touch(d.body, n > 0 or (d.untouch_listeners or 0) > 0) end },
		{ "TouchEnded", function(_, d, n) d.untouch_listeners = n; native.body_watch_touch(d.body, n > 0 or (d.touch_listeners or 0) > 0) end },
		"LocalSimulationTouched", "OutfitChanged", "StoppedTouching",
	},
	init = function(self, d)
		d.joints = {}
		d.body = native.body_new(0, d.p.Size)
		BODY_PART[d.body] = self
		native.body_set_color(d.body, d.p.Color.R, d.p.Color.G, d.p.Color.B)
		apply_shape(d)
	end,
	ancestry = function(self, d)
		if d.destroyed_body then return end
		local was = WORLD_PARTS[self] ~= nil
		if d.in_world ~= was then
			WORLD_PARTS[self] = d.in_world or nil
			native.body_set_in_world(d.body, d.in_world)
			if next(d.joints) then mark_assemblies() end
		end
	end,
	destroyed = function(self, d)
		WORLD_PARTS[self] = nil
		if next(d.joints) or d.root or d.members then mark_assemblies() end
		ensure_assemblies()
		BODY_PART[d.body] = nil
		native.body_free(d.body)
		d.destroyed_body = true
		d.body = -1
	end,
	methods = {
		GetPivot = function(self) return get_cframe(self, DATA[self]) * DATA[self].p.PivotOffset end,
		PivotTo = function(self, c) set_cframe(self, DATA[self], c * DATA[self].p.PivotOffset:Inverse()) end,
		GetMass = function(self) return volume(DATA[self]) * part_density(DATA[self]) end,
		GetRootPart = function(self) return root_of(self) end,
		IsGrounded = function(self)
			local root = root_of(self)
			for _, p in assembly_parts(root) do if DATA[p].p.Anchored then return true end end
			return false
		end,
		GetConnectedParts = function(self, recursive)
			local out = {}
			for _, p in assembly_parts(root_of(self)) do if p ~= self or recursive then table.insert(out, p) end end
			return out
		end,
		GetJoints = function(self)
			local out = {}
			for j in DATA[self].joints do table.insert(out, j) end
			return out
		end,
		GetTouchingParts = function(self)
			local d = DATA[self]
			local out = {}
			local c = read_cf(d)
			local ids = native.overlap_box(c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9], c[10], c[11], c[12], d.p.Size)
			for _, id in ids do
				local p = BODY_PART[id]
				if p and p ~= self and DATA[p].p.CanTouch then table.insert(out, p) end
			end
			return out
		end,
		ApplyImpulse = function(self, v) native.body_impulse(DATA[self].body, v) end,
		ApplyImpulseAtPosition = function(self, v, pos) native.body_impulse(DATA[self].body, v, pos) end,
		ApplyAngularImpulse = function(self, v) native.body_angular_impulse(DATA[self].body, v) end,
		GetVelocityAtPosition = function(self, pos)
			local d = DATA[self]
			local root = root_of(self)
			local com = read_cf(DATA[root]).Position
			return native.body_get_vel(d.body) + vector.cross(native.body_get_angvel(d.body), pos - com)
		end,
		BreakJoints = function(self)
			for j in table.clone(DATA[self].joints) do j:Destroy() end
		end,
		MakeJoints = function() end,
		SetNetworkOwner = function() end,
		GetNetworkOwner = function() return nil end,
		SetNetworkOwnershipAuto = function() end,
		GetNetworkOwnershipAuto = function() return true end,
		CanSetNetworkOwner = function() return true end,
		CanCollideWith = function() return true end,
		GetNoCollisionConstraints = function() return {} end,
		GetClosestPointOnSurface = function(self, p)
			local c = read_cf(DATA[self])
			local h = DATA[self].p.Size / 2
			local l = c:PointToObjectSpace(p)
			return c * vector.clamp(l, -h, h)
		end,
		Resize = function(self, normal, delta)
			local d = DATA[self]
			local n = Vector3.FromNormalId(normal)
			local grow = vector.abs(n) * delta
			local c = read_cf(d)
			d.cls.props.Size.changed(self, d, d.p.Size + grow)
			set_prop(self, d, "Size", d.p.Size + ZERO, true)
			set_cframe(self, d, c * CFrame.new(n * delta / 2))
			return true
		end,
		SubtractAsync = function(self) return self:Clone() end,
		UnionAsync = function(self) return self:Clone() end,
		IntersectAsync = function(self) return self:Clone() end,
	},
})

defclass("FormFactorPart", "BasePart", { abstract = true, props = { FormFactor = { default = function() return Enum.FormFactor.Custom end, type = "Enum:FormFactor" } } })
defclass("Part", "FormFactorPart", {
	props = {
		Shape = { default = function() return Enum.PartType.Block end, type = "Enum:PartType",
			changed = function(self, d, v)
				if v == Enum.PartType.Ball then
					local s = math.min(d.p.Size.X, d.p.Size.Y, d.p.Size.Z)
					d.p.Size = vec(s, s, s)
				end
				apply_shape(d)
			end },
	},
})
defclass("WedgePart", "FormFactorPart", {})
defclass("CornerWedgePart", "BasePart", {})
defclass("TrussPart", "BasePart", { props = { Style = { default = function() return Enum.Style.AlternatingSupports end, type = "Enum:Style" } },
	init = function(_, d) d.p.Size = vec(2, 2, 2) apply_shape(d) end })
defclass("SpawnLocation", "Part", {
	props = {
		Enabled = { default = true, type = "bool" },
		Neutral = { default = true, type = "bool" },
		AllowTeamChangeOnTouch = { default = false, type = "bool" },
		Duration = { default = 10, type = "int" },
		TeamColor = { default = function() return BrickColor.new("Medium stone grey") end, type = "BrickColor" },
	},
	init = function(_, d) d.p.Size = vec(12, 1, 12) d.p.Anchored = true native.body_set_anchored(d.body, true) apply_shape(d) end,
})
defclass("Seat", "Part", {
	props = {
		Disabled = { default = false, type = "bool" },
		Occupant = { default = nil, type = "Instance", readonly = true },
	},
	methods = { Sit = function(self, hum) seat_humanoid(self, hum) end },
	init = function(_, d) d.p.Size = vec(2, 1, 2) apply_shape(d) end,
})
defclass("VehicleSeat", "BasePart", {
	props = {
		Disabled = { default = false, type = "bool" },
		Occupant = { default = nil, type = "Instance", readonly = true },
		Throttle = { default = 0, type = "int" }, Steer = { default = 0, type = "int" },
		ThrottleFloat = { default = 0, type = "number" }, SteerFloat = { default = 0, type = "number" },
		MaxSpeed = { default = 25, type = "number" }, Torque = { default = 10, type = "number" },
		TurnSpeed = { default = 1, type = "number" }, HeadsUpDisplay = { default = true, type = "bool" },
		Shape = { default = function() return Enum.PartType.Block end, type = "Enum:PartType" },
	},
	methods = { Sit = function(self, hum) seat_humanoid(self, hum) end },
	init = function(_, d) d.p.Size = vec(4, 1, 2) apply_shape(d) end,
})
defclass("MeshPart", "BasePart", {
	props = {
		MeshId = { default = "", type = "string" }, MeshContent = { default = "", type = "any" },
		TextureID = { default = "", type = "string" }, TextureContent = { default = "", type = "any" },
		DoubleSided = { default = false, type = "bool" },
		RenderFidelity = { default = function() return Enum.RenderFidelity.Automatic end, type = "Enum:RenderFidelity" },
		CollisionFidelity = { default = function() return Enum.CollisionFidelity.Default end, type = "Enum:CollisionFidelity" },
		MeshSize = { readonly = true, get = function(_, d) return d.p.Size end },
		HasJointOffset = { default = false, type = "bool" }, HasSkinnedMesh = { default = false, type = "bool" },
	},
})
defclass("PartOperation", "BasePart", { props = { UsePartColor = { default = false, type = "bool" },
	RenderFidelity = { default = function() return Enum.RenderFidelity.Automatic end, type = "Enum:RenderFidelity" },
	CollisionFidelity = { default = function() return Enum.CollisionFidelity.Default end, type = "Enum:CollisionFidelity" },
	SmoothingAngle = { default = 0, type = "number" }, TriangleCount = { readonly = true, get = function() return 12 end } } })
defclass("UnionOperation", "PartOperation", {})
defclass("NegateOperation", "PartOperation", {})
defclass("IntersectOperation", "PartOperation", {})

-------------------------------------------------------------------- Model

local function model_parts(self)
	local out = {}
	for_each_descendant(self, function(x)
		if class_is_a(DATA[x].cls, "BasePart") then table.insert(out, x) end
	end)
	return out
end
model_parts_of = model_parts

local function bounds(parts, frame)
	local inv = frame and frame:Inverse() or CF_IDENTITY
	local mn, mx = vec(math.huge, math.huge, math.huge), vec(-math.huge, -math.huge, -math.huge)
	for _, p in parts do
		local d = DATA[p]
		local c = inv * read_cf(d)
		local h = d.p.Size / 2
		for sx = -1, 1, 2 do
			for sy = -1, 1, 2 do
				for sz = -1, 1, 2 do
					local corner = c * vec(h.X * sx, h.Y * sy, h.Z * sz)
					mn = vector.min(mn, corner)
					mx = vector.max(mx, corner)
				end
			end
		end
	end
	if mn.X == math.huge then return frame or CF_IDENTITY, ZERO end
	local center = (mn + mx) / 2
	return (frame or CF_IDENTITY) * CFrame.new(center), mx - mn
end

local function model_pivot(self)
	local d = DATA[self]
	local pp = d.p.PrimaryPart
	if pp and DATA[pp].parent and self:IsAncestorOf(pp) then return read_cf(DATA[pp]) * DATA[pp].p.PivotOffset end
	if d.pivot then return d.pivot end
	local c = bounds(model_parts(self))
	return c
end

local function pivot_to(self, target)
	ensure_assemblies()
	local current = model_pivot(self)
	local delta = target * current:Inverse()
	local parts = model_parts(self)
	local frames = {}
	for i, p in parts do frames[i] = read_cf(DATA[p]) end
	-- Move each assembly once via its root so welded parts stay rigid.
	local moved = {}
	for i, p in parts do
		local root = DATA[p].root or p
		if not moved[root] then
			moved[root] = true
			local rd = DATA[root]
			if root == p then
				native.body_set_cframe(rd.body, cf_args(delta * frames[i]))
			else
				native.body_set_cframe(rd.body, cf_args(delta * read_cf(rd)))
			end
		end
	end
	local d = DATA[self]
	if d.pivot then d.pivot = delta * d.pivot end
end

defclass("Model", "PVInstance", {
	props = {
		PrimaryPart = { default = nil, type = "Instance" },
		WorldPivot = { type = "CFrame", get = model_pivot, set = function(self, d, c) d.pivot = c end },
		LevelOfDetail = { default = 0, type = "any" },
		ModelStreamingMode = { default = function() return Enum.ModelStreamingMode.Default end, type = "Enum:ModelStreamingMode" },
		Scale = { readonly = true, get = function() return 1 end },
	},
	methods = {
		GetPivot = model_pivot,
		PivotTo = pivot_to,
		SetPrimaryPartCFrame = function(self, c)
			if not DATA[self].p.PrimaryPart then error("Model:SetPrimaryPartCFrame() failed because no PrimaryPart has been set, or the PrimaryPart no longer exists. Please set Model.PrimaryPart before using this.", 2) end
			pivot_to(self, c * DATA[DATA[self].p.PrimaryPart].p.PivotOffset)
		end,
		GetPrimaryPartCFrame = function(self)
			local pp = DATA[self].p.PrimaryPart
			return pp and read_cf(DATA[pp]) or nil
		end,
		MoveTo = function(self, pos)
			local c = model_pivot(self)
			pivot_to(self, cf_raw(pos.X, pos.Y, pos.Z, table.unpack(c, 4, 12)))
		end,
		TranslateBy = function(self, v) pivot_to(self, model_pivot(self) + v) end,
		GetBoundingBox = function(self)
			local parts = model_parts(self)
			local frame = model_pivot(self)
			return bounds(parts, cf_raw(frame[1], frame[2], frame[3], table.unpack(frame, 4, 12)))
		end,
		GetExtentsSize = function(self)
			local _, size = bounds(model_parts(self), model_pivot(self))
			return size
		end,
		GetModelCFrame = function(self) return (bounds(model_parts(self))) end,
		GetModelSize = function(self) local _, s = bounds(model_parts(self)) return s end,
		BreakJoints = function(self) for _, p in model_parts(self) do p:BreakJoints() end end,
		MakeJoints = function() end,
		GetScale = function() return 1 end,
		ScaleTo = function() end,
		AddPersistentPlayer = function() end,
		RemovePersistentPlayer = function() end,
		GetPersistentPlayers = function() return {} end,
	},
})
defclass("WorldModel", "Model", {})
defclass("Accoutrement", "Model", { props = { AttachmentPoint = { default = function() return CF_IDENTITY end, type = "CFrame" } } })
defclass("Accessory", "Accoutrement", { props = { AccessoryType = { default = function() return Enum.AccessoryType.Unknown end, type = "Enum:AccessoryType" } } })
defclass("Hat", "Accoutrement", {})

-------------------------------------------------------------------- Attachments

function attachment_world(att)
	local d = DATA[att]
	local parent = d.parent
	if parent and class_is_a(DATA[parent].cls, "BasePart") then
		return read_cf(DATA[parent]) * d.p.CFrame
	end
	return d.p.CFrame
end

local function axis_frame(axis, secondary, pos)
	local x = vunit(axis)
	local y = vunit(secondary - x * vector.dot(secondary, x))
	if vector.magnitude(y) == 0 then y = vec(0, 1, 0) end
	return CFrame.fromMatrix(pos, x, y)
end

defclass("Attachment", "Instance", {
	props = {
		CFrame = { default = function() return CF_IDENTITY end, type = "CFrame" },
		Position = { type = "Vector3", clone = false,
			get = function(_, d) return d.p.CFrame.Position end,
			set = function(self, d, p) set_prop(self, d, "CFrame", cf_raw(p.X, p.Y, p.Z, table.unpack(d.p.CFrame, 4, 12)), true) end },
		Orientation = { type = "Vector3", clone = false,
			get = function(_, d) local x, y, z = d.p.CFrame:ToOrientation() return vec(math.deg(x), math.deg(y), math.deg(z)) end,
			set = function(self, d, o)
				local p = d.p.CFrame.Position
				set_prop(self, d, "CFrame", CFrame.new(p) * CFrame.fromOrientation(math.rad(o.X), math.rad(o.Y), math.rad(o.Z)), true)
			end },
		Axis = { type = "Vector3", clone = false,
			get = function(_, d) return d.p.CFrame.RightVector end,
			set = function(self, d, a) set_prop(self, d, "CFrame", axis_frame(a, d.p.CFrame.UpVector, d.p.CFrame.Position), true) end },
		SecondaryAxis = { type = "Vector3", clone = false,
			get = function(_, d) return d.p.CFrame.UpVector end,
			set = function(self, d, a) set_prop(self, d, "CFrame", axis_frame(d.p.CFrame.RightVector, a, d.p.CFrame.Position), true) end },
		WorldCFrame = { type = "CFrame", clone = false,
			get = function(self) return attachment_world(self) end,
			set = function(self, d, c)
				local parent = d.parent
				local base = (parent and class_is_a(DATA[parent].cls, "BasePart")) and read_cf(DATA[parent]) or CF_IDENTITY
				set_prop(self, d, "CFrame", base:Inverse() * c, true)
			end },
		WorldPosition = { type = "Vector3", clone = false, get = function(self) return attachment_world(self).Position end,
			set = function(self, d, p) local w = attachment_world(self) self.WorldCFrame = cf_raw(p.X, p.Y, p.Z, table.unpack(w, 4, 12)) end },
		WorldOrientation = { readonly = true, get = function(self) local x, y, z = attachment_world(self):ToOrientation() return vec(math.deg(x), math.deg(y), math.deg(z)) end },
		WorldAxis = { readonly = true, get = function(self) return attachment_world(self).RightVector end },
		WorldSecondaryAxis = { readonly = true, get = function(self) return attachment_world(self).UpVector end },
		Visible = { default = false, type = "bool" },
	},
	methods = {
		GetConstraints = function(self)
			local out = {}
			for c in CONSTRAINTS do
				local cd = DATA[c]
				if cd.p.Attachment0 == self or cd.p.Attachment1 == self then table.insert(out, c) end
			end
			return out
		end,
	},
})
defclass("Bone", "Attachment", { props = { Transform = { default = function() return CF_IDENTITY end, type = "CFrame" } } })

-------------------------------------------------------------------- joints

local function joint_parts_changed(self, d)
	for _, key in { "_p0", "_p1" } do
		local old = d[key]
		if old and DATA[old] then DATA[old].joints[self] = nil end
	end
	d._p0, d._p1 = d.p.Part0, d.p.Part1
	if d._p0 then DATA[d._p0].joints[self] = true end
	if d._p1 then DATA[d._p1].joints[self] = true end
	mark_assemblies()
end

local function joint_dirty() mark_assemblies() end

local joint_props = {
	Part0 = { default = nil, type = "Instance", changed = function(self, d) d.offset = nil joint_parts_changed(self, d) end },
	Part1 = { default = nil, type = "Instance", changed = function(self, d) d.offset = nil joint_parts_changed(self, d) end },
	Enabled = { default = true, type = "bool", changed = joint_dirty },
	Active = { readonly = true, get = function(self, d) ensure_assemblies() return d.active == true end },
}

local function joint_init(self, d) JOINTS[self] = true end
local function joint_destroyed(self, d)
	JOINTS[self] = nil
	if d._p0 and DATA[d._p0] then DATA[d._p0].joints[self] = nil end
	if d._p1 and DATA[d._p1] then DATA[d._p1].joints[self] = nil end
	mark_assemblies()
end
local function joint_after_clone(self, d) joint_parts_changed(self, d) end

local function merge(a, b)
	local out = {}
	for k, v in a do out[k] = v end
	for k, v in b do out[k] = v end
	return out
end

local jcls = defclass("JointInstance", "Instance", {
	abstract = true,
	props = merge(joint_props, {
		C0 = { default = function() return CF_IDENTITY end, type = "CFrame", changed = function(s, d) joint_frame_changed(s, d) end },
		C1 = { default = function() return CF_IDENTITY end, type = "CFrame", changed = function(s, d) joint_frame_changed(s, d) end },
	}),
	init = joint_init,
	ancestry = joint_dirty,
	destroyed = joint_destroyed,
})
jcls.after_clone = joint_after_clone
for _, n in { "Weld", "Snap", "ManualWeld", "ManualGlue", "Glue", "Rotate", "RotateP", "RotateV" } do defclass(n, "JointInstance", {}) end
defclass("Motor", "JointInstance", { props = {
	MaxVelocity = { default = 0, type = "number" }, DesiredAngle = { default = 0, type = "number" },
	CurrentAngle = { default = 0, type = "number", changed = function(s, d) joint_frame_changed(s, d) end },
} })
defclass("Motor6D", "Motor", { props = {
	Transform = { default = function() return CF_IDENTITY end, type = "CFrame", changed = function(s, d) joint_frame_changed(s, d) end, clone = false },
	ChildName = { default = "", type = "string" }, ParentName = { default = "", type = "string" },
} })
CLASSES.Motor.after_clone = joint_after_clone
CLASSES.Motor6D.after_clone = joint_after_clone

local wc = defclass("WeldConstraint", "Instance", {
	props = joint_props,
	init = joint_init,
	ancestry = joint_dirty,
	destroyed = joint_destroyed,
})
wc.after_clone = joint_after_clone
local ncc = defclass("NoCollisionConstraint", "Instance", { props = joint_props, init = joint_init, ancestry = joint_dirty, destroyed = joint_destroyed })
ncc.after_clone = joint_after_clone
ncc.nonrigid = true

function joint_relation(j, jd, from, cf_from)
	-- Returns the CFrame of the other part given `from`'s CFrame.
	local p0, p1 = jd.p.Part0, jd.p.Part1
	if jd.cls.name == "WeldConstraint" then
		local off = jd.offset
		if from == p0 then return cf_mul(cf_from, off) end
		return cf_mul(cf_from, cf_inverse(off))
	end
	local c0, c1 = jd.p.C0, jd.p.C1
	local t = jd.p.Transform
	if jd.cls.name == "Motor" and jd.p.CurrentAngle ~= 0 then t = CFrame.Angles(0, 0, jd.p.CurrentAngle) end
	if from == p0 then
		local m = cf_mul(cf_from, c0)
		if t then m = cf_mul(m, t) end
		return cf_mul(m, cf_inverse(c1))
	end
	local m = cf_mul(cf_from, c1)
	if t then m = cf_mul(m, cf_inverse(t)) end
	return cf_mul(m, cf_inverse(c0))
end

local function joint_active(j, jd)
	if jd.cls.nonrigid or not jd.p.Enabled or not jd.in_world and not jd.in_game then return false end
	if jd.destroyed then return false end
	local p0, p1 = jd.p.Part0, jd.p.Part1
	if not p0 or not p1 or p0 == p1 then return false end
	return WORLD_PARTS[p0] and WORLD_PARTS[p1] or false
end

function assembly_parts(root)
	local d = DATA[root]
	local out = { root }
	if d.members then for _, m in d.members do table.insert(out, m) end end
	return out
end

function rebuild_assemblies()
	assemblies_dirty = false
	-- Snapshot world frames before anything is re-rooted.
	local frames = {}
	local adj = {}
	local involved = {}
	for j in JOINTS do
		local jd = DATA[j]
		local active = joint_active(j, jd)
		jd.active = active
		if active then
			local p0, p1 = jd.p.Part0, jd.p.Part1
			if jd.cls.name == "WeldConstraint" and not jd.offset then
				jd.offset = cf_inverse(read_cf(DATA[p0])) * read_cf(DATA[p1])
			end
			adj[p0] = adj[p0] or {}
			adj[p1] = adj[p1] or {}
			table.insert(adj[p0], { j, p1 })
			table.insert(adj[p1], { j, p0 })
			involved[p0], involved[p1] = true, true
		end
	end
	-- Parts that were in an assembly before must also be revisited.
	for p in WORLD_PARTS do
		local d = DATA[p]
		if d.root or d.members then involved[p] = true end
	end
	for p in involved do
		if DATA[p].body >= 0 then frames[p] = read_cf(DATA[p]) end
	end

	local visited = {}
	local plan = {} -- part -> { root, offset }
	for start in involved do
		if not visited[start] and frames[start] then
			local comp = {}
			local queue = { start }
			visited[start] = true
			while #queue > 0 do
				local p = table.remove(queue)
				table.insert(comp, p)
				for _, e in adj[p] or {} do
					local q = e[2]
					if not visited[q] and frames[q] then
						visited[q] = true
						table.insert(queue, q)
					end
				end
			end
			-- Root: anchored part, then HumanoidRootPart, then RootPriority, then size.
			local root, best = comp[1], -math.huge
			for _, p in comp do
				local d = DATA[p]
				local s = d.p.Size
				local score = s.X * s.Y * s.Z * 0.001 + d.p.RootPriority * 1000
				if d.p.Name == "HumanoidRootPart" then score += 1e6 end
				if d.p.Anchored then score += 1e9 end
				if score > best then root, best = p, score end
			end
			local cf = { [root] = frames[root] }
			local q2 = { root }
			while #q2 > 0 do
				local p = table.remove(q2, 1)
				for _, e in adj[p] or {} do
					local j, other = e[1], e[2]
					if not cf[other] then
						cf[other] = joint_relation(j, DATA[j], p, cf[p])
						table.insert(q2, other)
					end
				end
			end
			local inv = cf_inverse(cf[root])
			plan[root] = { nil }
			for _, p in comp do
				if p ~= root then plan[p] = { root, cf_mul(inv, cf[p]) } end
			end
		end
	end

	-- Detach parts whose root changed, then attach to the new roots.
	for p, entry in plan do
		local d = DATA[p]
		if d.root and d.root ~= entry[1] then
			native.body_detach(d.body)
			if DATA[d.root] and DATA[d.root].members then
				local list = DATA[d.root].members
				local idx = table.find(list, p)
				if idx then table.remove(list, idx) end
			end
			d.root = nil
		end
	end
	for p, entry in plan do
		local d = DATA[p]
		local root = entry[1]
		if root then
			local rd = DATA[root]
			rd.members = rd.members or {}
			if d.root ~= root then table.insert(rd.members, p) end
			d.root = root
			d.offset = entry[2]
			native.body_attach(d.body, rd.body, cf_args(entry[2]))
		else
			if d.members and #d.members == 0 then d.members = nil end
		end
	end
	-- Parts no longer in any assembly.
	for p in WORLD_PARTS do
		local d = DATA[p]
		if not plan[p] and d.root then
			native.body_detach(d.body)
			d.root = nil
		end
		if not plan[p] and d.members then
			d.members = nil
		end
	end
	for p in involved do
		local d = DATA[p]
		if d.members then
			for i = #d.members, 1, -1 do
				if DATA[d.members[i]].root ~= p then table.remove(d.members, i) end
			end
			if #d.members == 0 then d.members = nil end
		end
	end
	on_assemblies_rebuilt()
end

function on_assemblies_rebuilt() end

-------------------------------------------------------------------- Terrain

local TERRAIN_COLORS = {
	Grass = Color3.fromRGB(106, 127, 63), Sand = Color3.fromRGB(143, 126, 95), Rock = Color3.fromRGB(102, 108, 111),
	Water = Color3.fromRGB(12, 84, 92), Snow = Color3.fromRGB(195, 199, 218), Mud = Color3.fromRGB(58, 46, 36),
	Ground = Color3.fromRGB(102, 92, 59), Asphalt = Color3.fromRGB(115, 123, 107), Basalt = Color3.fromRGB(30, 30, 37),
	Slate = Color3.fromRGB(63, 127, 107), Ice = Color3.fromRGB(129, 194, 224), Brick = Color3.fromRGB(138, 86, 62),
	Concrete = Color3.fromRGB(127, 102, 63), Glacier = Color3.fromRGB(101, 176, 234), LeafyGrass = Color3.fromRGB(115, 132, 74),
	Limestone = Color3.fromRGB(206, 173, 148), Salt = Color3.fromRGB(198, 189, 181), Sandstone = Color3.fromRGB(137, 90, 71),
	CrackedLava = Color3.fromRGB(232, 156, 74), Pavement = Color3.fromRGB(148, 148, 140), WoodPlanks = Color3.fromRGB(139, 109, 79),
	Cobblestone = Color3.fromRGB(132, 123, 90),
}

local function terrain_fill(self, shape, cframe, size, material)
	if material == Enum.Material.Air then return end
	local p = new_instance("Part")
	local d = DATA[p]
	set_prop(p, d, "Anchored", true)
	if shape ~= Enum.PartType.Block then set_prop(p, d, "Shape", shape) end
	set_prop(p, d, "Size", size)
	set_prop(p, d, "Material", material)
	set_prop(p, d, "Color", DATA[self].material_colors[material.Name] or TERRAIN_COLORS[material.Name] or Color3.fromRGB(106, 127, 63))
	if material == Enum.Material.Water then
		set_prop(p, d, "Transparency", 0.4)
		set_prop(p, d, "CanCollide", false)
	end
	set_cframe(p, d, cframe)
	d.p.Name = "TerrainCell"
	set_parent(p, d, self)
	table.insert(DATA[self].cells, p)
end

defclass("Terrain", "BasePart", {
	creatable = false,
	props = {
		WaterColor = { default = function() return Color3.fromRGB(12, 84, 92) end, type = "Color3" },
		WaterReflectance = { default = 1, type = "number" }, WaterTransparency = { default = 0.3, type = "number" },
		WaterWaveSize = { default = 0.15, type = "number" }, WaterWaveSpeed = { default = 10, type = "number" },
		Decoration = { default = false, type = "bool" }, GrassLength = { default = 0.7, type = "number" },
		MaxExtents = { readonly = true, get = function() return EXPORT.Region3.new(vec(-1e5, -1e5, -1e5), vec(1e5, 1e5, 1e5)) end },
	},
	init = function(self, d)
		d.cells = {}
		d.material_colors = {}
		native.body_set_anchored(d.body, true)
		native.body_set_cancollide(d.body, false)
		native.body_set_transparency(d.body, 1)
		d.p.Anchored, d.p.CanCollide, d.p.Transparency, d.p.Size = true, false, 1, vec(0.001, 0.001, 0.001)
		apply_shape(d)
	end,
	methods = {
		FillBlock = function(self, c, size, m) terrain_fill(self, Enum.PartType.Block, c, size, m) end,
		FillBall = function(self, center, r, m) terrain_fill(self, Enum.PartType.Ball, CFrame.new(center), vec(r * 2, r * 2, r * 2), m) end,
		FillCylinder = function(self, c, h, r, m) terrain_fill(self, Enum.PartType.Cylinder, c * CFrame.Angles(0, 0, math.pi / 2), vec(h, r * 2, r * 2), m) end,
		FillWedge = function(self, c, size, m) terrain_fill(self, Enum.PartType.Wedge, c, size, m) end,
		FillRegion = function(self, region, _, m) terrain_fill(self, Enum.PartType.Block, region.CFrame, region.Size, m) end,
		Clear = function(self)
			for _, p in DATA[self].cells do p:Destroy() end
			DATA[self].cells = {}
		end,
		GetMaterialColor = function(self, m) return DATA[self].material_colors[m.Name] or TERRAIN_COLORS[m.Name] or Color3.new(0.5, 0.5, 0.5) end,
		SetMaterialColor = function(self, m, c) DATA[self].material_colors[m.Name] = c end,
		ReadVoxels = function() return {}, {} end,
		WriteVoxels = function() end,
		ReplaceMaterial = function() end,
		CellCenterToWorld = function(_, x, y, z) return vec(x * 4 + 2, y * 4 + 2, z * 4 + 2) end,
		WorldToCell = function(_, p) return vector.floor(p / 4) end,
		WorldToCellPreferSolid = function(_, p) return vector.floor(p / 4) end,
		CopyRegion = function() return nil end,
		PasteRegion = function() end,
	},
})

-------------------------------------------------------------------- Explosion

defclass("Explosion", "Instance", {
	props = {
		Position = { default = ZERO, type = "Vector3" },
		BlastRadius = { default = 4, type = "number" },
		BlastPressure = { default = 500000, type = "number" },
		DestroyJointRadiusPercent = { default = 1, type = "number" },
		ExplosionType = { default = function() return Enum.ExplosionType.Craters end, type = "Enum:ExplosionType" },
		Visible = { default = true, type = "bool" },
		TimeScale = { default = 1, type = "number" },
	},
	events = { "Hit" },
	ancestry = function(self, d)
		if not d.in_world or d.exploded then return end
		d.exploded = true
		task.defer(function()
			local pos, r = d.p.Position, d.p.BlastRadius
			local hit_assemblies = {}
			for _, id in native.overlap_sphere(pos, r) do
				local part = BODY_PART[id]
				if part and not DATA[part].destroyed then
					local pd = DATA[part]
					local ppos = read_cf(pd).Position
					local dist = vector.magnitude(ppos - pos)
					fire_event(d, "Hit", part, dist)
					if dist <= r * d.p.DestroyJointRadiusPercent then
						for j in table.clone(pd.joints) do
							local jd = DATA[j]
							if jd and not jd.destroyed and (jd.cls.name ~= "WeldConstraint" or true) then destroy_instance(j) end
						end
					end
					local root = pd.root or part
					if not DATA[root].p.Anchored and not hit_assemblies[root] then
						hit_assemblies[root] = true
						local dir = vunit(ppos - pos + vec(0, 0.5, 0))
						local strength = d.p.BlastPressure / 5000 * (1 - math.min(dist / r, 1) * 0.5)
						native.body_set_vel(pd.body, native.body_get_vel(pd.body) + dir * strength)
					end
				end
			end
			if d.p.Visible then explosion_effect(pos, r) end
			task.wait(1)
			if not d.destroyed then destroy_instance(self) end
		end)
	end,
})

function explosion_effect(pos, r)
	local p = new_instance("Part")
	local d = DATA[p]
	set_prop(p, d, "Shape", Enum.PartType.Ball)
	set_prop(p, d, "Size", vec(r, r, r))
	set_prop(p, d, "Anchored", true)
	set_prop(p, d, "CanCollide", false)
	set_prop(p, d, "CanQuery", false)
	set_prop(p, d, "CanTouch", false)
	set_prop(p, d, "Material", Enum.Material.Neon)
	set_prop(p, d, "Color", Color3.fromRGB(255, 150, 40))
	set_cframe(p, d, CFrame.new(pos))
	d.internal = true
	set_parent(p, d, WORKSPACE)
	task.spawn(function()
		for i = 1, 12 do
			local t = i / 12
			local s = r * (1 + t * 1.5)
			set_prop(p, d, "Size", vec(s, s, s))
			set_prop(p, d, "Transparency", t)
			task.wait(1 / 40)
		end
		destroy_instance(p)
	end)
end
