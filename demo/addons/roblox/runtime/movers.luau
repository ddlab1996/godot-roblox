--!nocheck
-- Body movers and mechanical constraints, solved at the velocity level once
-- per physics tick against each assembly's root body.

local native = native
local vec = vector.create
local vdot, vcross, vmag = vector.dot, vector.cross, vector.magnitude
local DATA = DATA
local ZERO = vec(0, 0, 0)
local UP = vec(0, 1, 0)
local INF = math.huge

MOVERS = {}      -- BodyMover instances
CONSTRAINTS = {} -- Constraint instances

GRAVITY = 196.2

-------------------------------------------------------------------- per-tick body state

local states = {}

local function inertia(d, m)
	local s = d.p.Size
	return math.max(m * (s.X * s.X + s.Y * s.Y + s.Z * s.Z) / 18, 1e-3)
end

local function state_of(part)
	if not part then return nil end
	local d = DATA[part]
	if not d or d.destroyed or not WORLD_PARTS[part] then return nil end
	local root = d.root or part
	local rd = DATA[root]
	local st = states[root]
	if st then return st end
	local m = native.body_mass(rd.body)
	local anchored = rd.p.Anchored
	st = {
		root = root, rd = rd, body = rd.body, m = m,
		im = anchored and 0 or 1 / m,
		I = inertia(rd, m),
		v = native.body_get_vel(rd.body),
		w = native.body_get_angvel(rd.body),
		cf = part_cframe(root, rd),
		anchored = anchored,
		lin = false, ang = false,
	}
	st.iI = anchored and 0 or 1 / st.I
	states[root] = st
	return st
end

local function axis_clamp(dv, limit)
	-- limit: per-axis maximum |dv| (Vector3)
	return vector.clamp(dv, -limit, limit)
end

local function mag_clamp(dv, limit)
	local m = vmag(dv)
	if m > limit and m > 0 then return dv * (limit / m) end
	return dv
end

-- Rotation vector (axis * angle) taking orientation `a` to `b`.
local function rotvec(a, b)
	local r = cf_mul(b, cf_inverse(a))
	local axis, ang = r:ToAxisAngle()
	if ang > math.pi then ang -= 2 * math.pi end
	return axis * ang
end

local function rot_only(c) return cf_raw(0, 0, 0, table.unpack(c, 4, 12)) end

local function part_of_mover(d)
	local p = d.parent
	if p and class_is_a(DATA[p].cls, "BasePart") then return p end
	return nil
end

local function att_part(att)
	if not att then return nil end
	local d = DATA[att]
	if not d or d.destroyed then return nil end
	local p = d.parent
	if p and class_is_a(DATA[p].cls, "BasePart") then return p end
	return nil
end

local function relative_frame(d, rel)
	if rel == Enum.ActuatorRelativeTo.Attachment0 and d.p.Attachment0 then return attachment_world(d.p.Attachment0) end
	if rel == Enum.ActuatorRelativeTo.Attachment1 and d.p.Attachment1 then return attachment_world(d.p.Attachment1) end
	return nil
end

local function gravity_dv(dt) return UP * (GRAVITY * dt) end

local function yaw(c)
	local look = c.LookVector
	return math.atan2(-look.X, -look.Z)
end

-- Humanoid roots only turn about Y (tilt is axis-locked).
local function set_orientation_direct(st, target_rot, k)
	local diff = (yaw(target_rot) - yaw(st.cf) + math.pi) % (2 * math.pi) - math.pi
	st.w = vec(0, diff * k, 0)
	st.ang = true
end

-------------------------------------------------------------------- legacy body movers

local function body_mover(name, props, step)
	props.Active = nil
	local cls = defclass(name, "BodyMover", { props = props })
	cls.step = step
	return cls
end

defclass("BodyMover", "Instance", {
	abstract = true,
	init = function(self) MOVERS[self] = true end,
	destroyed = function(self) MOVERS[self] = nil end,
})

body_mover("BodyVelocity", {
	Velocity = { default = vec(0, 2, 0), type = "Vector3" },
	velocity = { type = "Vector3", get = function(_, d) return d.p.Velocity end, set = function(s, _, v) s.Velocity = v end, clone = false },
	MaxForce = { default = vec(4000, 4000, 4000), type = "Vector3" },
	maxForce = { type = "Vector3", get = function(_, d) return d.p.MaxForce end, set = function(s, _, v) s.MaxForce = v end, clone = false },
	P = { default = 1250, type = "number" },
}, function(self, d, dt)
	local st = state_of(part_of_mover(d))
	if not st or st.im == 0 then return end
	local need = d.p.Velocity - st.v + gravity_dv(dt) * (d.p.MaxForce.Y > 0 and 1 or 0)
	st.v += axis_clamp(need, d.p.MaxForce * (dt * st.im))
	st.lin = true
end)

