--!nocheck
-- Humanoid: a hovering, rotation-locked root that walks, jumps, dies and
-- drives the rest of the character through Motor6D joints.

local native = native
local vec = vector.create
local vdot, vmag = vector.dot, vector.magnitude
local DATA = DATA
local ZERO = vec(0, 0, 0)
local UP = vec(0, 1, 0)

HUMANOIDS = {}
local S = Enum.HumanoidStateType

local function character_of(hum) return DATA[hum].parent end

local function root_part(hum)
	local d = DATA[hum]
	local model = d.parent
	if not model then return nil end
	local md = DATA[model]
	local r = find_child_named(md, "HumanoidRootPart") or find_child_named(md, "Torso") or find_child_named(md, "UpperTorso")
	if r and class_is_a(DATA[r].cls, "BasePart") then return r end
	local pp = md.p.PrimaryPart
	return pp
end

local function set_state(hum, d, new)
	local old = d.state
	if old == new then return end
	if d.disabled_states[new] then return end
	d.state = new
	fire_event(d, "StateChanged", old, new)
	if new == S.Jumping then fire_event(d, "Jumping", true)
	elseif new == S.Freefall then fire_event(d, "FreeFalling", true)
	elseif new == S.Climbing then fire_event(d, "Climbing", 0)
	elseif new == S.GettingUp then fire_event(d, "GettingUp", true)
	elseif new == S.FallingDown then fire_event(d, "FallingDown", true)
	elseif new == S.PlatformStanding then fire_event(d, "PlatformStanding", true)
	elseif new == S.Ragdoll then fire_event(d, "Ragdoll", true)
	elseif new == S.Seated then fire_event(d, "Seated", true, d.p.SeatPart)
	end
	if old == S.Jumping then fire_event(d, "Jumping", false) end
	if old == S.Freefall then fire_event(d, "FreeFalling", false) end
	if old == S.Seated and new ~= S.Seated then fire_event(d, "Seated", false, nil) end
end

local function has_forcefield(hum)
	local model = character_of(hum)
	if not model then return false end
	for _, c in DATA[model].children do
		if DATA[c].cls.name == "ForceField" then return true end
	end
	return false
end

local function die(hum, d)
	if d.state == S.Dead then return end
	set_state(hum, d, S.Dead)
	d.state = S.Dead
	fire_event(d, "Died")
	local model = character_of(hum)
	if model and d.p.BreakJointsOnDeath then
		for_each_descendant(model, function(x)
			local xd = DATA[x]
			if class_is_a(xd.cls, "JointInstance") or xd.cls.name == "WeldConstraint" then
				if not (DATA[x].parent and DATA[DATA[x].parent].cls.name == "Tool") then destroy_instance(x) end
			end
		end)
	end
	local root = root_part(hum)
	if root then
		local rd = DATA[root]
		rd.locked_rotation = false
		native.body_lock_rotation(rd.body, false)
	end
end