body_mover("BodyPosition", {
	Position = { default = vec(0, 50, 0), type = "Vector3" },
	position = { type = "Vector3", get = function(_, d) return d.p.Position end, set = function(s, _, v) s.Position = v end, clone = false },
	MaxForce = { default = vec(4000, 4000, 4000), type = "Vector3" },
	maxForce = { type = "Vector3", get = function(_, d) return d.p.MaxForce end, set = function(s, _, v) s.MaxForce = v end, clone = false },
	P = { default = 10000, type = "number" },
	D = { default = 1250, type = "number" },
}, function(self, d, dt)
	local part = part_of_mover(d)
	local st = state_of(part)
	if not st or st.im == 0 then return end
	local pos = part_cframe(part, DATA[part]).Position
	local k = math.min(d.p.P / math.max(d.p.D, 1), 0.9 / dt)
	local want = (d.p.Position - pos) * k
	local need = want - st.v + gravity_dv(dt) * (d.p.MaxForce.Y > 0 and 1 or 0)
	st.v += axis_clamp(need, d.p.MaxForce * (dt * st.im))
	st.lin = true
end)
CLASSES.BodyPosition.events.ReachedTarget = true
CLASSES.BodyPosition.methods.GetLastForce = function() return ZERO end

body_mover("BodyGyro", {
	CFrame = { default = function() return CF_IDENTITY end, type = "CFrame" },
	cframe = { type = "CFrame", get = function(_, d) return d.p.CFrame end, set = function(s, _, v) s.CFrame = v end, clone = false },
	MaxTorque = { default = vec(400000, 0, 400000), type = "Vector3" },
	maxTorque = { type = "Vector3", get = function(_, d) return d.p.MaxTorque end, set = function(s, _, v) s.MaxTorque = v end, clone = false },
	P = { default = 3000, type = "number" },
	D = { default = 500, type = "number" },
}, function(self, d, dt)
	local part = part_of_mover(d)
	local st = state_of(part)
	if not st or st.im == 0 then return end
	local k = math.min(d.p.P / math.max(d.p.D, 1), 0.9 / dt)
	local cur = rot_only(part_cframe(part, DATA[part]))
	local target = rot_only(d.p.CFrame)
	local mt = d.p.MaxTorque
	if st.rd.locked_rotation then
		set_orientation_direct(st, target, k)
		return
	end
	local want = rotvec(cur, target) * k
	local w = st.w
	st.w = vec(mt.X > 0 and want.X or w.X, mt.Y > 0 and want.Y or w.Y, mt.Z > 0 and want.Z or w.Z)
	st.ang = true
end)

body_mover("BodyAngularVelocity", {
	AngularVelocity = { default = vec(0, 2, 0), type = "Vector3" },
	angularvelocity = { type = "Vector3", get = function(_, d) return d.p.AngularVelocity end, set = function(s, _, v) s.AngularVelocity = v end, clone = false },
	MaxTorque = { default = vec(4000, 4000, 4000), type = "Vector3" },
	maxTorque = { type = "Vector3", get = function(_, d) return d.p.MaxTorque end, set = function(s, _, v) s.MaxTorque = v end, clone = false },
	P = { default = 1250, type = "number" },
}, function(self, d, dt)
	local st = state_of(part_of_mover(d))
	if not st or st.im == 0 then return end
	local mt, want, w = d.p.MaxTorque, d.p.AngularVelocity, st.w
	local lim = mt * (dt * st.iI)
	st.w = w + axis_clamp(want - w, lim)
	st.ang = true
end)

body_mover("BodyForce", {
	Force = { default = vec(0, 0, 0), type = "Vector3" },
	force = { type = "Vector3", get = function(_, d) return d.p.Force end, set = function(s, _, v) s.Force = v end, clone = false },
}, function(self, d, dt)
	local st = state_of(part_of_mover(d))
	if not st or st.im == 0 then return end
	st.v += d.p.Force * (dt * st.im)
	st.lin = true
end)

body_mover("BodyThrust", {
	Force = { default = vec(0, 0, 0), type = "Vector3" },
	force = { type = "Vector3", get = function(_, d) return d.p.Force end, set = function(s, _, v) s.Force = v end, clone = false },
	Location = { default = vec(0, 0, 0), type = "Vector3" },
}, function(self, d, dt)
	local part = part_of_mover(d)
	local st = state_of(part)
	if not st or st.im == 0 then return end
	local c = part_cframe(part, DATA[part])
	local f = cf_rotate(c, d.p.Force)
	st.v += f * (dt * st.im)
	local arm = cf_rotate(c, d.p.Location)
	st.w += vcross(arm, f) * (dt * st.iI)
	st.lin, st.ang = true, true
end)

local rocket = body_mover("RocketPropulsion", {
	Target = { default = nil, type = "Instance" },
	TargetOffset = { default = vec(0, 0, 0), type = "Vector3" },
	TargetRadius = { default = 4, type = "number" },
	MaxSpeed = { default = 30, type = "number" },
	MaxThrust = { default = 4000, type = "number" },
	ThrustP = { default = 5, type = "number" },
	ThrustD = { default = 0.001, type = "number" },
	MaxTorque = { default = vec(400000, 400000, 0), type = "Vector3" },
	TurnP = { default = 3000, type = "number" },
	TurnD = { default = 500, type = "number" },
	CartoonFactor = { default = 0.7, type = "number" },
}, function(self, d, dt)
	if not d.firing then return end
	local part = part_of_mover(d)
	local st = state_of(part)
	if not st or st.im == 0 then return end
	local target = d.p.Target
	local goal = d.p.TargetOffset
	if target and DATA[target] and class_is_a(DATA[target].cls, "BasePart") then
		goal = part_cframe(target, DATA[target]).Position + d.p.TargetOffset
	end
	local pos = part_cframe(part, DATA[part]).Position
	local delta = goal - pos
	local dist = vmag(delta)
	if dist <= d.p.TargetRadius then
		if not d.reached then
			d.reached = true
			fire_event(d, "ReachedTarget")
		end
	else
		d.reached = false
	end
	local speed = math.min(d.p.MaxSpeed, dist * d.p.ThrustP)
	local want = dist > 0 and delta / dist * speed or ZERO
	local need = want - st.v + gravity_dv(dt) * d.p.CartoonFactor
	st.v += mag_clamp(need, d.p.MaxThrust * dt * st.im)
	st.lin = true
	if dist > 0.1 and not st.rd.locked_rotation then
		local look = cf_rotate(CFrame.lookAt(pos, goal), ZERO)
		local facing = rot_only(CFrame.lookAt(pos, goal))
		st.w = rotvec(rot_only(part_cframe(part, DATA[part])), facing) * math.min(d.p.TurnP / math.max(d.p.TurnD, 1), 0.9 / dt)
		st.ang = true
	end
end)
rocket.events.ReachedTarget = true
rocket.methods.Fire = function(self) DATA[self].firing = true DATA[self].reached = false end
rocket.methods.Abort = function(self) DATA[self].firing = false end
rocket.methods.fire = rocket.methods.Fire
rocket.methods.abort = rocket.methods.Abort

-------------------------------------------------------------------- modern constraints

local function constraint(name, super, props, step, extra)
	local cls = defclass(name, super or "Constraint", { props = props, events = extra and extra.events })
	cls.step = step
	cls.solve = extra and extra.solve
	return cls
end

defclass("Constraint", "Instance", {
	abstract = true,
	props = {
		Attachment0 = { default = nil, type = "Instance" },
		Attachment1 = { default = nil, type = "Instance" },
		Enabled = { default = true, type = "bool" },
		Visible = { default = false, type = "bool" },
		Color = { default = function() return BrickColor.new("Bright blue") end, type = "BrickColor" },
		Active = { readonly = true, get = function(_, d)
			return d.p.Enabled and d.in_game == true and att_part(d.p.Attachment0) ~= nil
		end },
	},
	init = function(self) CONSTRAINTS[self] = true end,
	destroyed = function(self) CONSTRAINTS[self] = nil end,
})

local function limit_force(d, need, st, dt, frame)
	if d.p.ForceLimitsEnabled == false then return need end
	local mode = d.p.ForceLimitMode
	if mode == Enum.ForceLimitMode.PerAxis then
		local lim = d.p.MaxAxesForce * (dt * st.im)
		if frame then
			local local_need = cf_rotate(cf_inverse(rot_only(frame)), need)
			return cf_rotate(frame, axis_clamp(local_need, lim))
		end
		return axis_clamp(need, lim)
	end
	return mag_clamp(need, d.p.MaxForce * dt * st.im)
end

local force_limit_props = {
	ForceLimitsEnabled = { default = true, type = "bool" },
	ForceLimitMode = { default = function() return Enum.ForceLimitMode.Magnitude end, type = "Enum:ForceLimitMode" },
	MaxAxesForce = { default = vec(10000, 10000, 10000), type = "Vector3" },
}

local function with(base, extra)
	local out = table.clone(base)
	for k, v in extra do out[k] = v end
	return out
end

constraint("VectorForce", nil, {
	Force = { default = vec(1000, 0, 0), type = "Vector3" },
	RelativeTo = { default = function() return Enum.ActuatorRelativeTo.Attachment0 end, type = "Enum:ActuatorRelativeTo" },
	ApplyAtCenterOfMass = { default = false, type = "bool" },
}, function(self, d, dt)
	local part = att_part(d.p.Attachment0)
	local st = state_of(part)
	if not st or st.im == 0 then return end
	local f = d.p.Force
	local frame = relative_frame(d, d.p.RelativeTo)
	if frame then f = cf_rotate(frame, f) end
	st.v += f * (dt * st.im)
	st.lin = true
	if not d.p.ApplyAtCenterOfMass then
		local arm = attachment_world(d.p.Attachment0).Position - st.cf.Position
		st.w += vcross(arm, f) * (dt * st.iI)
		st.ang = true
	end
end)