defclass("Humanoid", "Instance", {
	props = {
		Health = { default = 100, type = "number",
			set = function(self, d, v)
				if d.state == S.Dead and v > 0 then return end
				v = math.clamp(v, 0, d.p.MaxHealth)
				if v == d.p.Health then return end
				d.p.Health = v
				notify_changed(self, d, "Health")
				fire_event(d, "HealthChanged", v)
				if v <= 0 then die(self, d) end
			end },
		MaxHealth = { default = 100, type = "number", changed = function(self, d, v)
			if d.p.Health > v then self.Health = v end
		end },
		WalkSpeed = { default = 16, type = "number" },
		JumpPower = { default = 50, type = "number" },
		JumpHeight = { default = 7.2, type = "number" },
		UseJumpPower = { default = true, type = "bool" },
		HipHeight = { default = 0, type = "number" },
		AutoRotate = { default = true, type = "bool" },
		AutoJumpEnabled = { default = true, type = "bool" },
		Jump = { default = false, type = "bool" },
		Sit = { default = false, type = "bool", changed = function(self, d, v)
			if not v and d.p.SeatPart then unseat(self) end
		end },
		PlatformStand = { default = false, type = "bool" },
		MoveDirection = { default = ZERO, type = "Vector3", readonly = true },
		WalkToPoint = { default = ZERO, type = "Vector3" },
		WalkToPart = { default = nil, type = "Instance" },
		TargetPoint = { default = ZERO, type = "Vector3" },
		RootPart = { readonly = true, get = function(self) return root_part(self) end },
		SeatPart = { default = nil, type = "Instance", readonly = true },
		FloorMaterial = { default = function() return Enum.Material.Air end, type = "Enum:Material", readonly = true },
		RigType = { default = function() return Enum.HumanoidRigType.R6 end, type = "Enum:HumanoidRigType" },
		DisplayName = { default = "", type = "string" },
		DisplayDistanceType = { default = function() return Enum.HumanoidDisplayDistanceType.Viewer end, type = "Enum:HumanoidDisplayDistanceType" },
		HealthDisplayType = { default = function() return Enum.HumanoidHealthDisplayType.DisplayWhenDamaged end, type = "Enum:HumanoidHealthDisplayType" },
		NameDisplayDistance = { default = 100, type = "number" },
		HealthDisplayDistance = { default = 100, type = "number" },
		NameOcclusion = { default = function() return Enum.NameOcclusion.OccludeAll end, type = "Enum:NameOcclusion" },
		BreakJointsOnDeath = { default = true, type = "bool" },
		RequiresNeck = { default = true, type = "bool" },
		MaxSlopeAngle = { default = 89, type = "number" },
		EvaluateStateMachine = { default = true, type = "bool" },
		CameraOffset = { default = ZERO, type = "Vector3" },
		CollisionType = { default = function() return Enum.HumanoidCollisionType.OuterBox end, type = "Enum:HumanoidCollisionType" },
		AutomaticScalingEnabled = { default = true, type = "bool" },
	},
	events = { "Died", "HealthChanged", "Running", "Jumping", "FreeFalling", "Climbing", "GettingUp", "FallingDown",
		"Seated", "PlatformStanding", "Ragdoll", "StateChanged", "StateEnabledChanged", "MoveToFinished", "Touched",
		"AnimationPlayed", "Swimming", "Strafing", "ApplyDescriptionFinished" },
	init = function(self, d)
		d.state = S.Running
		d.disabled_states = {}
		d.move_dir = ZERO
		d.air_time = 0
		d.since_jump = 1
		d.regen = 0
		HUMANOIDS[self] = true
	end,
	destroyed = function(self) HUMANOIDS[self] = nil end,
	methods = {
		Move = function(self, dir, relative)
			local d = DATA[self]
			if relative then
				local cam = CAMERA and part_free_camera_cframe()
				if cam then
					local look = cam.LookVector
					local forward = vunit(vec(look.X, 0, look.Z))
					local right = vunit(vec(cam.RightVector.X, 0, cam.RightVector.Z))
					dir = right * dir.X + forward * -dir.Z
				end
			end
			dir = vec(dir.X, 0, dir.Z)
			if vmag(dir) > 1 then dir = vunit(dir) end
			if vmag(dir) > 0.01 and d.walk_to then
				d.walk_to = nil
				fire_event(d, "MoveToFinished", false)
			end
			d.move_dir = dir
			if d.p.MoveDirection ~= dir then
				d.p.MoveDirection = dir
				notify_changed(self, d, "MoveDirection")
			end
		end,
		MoveTo = function(self, location, part)
			local d = DATA[self]
			if d.walk_to then fire_event(d, "MoveToFinished", false) end
			d.walk_to = location
			d.walk_part = part
			d.walk_offset = part and DATA[part] and part_cframe(part, DATA[part]):PointToObjectSpace(location) or nil
			d.walk_timer = 8
			d.p.WalkToPoint = location
			d.p.WalkToPart = part
		end,
		TakeDamage = function(self, amount)
			if has_forcefield(self) then return end
			self.Health = DATA[self].p.Health - amount
		end,
		ChangeState = function(self, state)
			local d = DATA[self]
			if state == S.Dead then self.Health = 0 return end
			if state == S.Jumping then d.p.Jump = true return end
			set_state(self, d, state)
			if state == S.Ragdoll or state == S.FallingDown or state == S.Physics then
				local root = root_part(self)
				if root then DATA[root].locked_rotation = false native.body_lock_rotation(DATA[root].body, false) end
				d.down_time = 0
			end
		end,
		GetState = function(self) return DATA[self].state end,
		SetStateEnabled = function(self, state, enabled)
			DATA[self].disabled_states[state] = not enabled or nil
			fire_event(DATA[self], "StateEnabledChanged", state, enabled)
		end,
		GetStateEnabled = function(self, state) return not DATA[self].disabled_states[state] end,
		GetMoveVelocity = function(self) return DATA[self].move_dir * DATA[self].p.WalkSpeed end,
		EquipTool = function(self, tool)
			local model = character_of(self)
			if model and tool then
				self:UnequipTools()
				tool.Parent = model
			end
		end,
		UnequipTools = function(self)
			local model = character_of(self)
			if not model then return end
			local player = player_from_character(model)
			for _, c in table.clone(DATA[model].children) do
				if DATA[c].cls.name == "Tool" then
					c.Parent = player and DATA[player].backpack or nil
				end
			end
		end,
		GetAccessories = function(self)
			local out = {}
			local model = character_of(self)
			if model then
				for _, c in DATA[model].children do
					if class_is_a(DATA[c].cls, "Accoutrement") then table.insert(out, c) end
				end
			end
			return out
		end,
		AddAccessory = function(self, acc) acc.Parent = character_of(self) end,
		RemoveAccessories = function(self) for _, a in self:GetAccessories() do a:Destroy() end end,
		GetLimb = function(_, part)
			local map = { Head = "Head", Torso = "Torso", ["Left Arm"] = "LeftArm", ["Right Arm"] = "RightArm", ["Left Leg"] = "LeftLeg", ["Right Leg"] = "RightLeg" }
			return Enum.Limb[map[DATA[part].p.Name] or "Unknown"]
		end,
		GetBodyPartR15 = function() return nil end,
		ApplyDescription = function(self) fire_event(DATA[self], "ApplyDescriptionFinished") end,
		ApplyDescriptionReset = function() end,
		GetAppliedDescription = function() return new_instance("HumanoidDescription") end,
		BuildRigFromAttachments = function() end,
		LoadAnimation = function(self, anim)
			local animator = self:FindFirstChildOfClass("Animator") or EXPORT.Instance.new("Animator", self)
			return animator:LoadAnimation(anim)
		end,
		GetPlayingAnimationTracks = function(self)
			local animator = self:FindFirstChildOfClass("Animator")
			return animator and animator:GetPlayingAnimationTracks() or {}
		end,
	},
})