constraint("LinearVelocity", nil, with(force_limit_props, {
	VectorVelocity = { default = vec(0, 0, 0), type = "Vector3" },
	MaxForce = { default = 1000, type = "number" },
	RelativeTo = { default = function() return Enum.ActuatorRelativeTo.World end, type = "Enum:ActuatorRelativeTo" },
	VelocityConstraintMode = { default = function() return Enum.VelocityConstraintMode.Vector end, type = "Enum:VelocityConstraintMode" },
	LineDirection = { default = vec(1, 0, 0), type = "Vector3" },
	LineVelocity = { default = 0, type = "number" },
	PrimaryTangentAxis = { default = vec(1, 0, 0), type = "Vector3" },
	SecondaryTangentAxis = { default = vec(0, 1, 0), type = "Vector3" },
	PlaneVelocity = { default = function() return Vector2.new(0, 0) end, type = "Vector2" },
	MaxPlanarAxesForce = { default = function() return Vector2.new(1000, 1000) end, type = "Vector2" },
}), function(self, d, dt)
	local part = att_part(d.p.Attachment0)
	local st = state_of(part)
	if not st or st.im == 0 then return end
	local frame = relative_frame(d, d.p.RelativeTo)
	local function rel(v) return frame and cf_rotate(frame, v) or v end
	local mode = d.p.VelocityConstraintMode
	local need
	local g = gravity_dv(dt)
	if mode == Enum.VelocityConstraintMode.Line then
		local a = vunit(rel(d.p.LineDirection))
		need = a * (d.p.LineVelocity - vdot(st.v, a) + vdot(g, a))
	elseif mode == Enum.VelocityConstraintMode.Plane then
		local t1, t2 = vunit(rel(d.p.PrimaryTangentAxis)), vunit(rel(d.p.SecondaryTangentAxis))
		local target = t1 * d.p.PlaneVelocity.X + t2 * d.p.PlaneVelocity.Y
		local diff = target - st.v + g
		need = t1 * vdot(diff, t1) + t2 * vdot(diff, t2)
	else
		need = rel(d.p.VectorVelocity) - st.v + g
	end
	st.v += limit_force(d, need, st, dt, frame)
	st.lin = true
end)

constraint("AngularVelocity", nil, {
	AngularVelocity = { default = vec(0, 0, 0), type = "Vector3" },
	MaxTorque = { default = 1000, type = "number" },
	RelativeTo = { default = function() return Enum.ActuatorRelativeTo.World end, type = "Enum:ActuatorRelativeTo" },
	ReactionTorqueEnabled = { default = false, type = "bool" },
}, function(self, d, dt)
	local part = att_part(d.p.Attachment0)
	local st = state_of(part)
	if not st or st.im == 0 then return end
	local want = d.p.AngularVelocity
	local frame = relative_frame(d, d.p.RelativeTo)
	if frame then want = cf_rotate(frame, want) end
	st.w += mag_clamp(want - st.w, d.p.MaxTorque * dt * st.iI)
	st.ang = true
end)

constraint("AlignPosition", nil, with(force_limit_props, {
	Mode = { default = function() return Enum.PositionAlignmentMode.TwoAttachment end, type = "Enum:PositionAlignmentMode" },
	Position = { default = vec(0, 0, 0), type = "Vector3" },
	MaxForce = { default = 10000, type = "number" },
	MaxVelocity = { default = INF, type = "number" },
	Responsiveness = { default = 10, type = "number" },
	RigidityEnabled = { default = false, type = "bool" },
	ReactionForceEnabled = { default = false, type = "bool" },
	ApplyAtCenterOfMass = { default = false, type = "bool" },
	ForceRelativeTo = { default = function() return Enum.ActuatorRelativeTo.World end, type = "Enum:ActuatorRelativeTo" },
}), function(self, d, dt)
	local a0 = d.p.Attachment0
	local part = att_part(a0)
	local st = state_of(part)
	if not st then return end
	local goal
	if d.p.Mode == Enum.PositionAlignmentMode.OneAttachment then
		goal = d.p.Position
	else
		if not att_part(d.p.Attachment1) and not d.p.Attachment1 then return end
		goal = attachment_world(d.p.Attachment1).Position
	end
	local pos = attachment_world(a0).Position
	local delta = goal - pos
	local g = gravity_dv(dt)
	local other = d.p.Mode == Enum.PositionAlignmentMode.TwoAttachment and d.p.ReactionForceEnabled and state_of(att_part(d.p.Attachment1)) or nil
	if st.im == 0 then
		if other and other.im > 0 then
			local want = mag_clamp(-delta * math.min(d.p.Responsiveness, 0.9 / dt), d.p.MaxVelocity)
			other.v += limit_force(d, want - other.v + g, other, dt)
			other.lin = true
		end
		return
	end
	local want
	if d.p.RigidityEnabled then
		want = delta / dt * 0.9
	else
		want = mag_clamp(delta * math.min(d.p.Responsiveness, 0.9 / dt), d.p.MaxVelocity)
	end
	local need = want - st.v + g
	if d.p.RigidityEnabled then
		st.v += need
	else
		st.v += limit_force(d, need, st, dt)
	end
	st.lin = true
end)

constraint("AlignOrientation", nil, {
	Mode = { default = function() return Enum.OrientationAlignmentMode.TwoAttachment end, type = "Enum:OrientationAlignmentMode" },
	CFrame = { default = function() return CF_IDENTITY end, type = "CFrame" },
	PrimaryAxis = { type = "Vector3", clone = false, get = function(_, d) return d.p.CFrame.RightVector end,
		set = function(s, d, v) s.CFrame = CFrame.fromMatrix(ZERO, v, d.p.CFrame.UpVector) end },
	SecondaryAxis = { type = "Vector3", clone = false, get = function(_, d) return d.p.CFrame.UpVector end,
		set = function(s, d, v) s.CFrame = CFrame.fromMatrix(ZERO, d.p.CFrame.RightVector, v) end },
	LookAtPosition = { default = vec(0, 0, 0), type = "Vector3" },
	MaxTorque = { default = 10000, type = "number" },
	MaxAngularVelocity = { default = INF, type = "number" },
	Responsiveness = { default = 10, type = "number" },
	RigidityEnabled = { default = false, type = "bool" },
	PrimaryAxisOnly = { default = false, type = "bool" },
	ReactionTorqueEnabled = { default = false, type = "bool" },
	AlignType = { default = function() return Enum.AlignType.AllAxes end, type = "Enum:AlignType" },
}, function(self, d, dt)
	local a0 = d.p.Attachment0
	local part = att_part(a0)
	local st = state_of(part)
	if not st or st.im == 0 then return end
	local current = rot_only(attachment_world(a0))
	local target
	if d.p.Mode == Enum.OrientationAlignmentMode.OneAttachment then
		target = rot_only(d.p.CFrame)
		if d.p.AlignType == Enum.AlignType.PrimaryAxisLookAt then
			local p = attachment_world(a0).Position
			local dir = vunit(d.p.LookAtPosition - p)
			if vmag(dir) > 0 then target = rot_only(CFrame.fromMatrix(ZERO, dir, vunit(vcross(vcross(dir, UP), dir) * -1))) end
		end
	else
		if not d.p.Attachment1 then return end
		target = rot_only(attachment_world(d.p.Attachment1))
	end
	-- Attachment frame -> body frame correction.
	local part_rot = rot_only(st.cf)
	local att_in_root = cf_mul(cf_inverse(part_rot), current)
	local root_target = cf_mul(target, cf_inverse(att_in_root))
	local rv
	if d.p.PrimaryAxisOnly then
		local x0, xt = current.RightVector, target.RightVector
		local axis = vcross(x0, xt)
		local s = vmag(axis)
		local ang = math.atan2(s, vdot(x0, xt))
		rv = s > 1e-6 and axis / s * ang or ZERO
	else
		rv = rotvec(part_rot, root_target)
	end
	local k = d.p.RigidityEnabled and (0.9 / dt) or math.min(d.p.Responsiveness, 0.9 / dt)
	if st.rd.locked_rotation then
		set_orientation_direct(st, root_target, k)
		return
	end
	local want = mag_clamp(rv * k, d.p.MaxAngularVelocity)
	if d.p.RigidityEnabled then st.w = want
	else st.w += mag_clamp(want - st.w, d.p.MaxTorque * dt * st.iI) end
	st.ang = true
end)

constraint("Torque", nil, {
	Torque = { default = vec(0, 0, 0), type = "Vector3" },
	RelativeTo = { default = function() return Enum.ActuatorRelativeTo.Attachment0 end, type = "Enum:ActuatorRelativeTo" },
}, function(self, d, dt)
	local st = state_of(att_part(d.p.Attachment0))
	if not st or st.im == 0 then return end
	local t = d.p.Torque
	local frame = relative_frame(d, d.p.RelativeTo)
	if frame then t = cf_rotate(frame, t) end
	st.w += t * (dt * st.iI)
	st.ang = true
end)