defclass("HumanoidDescription", "Instance", { loose = true, props = {
	HeadColor = { default = function() return Color3.fromRGB(245, 205, 48) end, type = "Color3" },
	TorsoColor = { default = function() return Color3.fromRGB(13, 105, 172) end, type = "Color3" },
} })

-------------------------------------------------------------------- animation (scripted tracks are timed, not posed)

defclass("Animation", "Instance", { props = { AnimationId = { default = "", type = "string" } } })
defclass("KeyframeSequence", "Instance", { props = { Loop = { default = true, type = "bool" }, Priority = { default = function() return Enum.AnimationPriority.Action end, type = "Enum:AnimationPriority" } } })
defclass("Keyframe", "Instance", { props = { Time = { default = 0, type = "number" } } })
defclass("Pose", "Instance", { props = { CFrame = { default = function() return CF_IDENTITY end, type = "CFrame" }, Weight = { default = 1, type = "number" } } })

local track = defclass("AnimationTrack", "Instance", {
	creatable = false,
	props = {
		Animation = { default = nil, type = "Instance", readonly = true },
		IsPlaying = { default = false, type = "bool", readonly = true },
		Length = { default = 0, type = "number", readonly = true },
		Looped = { default = false, type = "bool" },
		Priority = { default = function() return Enum.AnimationPriority.Core end, type = "Enum:AnimationPriority" },
		Speed = { default = 1, type = "number", readonly = true },
		TimePosition = { default = 0, type = "number" },
		WeightCurrent = { default = 0, type = "number", readonly = true },
		WeightTarget = { default = 1, type = "number", readonly = true },
	},
	events = { "Stopped", "Ended", "DidLoop", "KeyframeReached" },
	methods = {
		Play = function(self, fade, weight, speed)
			local d = DATA[self]
			set_prop(self, d, "IsPlaying", true, true)
			if speed then set_prop(self, d, "Speed", speed, true) end
			set_prop(self, d, "WeightCurrent", weight or 1, true)
			d.play_id = (d.play_id or 0) + 1
			local id = d.play_id
			local animator = d.animator
			if animator then
				table.insert(DATA[animator].playing, self)
				fire_event(DATA[animator], "AnimationPlayed", self)
			end
			if not d.p.Looped then
				task.delay(math.max(d.p.Length, 0.25), function()
					if d.play_id == id and d.p.IsPlaying then self:Stop() fire_event(d, "Ended") end
				end)
			end
		end,
		Stop = function(self)
			local d = DATA[self]
			if not d.p.IsPlaying then return end
			set_prop(self, d, "IsPlaying", false, true)
			set_prop(self, d, "WeightCurrent", 0, true)
			local animator = d.animator
			if animator then
				local list = DATA[animator].playing
				local i = table.find(list, self)
				if i then table.remove(list, i) end
			end
			fire_event(d, "Stopped")
		end,
		AdjustSpeed = function(self, s) set_prop(self, DATA[self], "Speed", s or 1, true) end,
		AdjustWeight = function(self, w) set_prop(self, DATA[self], "WeightTarget", w or 1, true) end,
		GetMarkerReachedSignal = function(self, name) return signal_of(self, DATA[self], "KeyframeReached") end,
		GetTimeOfKeyframe = function() return 0 end,
	},
})