constraint("LineForce", nil, {
	Magnitude = { default = 1000, type = "number" },
	MaxForce = { default = INF, type = "number" },
	ApplyAtCenterOfMass = { default = false, type = "bool" },
	InverseSquareLaw = { default = false, type = "bool" },
	ReactionForceEnabled = { default = false, type = "bool" },
}, function(self, d, dt)
	if not d.p.Attachment1 then return end
	local st = state_of(att_part(d.p.Attachment0))
	if not st then return end
	local p0 = attachment_world(d.p.Attachment0).Position
	local p1 = attachment_world(d.p.Attachment1).Position
	local delta = p1 - p0
	local dist = vmag(delta)
	if dist < 1e-4 then return end
	local mag = d.p.Magnitude
	if d.p.InverseSquareLaw then mag /= dist * dist end
	mag = math.clamp(mag, -d.p.MaxForce, d.p.MaxForce)
	local f = delta / dist * mag
	st.v += f * (dt * st.im)
	st.lin = true
	if d.p.ReactionForceEnabled then
		local other = state_of(att_part(d.p.Attachment1))
		if other then other.v -= f * (dt * other.im) other.lin = true end
	end
end)

-------------------------------------------------------------------- two-body joints (iterative)

local function pair(d)
	local a, b = att_part(d.p.Attachment0), att_part(d.p.Attachment1)
	if not a or not b then return nil end
	local sa, sb = state_of(a), state_of(b)
	if not sa or not sb or sa == sb or (sa.im == 0 and sb.im == 0) then return nil end
	return sa, sb, attachment_world(d.p.Attachment0), attachment_world(d.p.Attachment1)
end

local function apply_pair(sa, sb, impulse)
	-- impulse acts on b, the reaction on a
	sa.v -= impulse * sa.im
	sb.v += impulse * sb.im
	sa.lin, sb.lin = true, true
end

local function distance_limit(d, dt, length, mode)
	local sa, sb, fa, fb = pair(d)
	if not sa then return end
	local delta = fb.Position - fa.Position
	local dist = vmag(delta)
	if dist < 1e-5 then return end
	local n = delta / dist
	local err = dist - length
	if mode == "rope" and err <= 0 then return end
	local vrel = vdot(sb.v - sa.v, n)
	local lambda = (-err / dt * 0.3 - vrel) / (sa.im + sb.im)
	if mode == "rope" and lambda > 0 then return end
	apply_pair(sa, sb, n * lambda)
end

constraint("RopeConstraint", nil, {
	Length = { default = 5, type = "number" },
	CurrentDistance = { readonly = true, get = function(_, d)
		if not d.p.Attachment0 or not d.p.Attachment1 then return 0 end
		return vmag(attachment_world(d.p.Attachment1).Position - attachment_world(d.p.Attachment0).Position)
	end },
	Restitution = { default = 0, type = "number" }, Thickness = { default = 0.1, type = "number" },
	WinchEnabled = { default = false, type = "bool" }, WinchTarget = { default = 5, type = "number" },
	WinchSpeed = { default = 2, type = "number" }, WinchForce = { default = 10000, type = "number" },
	WinchResponsiveness = { default = 45, type = "number" },
}, function(self, d, dt)
	if d.p.WinchEnabled then
		local diff = d.p.WinchTarget - d.p.Length
		d.p.Length += math.clamp(diff, -d.p.WinchSpeed * dt, d.p.WinchSpeed * dt)
	end
end, { solve = function(self, d, dt) distance_limit(d, dt, d.p.Length, "rope") end })

constraint("RodConstraint", nil, {
	Length = { default = 5, type = "number" },
	CurrentDistance = CLASSES.RopeConstraint.own_props.CurrentDistance,
	Thickness = { default = 0.1, type = "number" },
	LimitsEnabled = { default = false, type = "bool" },
	LimitAngle0 = { default = 90, type = "number" }, LimitAngle1 = { default = 90, type = "number" },
}, nil, { solve = function(self, d, dt) distance_limit(d, dt, d.p.Length, "rod") end })

constraint("SpringConstraint", nil, {
	Stiffness = { default = 0, type = "number" },
	Damping = { default = 0, type = "number" },
	FreeLength = { default = 1, type = "number" },
	LimitsEnabled = { default = false, type = "bool" },
	MinLength = { default = 0, type = "number" },
	MaxLength = { default = 5, type = "number" },
	MaxForce = { default = INF, type = "number" },
	CurrentLength = CLASSES.RopeConstraint.own_props.CurrentDistance,
	Coils = { default = 3, type = "number" }, Radius = { default = 0.4, type = "number" }, Thickness = { default = 0.1, type = "number" },
}, function(self, d, dt)
	local sa, sb, fa, fb = pair(d)
	if not sa then return end
	local delta = fb.Position - fa.Position
	local dist = vmag(delta)
	if dist < 1e-5 then return end
	local n = delta / dist
	local vrel = vdot(sb.v - sa.v, n)
	local f = -d.p.Stiffness * (dist - d.p.FreeLength) - d.p.Damping * vrel
	f = math.clamp(f, -d.p.MaxForce, d.p.MaxForce)
	local imp = f * dt
	-- Keep stiff springs stable at a 60 Hz step.
	local max_imp = math.abs(dist - d.p.FreeLength) / dt / (sa.im + sb.im) * 0.5 + math.abs(vrel) / (sa.im + sb.im)
	imp = math.clamp(imp, -max_imp, max_imp)
	apply_pair(sa, sb, n * imp)
end, { solve = function(self, d, dt)
	if not d.p.LimitsEnabled then return end
	local sa, sb, fa, fb = pair(d)
	if not sa then return end
	local dist = vmag(fb.Position - fa.Position)
	if dist > d.p.MaxLength then distance_limit(d, dt, d.p.MaxLength, "rope")
	elseif dist < d.p.MinLength then distance_limit(d, dt, d.p.MinLength, "rod") end
end })

local function socket(d, dt)
	local sa, sb, fa, fb = pair(d)
	if not sa then return end
	local err = fb.Position - fa.Position
	local vrel = sb.v - sa.v
	local imp = (-err / dt * 0.3 - vrel) / (sa.im + sb.im)
	apply_pair(sa, sb, imp)
	return sa, sb, fa, fb
end

constraint("BallSocketConstraint", nil, {
	LimitsEnabled = { default = false, type = "bool" }, UpperAngle = { default = 45, type = "number" },
	TwistLimitsEnabled = { default = false, type = "bool" }, TwistLowerAngle = { default = -45, type = "number" },
	TwistUpperAngle = { default = 45, type = "number" }, Restitution = { default = 0, type = "number" },
	MaxFrictionTorque = { default = 0, type = "number" }, Radius = { default = 0.15, type = "number" },
}, nil, { solve = function(self, d, dt) socket(d, dt) end })

local function hinge_angle(fa, fb)
	local axis = fa.RightVector
	local s0, s1 = fa.UpVector, fb.UpVector
	s1 = s1 - axis * vdot(s1, axis)
	return math.atan2(vdot(vcross(s0, s1), axis), vdot(s0, s1))
end

constraint("HingeConstraint", nil, {
	ActuatorType = { default = function() return Enum.ActuatorType.None end, type = "Enum:ActuatorType" },
	AngularVelocity = { default = 0, type = "number" },
	MotorMaxTorque = { default = 0, type = "number" },
	MotorMaxAcceleration = { default = INF, type = "number" },
	AngularSpeed = { default = 0, type = "number" },
	ServoMaxTorque = { default = 0, type = "number" },
	TargetAngle = { default = 0, type = "number" },
	AngularResponsiveness = { default = 45, type = "number" },
	LimitsEnabled = { default = false, type = "bool" },
	LowerAngle = { default = -45, type = "number" }, UpperAngle = { default = 45, type = "number" },
	Restitution = { default = 0, type = "number" }, Radius = { default = 0.15, type = "number" },
	CurrentAngle = { readonly = true, get = function(_, d)
		if not d.p.Attachment0 or not d.p.Attachment1 then return 0 end
		return math.deg(hinge_angle(attachment_world(d.p.Attachment0), attachment_world(d.p.Attachment1)))
	end },
}, function(self, d, dt)
	local sa, sb, fa, fb = pair(d)
	if not sa then return end
	local axis = fa.RightVector
	-- Bodies may only rotate relative to each other about the hinge axis.
	local wrel = sb.w - sa.w
	local perp = wrel - axis * vdot(wrel, axis)
	local total = sa.iI + sb.iI
	if total > 0 then
		sb.w -= perp * (sb.iI / total)
		sa.w += perp * (sa.iI / total)
		sa.ang, sb.ang = true, true
	end
	local act = d.p.ActuatorType
	local target_rate, max_torque
	if act == Enum.ActuatorType.Motor then
		target_rate, max_torque = d.p.AngularVelocity, d.p.MotorMaxTorque
	elseif act == Enum.ActuatorType.Servo then
		local diff = math.rad(d.p.TargetAngle) - hinge_angle(fa, fb)
		diff = (diff + math.pi) % (2 * math.pi) - math.pi
		local speed = d.p.AngularSpeed > 0 and math.rad(d.p.AngularSpeed) or INF
		target_rate, max_torque = math.clamp(diff * math.min(d.p.AngularResponsiveness, 0.9 / dt), -speed, speed), d.p.ServoMaxTorque
	end
	if target_rate and total > 0 then
		local cur = vdot(sb.w - sa.w, axis)
		local dw = math.clamp(target_rate - cur, -max_torque * dt * total, max_torque * dt * total)
		sb.w += axis * dw * (sb.iI / total)
		sa.w -= axis * dw * (sa.iI / total)
		sa.ang, sb.ang = true, true
	end
end, { solve = function(self, d, dt) socket(d, dt) end })