defclass("Animator", "Instance", {
	props = { PreferLodEnabled = { default = true, type = "bool" }, EvaluationThrottled = { default = false, type = "bool" } },
	events = { "AnimationPlayed" },
	init = function(_, d) d.playing = {} end,
	methods = {
		LoadAnimation = function(self, anim)
			if not anim then error("Argument 1 missing or nil", 2) end
			local t = new_instance("AnimationTrack")
			local td = DATA[t]
			td.p.Animation = anim
			td.p.Name = DATA[anim].p.Name
			td.animator = self
			if DATA[anim].cls.name == "KeyframeSequence" then td.p.Looped = DATA[anim].p.Loop end
			return t
		end,
		GetPlayingAnimationTracks = function(self) return table.clone(DATA[self].playing) end,
		StepAnimations = function() end,
		ApplyJointVelocities = function() end,
	},
})
defclass("AnimationController", "Instance", { methods = {
	LoadAnimation = function(self, anim)
		local animator = self:FindFirstChildOfClass("Animator") or EXPORT.Instance.new("Animator", self)
		return animator:LoadAnimation(anim)
	end,
} })

-------------------------------------------------------------------- seats

local SEAT_COOLDOWN = {}

function seat_humanoid(seat, hum)
	local sd, hd = DATA[seat], DATA[hum]
	if sd.p.Disabled or sd.p.Occupant or hd.state == S.Dead or hd.p.SeatPart then return end
	local root = root_part(hum)
	if not root then return end
	local weld = new_instance("Weld")
	local wd = DATA[weld]
	wd.p.Name = "SeatWeld"
	weld.Part0 = seat
	weld.Part1 = root
	weld.C0 = CFrame.new(0, sd.p.Size.Y / 2 + 1.5, 0)
	weld.C1 = CF_IDENTITY
	weld.Parent = seat
	set_prop(seat, sd, "Occupant", hum, true)
	set_prop(hum, hd, "SeatPart", seat, true)
	hd.p.Sit = true
	notify_changed(hum, hd, "Sit")
	set_state(hum, hd, S.Seated)
end

function unseat(hum)
	local hd = DATA[hum]
	local seat = hd.p.SeatPart
	if not seat then return end
	local sd = DATA[seat]
	local weld = find_child_named(sd, "SeatWeld")
	if weld then destroy_instance(weld) end
	set_prop(seat, sd, "Occupant", nil, true)
	set_prop(hum, hd, "SeatPart", nil, true)
	hd.p.Sit = false
	notify_changed(hum, hd, "Sit")
	SEAT_COOLDOWN[hum] = now() + 1
	set_state(hum, hd, S.Jumping)
	local root = root_part(hum)
	if root then native.body_set_vel(DATA[root].body, vec(0, 40, 0)) end
end

local function humanoid_from_part(part)
	local cur = DATA[part].parent
	while cur do
		local h = DATA[cur].cls.methods.FindFirstChildOfClass(cur, "Humanoid")
		if h then return h end
		cur = DATA[cur].parent
		if cur == WORKSPACE then return nil end
	end
	return nil
end
humanoid_of_part = humanoid_from_part

local function seat_init(self, d)
	signal_of(self, d, "Touched"):Connect(function(hit)
		local hum = humanoid_from_part(hit)
		if hum and (SEAT_COOLDOWN[hum] or 0) < now() then seat_humanoid(self, hum) end
	end)
end
CLASSES.Seat.init = seat_init
CLASSES.VehicleSeat.init = (function(old)
	return function(self, d)
		if old then old(self, d) end
		seat_init(self, d)
	end
end)(CLASSES.VehicleSeat.init)

-------------------------------------------------------------------- tools

defclass("BackpackItem", "Model", { abstract = true, props = { TextureId = { default = "", type = "string" } } })
defclass("Tool", "BackpackItem", {
	props = {
		RequiresHandle = { default = true, type = "bool" },
		CanBeDropped = { default = true, type = "bool" },
		ManualActivationOnly = { default = false, type = "bool" },
		Enabled = { default = true, type = "bool" },
		ToolTip = { default = "", type = "string" },
		Grip = { default = function() return CF_IDENTITY end, type = "CFrame", changed = function(self, d)
			local grip = d.grip_weld
			if grip and DATA[grip] and not DATA[grip].destroyed then grip.C1 = d.p.Grip end
		end },
		GripPos = { type = "Vector3", clone = false, get = function(_, d) return d.p.Grip.Position end,
			set = function(self, d, v) self.Grip = cf_raw(v.X, v.Y, v.Z, table.unpack(d.p.Grip, 4, 12)) end },
		GripForward = { type = "Vector3", clone = false, get = function(_, d) return -d.p.Grip.LookVector end, set = function() end },
		GripRight = { type = "Vector3", clone = false, get = function(_, d) return d.p.Grip.RightVector end, set = function() end },
		GripUp = { type = "Vector3", clone = false, get = function(_, d) return d.p.Grip.UpVector end, set = function() end },
	},
	events = { "Activated", "Deactivated", "Equipped", "Unequipped" },
	methods = {
		Activate = function(self) fire_event(DATA[self], "Activated") end,
		Deactivate = function(self) fire_event(DATA[self], "Deactivated") end,
	},
	ancestry = function(self, d)
		local parent = d.parent
		local hum = parent and DATA[parent].cls.methods.FindFirstChildOfClass(parent, "Humanoid")
		if hum and not d.equipped_to then
			d.equipped_to = parent
			local arm = find_child_named(DATA[parent], "Right Arm") or find_child_named(DATA[parent], "RightHand")
			local handle = find_child_named(d, "Handle")
			if arm and handle and class_is_a(DATA[handle].cls, "BasePart") then
				local w = new_instance("Weld")
				DATA[w].p.Name = "RightGrip"
				w.Part0 = arm
				w.Part1 = handle
				w.C0 = CFrame.new(0, -1, 0, 1, 0, 0, 0, 0, 1, 0, -1, 0)
				w.C1 = d.p.Grip
				w.Parent = arm
				d.grip_weld = w
			end
			task.defer(function() fire_event(d, "Equipped", LOCAL_MOUSE) end)
		elseif not hum and d.equipped_to then
			d.equipped_to = nil
			if d.grip_weld and not DATA[d.grip_weld].destroyed then destroy_instance(d.grip_weld) end
			d.grip_weld = nil
			task.defer(function() fire_event(d, "Unequipped") end)
		end
	end,
})
defclass("HopperBin", "BackpackItem", { props = { Active = { default = false, type = "bool" } }, events = { "Selected", "Deselected" } })
defclass("Backpack", "Instance", {})
defclass("ForceField", "Instance", { props = { Visible = { default = true, type = "bool" } } })