local function slider_step(d, dt, lock_rotation)
	local sa, sb, fa, fb = pair(d)
	if not sa then return end
	local axis = fa.RightVector
	if lock_rotation then
		local total = sa.iI + sb.iI
		if total > 0 then
			local wrel = sb.w - sa.w
			sb.w -= wrel * (sb.iI / total)
			sa.w += wrel * (sa.iI / total)
			sa.ang, sb.ang = true, true
		end
	end
	local act = d.p.ActuatorType
	local pos = vdot(fb.Position - fa.Position, axis)
	local target_rate, max_force
	if act == Enum.ActuatorType.Motor then
		target_rate, max_force = d.p.Velocity, d.p.MotorMaxForce
	elseif act == Enum.ActuatorType.Servo then
		local diff = d.p.TargetPosition - pos
		target_rate = math.clamp(diff * math.min(d.p.LinearResponsiveness, 0.9 / dt), -d.p.Speed, d.p.Speed)
		max_force = d.p.ServoMaxForce
	end
	if target_rate then
		local cur = vdot(sb.v - sa.v, axis)
		local imp = math.clamp((target_rate - cur) / (sa.im + sb.im), -max_force * dt, max_force * dt)
		apply_pair(sa, sb, axis * imp)
	end
end

local function slider_solve(d, dt)
	local sa, sb, fa, fb = pair(d)
	if not sa then return end
	local axis = fa.RightVector
	local err = fb.Position - fa.Position
	local along = vdot(err, axis)
	local perp_err = err - axis * along
	local vrel = sb.v - sa.v
	local perp_v = vrel - axis * vdot(vrel, axis)
	apply_pair(sa, sb, (-perp_err / dt * 0.3 - perp_v) / (sa.im + sb.im))
	if d.p.LimitsEnabled then
		local lo, hi = d.p.LowerLimit, d.p.UpperLimit
		local bound = along < lo and lo or (along > hi and hi or nil)
		if bound then
			local v_along = vdot(sb.v - sa.v, axis)
			local imp = (-(along - bound) / dt * 0.3 - v_along) / (sa.im + sb.im)
			if (along < lo and imp > 0) or (along > hi and imp < 0) then apply_pair(sa, sb, axis * imp) end
		end
	end
end

local slider_props = {
	ActuatorType = { default = function() return Enum.ActuatorType.None end, type = "Enum:ActuatorType" },
	Velocity = { default = 0, type = "number" }, MotorMaxForce = { default = 0, type = "number" },
	MotorMaxAcceleration = { default = INF, type = "number" },
	Speed = { default = 0, type = "number" }, ServoMaxForce = { default = 0, type = "number" },
	TargetPosition = { default = 0, type = "number" }, LinearResponsiveness = { default = 45, type = "number" },
	LimitsEnabled = { default = false, type = "bool" },
	LowerLimit = { default = 0, type = "number" }, UpperLimit = { default = 5, type = "number" },
	Restitution = { default = 0, type = "number" }, Size = { default = 0.15, type = "number" },
	CurrentPosition = { readonly = true, get = function(_, d)
		if not d.p.Attachment0 or not d.p.Attachment1 then return 0 end
		local fa = attachment_world(d.p.Attachment0)
		return vdot(attachment_world(d.p.Attachment1).Position - fa.Position, fa.RightVector)
	end },
}
constraint("PrismaticConstraint", nil, slider_props, function(self, d, dt) slider_step(d, dt, true) end,
	{ solve = function(self, d, dt) slider_solve(d, dt) end })
constraint("CylindricalConstraint", nil, with(slider_props, {
	AngularActuatorType = { default = function() return Enum.ActuatorType.None end, type = "Enum:ActuatorType" },
	AngularVelocity = { default = 0, type = "number" }, MotorMaxTorque = { default = 0, type = "number" },
	InclinationAngle = { default = 0, type = "number" },
}), function(self, d, dt) slider_step(d, dt, false) end, { solve = function(self, d, dt) slider_solve(d, dt) end })

for _, n in { "UniversalConstraint", "PlaneConstraint", "TorsionSpringConstraint", "WeldConstraintLegacy" } do
	defclass(n, "Constraint", { props = {
		Stiffness = { default = 0, type = "number" }, Damping = { default = 0, type = "number" },
		MaxAngle = { default = 45, type = "number" }, LimitsEnabled = { default = false, type = "bool" },
	} })
end

-------------------------------------------------------------------- tick

local function mover_active(d)
	return not d.destroyed and d.in_world
end

function step_movers(dt)
	table.clear(states)
	for m in MOVERS do
		local d = DATA[m]
		if mover_active(d) then
			local step = d.cls.step
			if step then step(m, d, dt) end
		end
	end
	local solvers = {}
	for c in CONSTRAINTS do
		local d = DATA[c]
		if d.p.Enabled and d.in_game and not d.destroyed then
			local step = d.cls.step
			if step then step(c, d, dt) end
			if d.cls.solve then table.insert(solvers, c) end
		end
	end
	for _ = 1, 4 do
		for _, c in solvers do
			local d = DATA[c]
			d.cls.solve(c, d, dt)
		end
	end
	for _, st in states do
		if st.im > 0 then
			if st.lin then native.body_set_vel(st.body, st.v) end
			if st.ang then native.body_set_angvel(st.body, st.w) end
		end
	end
end