-------------------------------------------------------------------- character construction (R6)

local function cfr(...) return CFrame.new(...) end

local R6 = {
	{ "HumanoidRootPart", vec(2, 2, 1), nil, true },
	{ "Torso", vec(2, 2, 1), Color3.fromRGB(13, 105, 172), true },
	{ "Head", vec(2, 1, 1), Color3.fromRGB(245, 205, 48), true },
	{ "Left Arm", vec(1, 2, 1), Color3.fromRGB(245, 205, 48), false },
	{ "Right Arm", vec(1, 2, 1), Color3.fromRGB(245, 205, 48), false },
	{ "Left Leg", vec(1, 2, 1), Color3.fromRGB(164, 189, 71), false },
	{ "Right Leg", vec(1, 2, 1), Color3.fromRGB(164, 189, 71), false },
}
local R6_JOINTS = {
	{ "RootJoint", "HumanoidRootPart", "Torso", cfr(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0), cfr(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0) },
	{ "Neck", "Torso", "Head", cfr(0, 1, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0), cfr(0, -0.5, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0) },
	{ "Right Shoulder", "Torso", "Right Arm", cfr(1, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0), cfr(-0.5, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0) },
	{ "Left Shoulder", "Torso", "Left Arm", cfr(-1, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0), cfr(0.5, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0) },
	{ "Right Hip", "Torso", "Right Leg", cfr(1, -1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0), cfr(0.5, 1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0) },
	{ "Left Hip", "Torso", "Left Leg", cfr(-1, -1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0), cfr(-0.5, 1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0) },
}

function build_r6(name, at)
	local model = new_instance("Model")
	DATA[model].p.Name = name
	local parts = {}
	for _, spec in R6 do
		local p = new_instance("Part")
		local pd = DATA[p]
		pd.p.Name = spec[1]
		p.Size = spec[2]
		p.CanCollide = spec[4]
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if spec[3] then p.Color = spec[3] else p.Transparency = 1 end
		p.CFrame = at
		parts[spec[1]] = p
		p.Parent = model
	end
	for _, j in R6_JOINTS do
		local m = new_instance("Motor6D")
		DATA[m].p.Name = j[1]
		m.Part0 = parts[j[2]]
		m.Part1 = parts[j[3]]
		m.C0 = j[4]
		m.C1 = j[5]
		m.MaxVelocity = 0.1
		m.Parent = parts[j[2]]
	end
	local face = new_instance("Decal")
	DATA[face].p.Name = "face"
	face.Texture = "rbxasset://textures/face.png"
	face.Parent = parts.Head
	local hum = new_instance("Humanoid")
	hum.Parent = model
	EXPORT.Instance.new("Animator", hum)
	DATA[model].p.PrimaryPart = parts.HumanoidRootPart
	DATA[hum].procedural = true
	return model, hum
end

-------------------------------------------------------------------- simulation

local function ground_probe(hum, d, root, rd, rcf, exclude)
	local half = rd.p.Size.Y / 2
	local hip = d.p.HipHeight
	if d.p.RigType == Enum.HumanoidRigType.R6 and hip == 0 then hip = 2 end
	local stand = half + hip
	local origin = vec(rcf[1], rcf[2], rcf[3])
	local id, pos, normal = native.raycast(origin, vec(0, -(stand + 2.5), 0), false, exclude, true)
	if not id then return nil, stand end
	return { id = id, pos = pos, normal = normal, dist = origin.Y - pos.Y }, stand
end

local function animate_r6(hum, d, model, speed, airborne, dt)
	local md = DATA[model]
	local torso = find_child_named(md, "Torso")
	if not torso then return end
	local td = DATA[torso]
	local rs, ls = find_child_named(td, "Right Shoulder"), find_child_named(td, "Left Shoulder")
	local rh, lh = find_child_named(td, "Right Hip"), find_child_named(td, "Left Hip")
	if not (rs and ls and rh and lh) then return end
	local animator = hum:FindFirstChildOfClass("Animator")
	if animator and #DATA[animator].playing > 0 then return end
	d.anim_t = (d.anim_t or 0) + dt
	local a
	if airborne then
		a = math.pi -- arms up
		rs.Transform = CFrame.Angles(0, 0, a)
		ls.Transform = CFrame.Angles(0, 0, -a)
		rh.Transform = CF_IDENTITY
		lh.Transform = CF_IDENTITY
		return
	end
	if speed > 0.5 then
		a = math.sin(d.anim_t * 9 * math.clamp(speed / 16, 0.5, 2)) * 1
	else
		a = math.sin(d.anim_t * 1.5) * 0.08
	end
	rs.Transform = CFrame.Angles(0, 0, a)
	ls.Transform = CFrame.Angles(0, 0, a)
	rh.Transform = CFrame.Angles(0, 0, -a)
	lh.Transform = CFrame.Angles(0, 0, -a)
end

local function yaw_of(c)
	local look = c.LookVector
	return math.atan2(-look.X, -look.Z)
end

function step_humanoids(dt)
	for hum in HUMANOIDS do
		local d = DATA[hum]
		local model = d.parent
		local root = model and DATA[model].in_world and root_part(hum)
		if root and not DATA[root].destroyed then
			local rd = DATA[root]
			ensure_assemblies()
			-- The humanoid owns the root's orientation unless dead or ragdolled.
			local controlled = d.state ~= S.Dead and d.state ~= S.Physics and d.state ~= S.Ragdoll and d.state ~= S.FallingDown
				and not d.p.PlatformStand and not rd.p.Anchored and not d.p.SeatPart
			if controlled and not rd.locked_rotation and not rd.root then
				rd.locked_rotation = true
				-- Stand upright once (after spawning or a ragdoll), then lock tilt.
				local c = part_cframe(root, rd)
				local upright = CFrame.new(c[1], c[2], c[3]) * CFrame.Angles(0, yaw_of(c), 0)
				native.body_set_cframe(rd.body, table.unpack(upright, 1, 12))
				native.body_set_angvel(rd.body, vec(0, 0, 0))
				native.body_lock_rotation(rd.body, true)
				native.body_set_physical(rd.body, 0, 0)
			end
			-- Neck check.
			if d.p.RequiresNeck and d.state ~= S.Dead and d.has_neck then
				local torso = find_child_named(DATA[model], "Torso")
				if torso and not find_child_named(DATA[torso], "Neck") then hum.Health = 0 end
			end
			if not d.has_neck then
				local torso = find_child_named(DATA[model], "Torso")
				d.has_neck = torso and find_child_named(DATA[torso], "Neck") ~= nil
			end
			if d.state == S.Ragdoll or d.state == S.FallingDown then
				d.down_time = (d.down_time or 0) + dt
				if d.down_time > 2 then set_state(hum, d, S.GettingUp) d.getting_up = 0.3 end
			elseif d.state == S.GettingUp then
				d.getting_up = (d.getting_up or 0) - dt
				if d.getting_up <= 0 then set_state(hum, d, S.Running) end
			end
			if controlled and rd.root == nil then
				local rcf = part_cframe(root, rd)
				local exclude = {}
				for_each_descendant(model, function(x)
					if WORLD_PARTS[x] then table.insert(exclude, DATA[x].body) end
				end)
				local hit, stand = ground_probe(hum, d, root, rd, rcf, exclude)
				local v = native.body_get_vel(rd.body)
				d.since_jump += dt
				local grounded = false
				if hit and d.since_jump > 0.2 then
					local slack = (d.grounded and 1.4 or 0.2)
					if hit.dist <= stand + slack and vdot(hit.normal, UP) > math.cos(math.rad(d.p.MaxSlopeAngle)) then
						grounded = true
					end
				end
				-- Walk target.
				if d.walk_to then
					local target = d.walk_to
					if d.walk_part and DATA[d.walk_part] and not DATA[d.walk_part].destroyed and d.walk_offset then
						target = part_cframe(d.walk_part, DATA[d.walk_part]) * d.walk_offset
					end
					local flat = vec(target.X - rcf[1], 0, target.Z - rcf[3])
					d.walk_timer -= dt
					if vmag(flat) < 1 then
						d.walk_to = nil
						d.move_dir = ZERO
						fire_event(d, "MoveToFinished", true)
					elseif d.walk_timer <= 0 then
						d.walk_to = nil
						d.move_dir = ZERO
						fire_event(d, "MoveToFinished", false)
					else
						d.move_dir = vunit(flat)
					end
					if d.p.MoveDirection ~= d.move_dir then
						d.p.MoveDirection = d.move_dir
						notify_changed(hum, d, "MoveDirection")
					end
				end
				local want = d.move_dir * d.p.WalkSpeed
				local vx, vz
				if grounded then
					vx, vz = want.X, want.Z
				else
					-- Air control is strong but keeps knockback.
					local accel = math.max(d.p.WalkSpeed, 16) * 6 * dt
					vx = v.X + math.clamp(want.X - v.X, -accel, accel)
					vz = v.Z + math.clamp(want.Z - v.Z, -accel, accel)
				end
				local vy = v.Y
				if grounded then
					local err = stand - hit.dist
					vy = err * 18 + GRAVITY * dt
					if hit.id then
						-- Ride moving platforms.
						local floor = BODY_PART[hit.id]
						if floor and not DATA[floor].p.Anchored then
							local fv = native.body_get_vel(DATA[floor].body)
							vx += fv.X
							vz += fv.Z
						end
						if floor then
							local mat = DATA[floor].p.Material
							if d.p.FloorMaterial ~= mat then set_prop(hum, d, "FloorMaterial", mat, true) end
						end
					end
					d.air_time = 0
					if d.p.Jump and not d.disabled_states[S.Jumping] then
						vy = if d.p.UseJumpPower then d.p.JumpPower else math.sqrt(2 * GRAVITY * d.p.JumpHeight)
						d.since_jump = 0
						d.p.Jump = false
						grounded = false
						set_state(hum, d, S.Jumping)
					elseif d.state ~= S.Running and d.state ~= S.RunningNoPhysics then
						if d.state == S.Freefall or d.state == S.Jumping then set_state(hum, d, S.Landed) end
						set_state(hum, d, S.Running)
					end
				else
					d.air_time += dt
					if d.p.FloorMaterial ~= Enum.Material.Air then set_prop(hum, d, "FloorMaterial", Enum.Material.Air, true) end
					if d.state ~= S.Freefall and (d.state ~= S.Jumping or d.since_jump > 0.3 or vy < 0) and d.air_time > 0.05 then
						set_state(hum, d, S.Freefall)
					end
					if d.p.Jump and d.state ~= S.Jumping and d.air_time > 0.4 then d.p.Jump = false end
				end
				d.grounded = grounded
				native.body_set_vel(rd.body, vec(vx, vy, vz))
				-- Face movement or the requested direction; always upright.
				local face = d.face_dir
				if not face and d.p.AutoRotate and vmag(d.move_dir) > 0.05 then face = d.move_dir end
				-- Turn with yaw velocity; teleporting the root would skip collisions.
				local wy = 0
				if face then
					local yaw = yaw_of(rcf)
					local target = math.atan2(-face.X, -face.Z)
					local diff = (target - yaw + math.pi) % (2 * math.pi) - math.pi
					wy = diff * (d.face_dir and 0.9 / dt or 14)
				end
				native.body_set_angvel(rd.body, vec(0, wy, 0))
				local speed = vmag(vec(vx, 0, vz))
				if math.abs(speed - (d.last_speed or 0)) > 0.1 then
					d.last_speed = speed
					if grounded then fire_event(d, "Running", speed) end
				end
				if d.procedural then animate_r6(hum, d, model, grounded and speed or 0, not grounded, dt) end
			elseif d.p.SeatPart and d.p.Jump then
				d.p.Jump = false
				unseat(hum)
			end
			-- Health regeneration (Roblox's default Health script).
			if d.state ~= S.Dead and d.p.Health < d.p.MaxHealth and not d.custom_health then
				d.regen += dt
				if d.regen >= 1 then
					d.regen -= 1
					hum.Health = math.min(d.p.Health + d.p.MaxHealth * 0.01, d.p.MaxHealth)
				end
			end
		end
	end
end
