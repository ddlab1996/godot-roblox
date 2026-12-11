--!nocheck
-- Roblox datatypes. Vector3 is Luau's native `vector`, exactly as on Roblox.

local vec = vector.create
local vdot, vcross, vmag, vnorm = vector.dot, vector.cross, vector.magnitude, vector.normalize
local sqrt, sin, cos, abs, atan2, asin, acos = math.sqrt, math.sin, math.cos, math.abs, math.atan2, math.asin, math.acos
local ZERO = vec(0, 0, 0)

local function unit(v)
	local m = vmag(v)
	return if m > 0 then v / m else ZERO
end
vunit = unit

local function lerp(a, b, t)
	return a + (b - a) * t
end

-------------------------------------------------------------------- Vector3

local V3 = {}
local v3_members = {
	Magnitude = vmag, magnitude = vmag,
	Unit = unit, unit = unit,
}
local v3_methods = {}
function v3_methods.Dot(a, b) return vdot(a, b) end
function v3_methods.Cross(a, b) return vcross(a, b) end
function v3_methods.Lerp(a, b, t) return a + (b - a) * t end
function v3_methods.Min(a, ...) local r = a for _, b in { ... } do r = vector.min(r, b) end return r end
function v3_methods.Max(a, ...) local r = a for _, b in { ... } do r = vector.max(r, b) end return r end
function v3_methods.Abs(a) return vector.abs(a) end
function v3_methods.Floor(a) return vector.floor(a) end
function v3_methods.Ceil(a) return vector.ceil(a) end
function v3_methods.Sign(a) return vector.sign(a) end
function v3_methods.FuzzyEq(a, b, eps) return vmag(a - b) <= (eps or 1e-5) end
function v3_methods.Angle(a, b, axis)
	local ang = vector.angle(a, b)
	if axis and vdot(vcross(a, b), axis) < 0 then ang = -ang end
	return ang
end
v3_methods.lerp = v3_methods.Lerp
v3_methods.Dot, v3_methods.dot = v3_methods.Dot, v3_methods.Dot
v3_methods.cross = v3_methods.Cross
v3_methods.isClose = v3_methods.FuzzyEq

V3.__index = function(v, k)
	local m = v3_members[k]
	if m then return m(v) end
	local f = v3_methods[k]
	if f then return f end
	error(tostring(k) .. " is not a valid member of Vector3", 2)
end
V3.__tostring = function(v)
	return string.format("%g, %g, %g", v.X, v.Y, v.Z)
end
native.set_vector_metatable(V3)

local function new_v3(x, y, z)
	return vec(tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0)
end
local NORMALS = {
	[0] = vec(1, 0, 0), vec(0, 1, 0), vec(0, 0, 1), vec(-1, 0, 0), vec(0, -1, 0), vec(0, 0, -1),
}
Vector3 = {
	new = new_v3,
	zero = ZERO,
	one = vec(1, 1, 1),
	xAxis = vec(1, 0, 0),
	yAxis = vec(0, 1, 0),
	zAxis = vec(0, 0, 1),
	FromNormalId = function(n) return NORMALS[type(n) == "number" and n or n.Value] end,
	FromAxis = function(a) local v = type(a) == "number" and a or a.Value return ({ [0] = vec(1, 0, 0), vec(0, 1, 0), vec(0, 0, 1) })[v] end,
}
EXPORT.Vector3 = Vector3
EXPORT.Vector3int16 = { new = function(x, y, z) return vector.floor(new_v3(x, y, z)) end }

-------------------------------------------------------------------- Vector2

local V2 = {}
TYPES[V2] = "Vector2"
local function new_v2(x, y) return setmetatable({ X = tonumber(x) or 0, Y = tonumber(y) or 0 }, V2) end
local v2_methods = {
	Dot = function(a, b) return a.X * b.X + a.Y * b.Y end,
	Cross = function(a, b) return a.X * b.Y - a.Y * b.X end,
	Lerp = function(a, b, t) return new_v2(lerp(a.X, b.X, t), lerp(a.Y, b.Y, t)) end,
	Min = function(a, b) return new_v2(math.min(a.X, b.X), math.min(a.Y, b.Y)) end,
	Max = function(a, b) return new_v2(math.max(a.X, b.X), math.max(a.Y, b.Y)) end,
	Abs = function(a) return new_v2(abs(a.X), abs(a.Y)) end,
	Floor = function(a) return new_v2(math.floor(a.X), math.floor(a.Y)) end,
	Ceil = function(a) return new_v2(math.ceil(a.X), math.ceil(a.Y)) end,
	FuzzyEq = function(a, b, e) return abs(a.X - b.X) + abs(a.Y - b.Y) <= (e or 1e-5) end,
	Angle = function(a, b, signed)
		local ang = math.atan2(a.X * b.Y - a.Y * b.X, a.X * b.X + a.Y * b.Y)
		return if signed then ang else abs(ang)
	end,
}
V2.__index = function(v, k)
	if k == "Magnitude" or k == "magnitude" then return sqrt(v.X * v.X + v.Y * v.Y) end
	if k == "Unit" or k == "unit" then
		local m = sqrt(v.X * v.X + v.Y * v.Y)
		return if m > 0 then new_v2(v.X / m, v.Y / m) else new_v2(0, 0)
	end
	if k == "x" then return v.X end
	if k == "y" then return v.Y end
	local f = v2_methods[k]
	if f then return f end
	error(tostring(k) .. " is not a valid member of Vector2", 2)
end
V2.__newindex = function() error("Vector2 is read-only", 2) end
V2.__add = function(a, b) return new_v2(a.X + b.X, a.Y + b.Y) end
V2.__sub = function(a, b) return new_v2(a.X - b.X, a.Y - b.Y) end
V2.__mul = function(a, b)
	if type(a) == "number" then return new_v2(a * b.X, a * b.Y) end
	if type(b) == "number" then return new_v2(a.X * b, a.Y * b) end
	return new_v2(a.X * b.X, a.Y * b.Y)
end
V2.__div = function(a, b)
	if type(b) == "number" then return new_v2(a.X / b, a.Y / b) end
	return new_v2(a.X / b.X, a.Y / b.Y)
end
V2.__idiv = function(a, b)
	if type(b) == "number" then return new_v2(a.X // b, a.Y // b) end
	return new_v2(a.X // b.X, a.Y // b.Y)
end
V2.__unm = function(a) return new_v2(-a.X, -a.Y) end
V2.__eq = function(a, b) return a.X == b.X and a.Y == b.Y end
V2.__tostring = function(v) return string.format("%g, %g", v.X, v.Y) end
Vector2 = { new = new_v2, zero = new_v2(0, 0), one = new_v2(1, 1), xAxis = new_v2(1, 0), yAxis = new_v2(0, 1) }
EXPORT.Vector2 = Vector2
EXPORT.Vector2int16 = { new = function(x, y) return new_v2(math.floor(x or 0), math.floor(y or 0)) end }
V2_META = V2

-------------------------------------------------------------------- CFrame
-- Stored as { x, y, z, r00, r01, r02, r10, r11, r12, r20, r21, r22 }.

local CF = {}
TYPES[CF] = "CFrame"
CF_META = CF

local function raw(x, y, z, a, b, c, d, e, f, g, h, i)
	return setmetatable({ x, y, z, a, b, c, d, e, f, g, h, i }, CF)
end
cf_raw = raw

local function ortho(c)
	-- Gram-Schmidt on the columns keeps accumulated rotations rigid.
	local X = unit(vec(c[4], c[7], c[10]))
	local Y = vec(c[5], c[8], c[11])
	Y = unit(Y - X * vdot(X, Y))
	local Z = vcross(X, Y)
	return raw(c[1], c[2], c[3], X.X, Y.X, Z.X, X.Y, Y.Y, Z.Y, X.Z, Y.Z, Z.Z)
end

local function mul(A, B)
	local a, b, c, d, e, f, g, h, i = A[4], A[5], A[6], A[7], A[8], A[9], A[10], A[11], A[12]
	local x, y, z = B[1], B[2], B[3]
	return raw(
		a * x + b * y + c * z + A[1], d * x + e * y + f * z + A[2], g * x + h * y + i * z + A[3],
		a * B[4] + b * B[7] + c * B[10], a * B[5] + b * B[8] + c * B[11], a * B[6] + b * B[9] + c * B[12],
		d * B[4] + e * B[7] + f * B[10], d * B[5] + e * B[8] + f * B[11], d * B[6] + e * B[9] + f * B[12],
		g * B[4] + h * B[7] + i * B[10], g * B[5] + h * B[8] + i * B[11], g * B[6] + h * B[9] + i * B[12]
	)
end
cf_mul = mul

local function point(A, v)
	local x, y, z = v.X, v.Y, v.Z
	return vec(A[4] * x + A[5] * y + A[6] * z + A[1], A[7] * x + A[8] * y + A[9] * z + A[2], A[10] * x + A[11] * y + A[12] * z + A[3])
end
local function rotate(A, v)
	local x, y, z = v.X, v.Y, v.Z
	return vec(A[4] * x + A[5] * y + A[6] * z, A[7] * x + A[8] * y + A[9] * z, A[10] * x + A[11] * y + A[12] * z)
end
local function inverse(A)
	local a, b, c, d, e, f, g, h, i = A[4], A[5], A[6], A[7], A[8], A[9], A[10], A[11], A[12]
	local x, y, z = A[1], A[2], A[3]
	return raw(-(a * x + d * y + g * z), -(b * x + e * y + h * z), -(c * x + f * y + i * z), a, d, g, b, e, h, c, f, i)
end
cf_inverse = inverse
cf_point = point
cf_rotate = rotate

local function from_quat(x, y, z, qx, qy, qz, qw)
	local m = sqrt(qx * qx + qy * qy + qz * qz + qw * qw)
	if m == 0 then return raw(x, y, z, 1, 0, 0, 0, 1, 0, 0, 0, 1) end
	qx, qy, qz, qw = qx / m, qy / m, qz / m, qw / m
	return raw(x, y, z,
		1 - 2 * (qy * qy + qz * qz), 2 * (qx * qy - qz * qw), 2 * (qx * qz + qy * qw),
		2 * (qx * qy + qz * qw), 1 - 2 * (qx * qx + qz * qz), 2 * (qy * qz - qx * qw),
		2 * (qx * qz - qy * qw), 2 * (qy * qz + qx * qw), 1 - 2 * (qx * qx + qy * qy))
end

local function to_quat(c)
	local m00, m01, m02, m10, m11, m12, m20, m21, m22 = c[4], c[5], c[6], c[7], c[8], c[9], c[10], c[11], c[12]
	local tr = m00 + m11 + m22
	local qx, qy, qz, qw
	if tr > 0 then
		local s = sqrt(tr + 1) * 2
		qw, qx, qy, qz = 0.25 * s, (m21 - m12) / s, (m02 - m20) / s, (m10 - m01) / s
	elseif m00 > m11 and m00 > m22 then
		local s = sqrt(1 + m00 - m11 - m22) * 2
		qw, qx, qy, qz = (m21 - m12) / s, 0.25 * s, (m01 + m10) / s, (m02 + m20) / s
	elseif m11 > m22 then
		local s = sqrt(1 + m11 - m00 - m22) * 2
		qw, qx, qy, qz = (m02 - m20) / s, (m01 + m10) / s, 0.25 * s, (m12 + m21) / s
	else
		local s = sqrt(1 + m22 - m00 - m11) * 2
		qw, qx, qy, qz = (m10 - m01) / s, (m02 + m20) / s, (m12 + m21) / s, 0.25 * s
	end
	return qx, qy, qz, qw
end
cf_to_quat = to_quat

local function rx(t) local c, s = cos(t), sin(t) return raw(0, 0, 0, 1, 0, 0, 0, c, -s, 0, s, c) end
local function ry(t) local c, s = cos(t), sin(t) return raw(0, 0, 0, c, 0, s, 0, 1, 0, -s, 0, c) end
local function rz(t) local c, s = cos(t), sin(t) return raw(0, 0, 0, c, -s, 0, s, c, 0, 0, 0, 1) end

local function angles_xyz(a, b, c) return mul(mul(rx(a or 0), ry(b or 0)), rz(c or 0)) end
local function angles_yxz(a, b, c) return mul(mul(ry(b or 0), rx(a or 0)), rz(c or 0)) end

local function look_at(eye, target, up)
	up = up or vec(0, 1, 0)
	local look = unit(target - eye)
	if vmag(look) == 0 then return raw(eye.X, eye.Y, eye.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1) end
	local right = vcross(look, up)
	if vmag(right) < 1e-6 then
		-- Looking straight along up: pick any stable perpendicular.
		right = vcross(look, abs(look.Y) < 0.9 and vec(0, 1, 0) or vec(0, 0, 1))
	end
	right = unit(right)
	local u = vcross(right, look)
	return raw(eye.X, eye.Y, eye.Z, right.X, u.X, -look.X, right.Y, u.Y, -look.Y, right.Z, u.Z, -look.Z)
end

local function from_matrix(p, X, Y, Z)
	Z = Z or vcross(X, Y)
	return raw(p.X, p.Y, p.Z, X.X, Y.X, Z.X, X.Y, Y.Y, Z.Y, X.Z, Y.Z, Z.Z)
end

local function axis_angle(axis, t)
	axis = unit(axis)
	local s = sin(t / 2)
	return from_quat(0, 0, 0, axis.X * s, axis.Y * s, axis.Z * s, cos(t / 2))
end

local cf_props = {
	Position = function(c) return vec(c[1], c[2], c[3]) end,
	X = function(c) return c[1] end,
	Y = function(c) return c[2] end,
	Z = function(c) return c[3] end,
	LookVector = function(c) return vec(-c[6], -c[9], -c[12]) end,
	RightVector = function(c) return vec(c[4], c[7], c[10]) end,
	UpVector = function(c) return vec(c[5], c[8], c[11]) end,
	XVector = function(c) return vec(c[4], c[7], c[10]) end,
	YVector = function(c) return vec(c[5], c[8], c[11]) end,
	ZVector = function(c) return vec(c[6], c[9], c[12]) end,
	Rotation = function(c) return raw(0, 0, 0, c[4], c[5], c[6], c[7], c[8], c[9], c[10], c[11], c[12]) end,
}
cf_props.p = cf_props.Position
cf_props.lookVector = cf_props.LookVector
cf_props.rightVector = cf_props.RightVector
cf_props.upVector = cf_props.UpVector
cf_props.x, cf_props.y, cf_props.z = cf_props.X, cf_props.Y, cf_props.Z

local function to_xyz(c)
	local ry_ = asin(clamp(c[6], -1, 1))
	return atan2(-c[9], c[12]), ry_, atan2(-c[5], c[4])
end
local function to_yxz(c)
	local rx_ = asin(clamp(-c[9], -1, 1))
	return rx_, atan2(c[6], c[12]), atan2(c[7], c[8])
end

local cf_methods = {}
function cf_methods.Inverse(c) return inverse(c) end
function cf_methods.Lerp(a, b, t)
	if t == 0 then return a elseif t == 1 then return b end
	local ax, ay, az, aw = to_quat(a)
	local bx, by, bz, bw = to_quat(b)
	local d = ax * bx + ay * by + az * bz + aw * bw
	if d < 0 then bx, by, bz, bw, d = -bx, -by, -bz, -bw, -d end
	local k0, k1
	if d > 0.9995 then
		k0, k1 = 1 - t, t
	else
		local th = acos(d)
		local s = sin(th)
		k0, k1 = sin((1 - t) * th) / s, sin(t * th) / s
	end
	return from_quat(lerp(a[1], b[1], t), lerp(a[2], b[2], t), lerp(a[3], b[3], t),
		ax * k0 + bx * k1, ay * k0 + by * k1, az * k0 + bz * k1, aw * k0 + bw * k1)
end
function cf_methods.ToWorldSpace(c, ...)
	local n = select("#", ...)
	if n <= 1 then return mul(c, (...) or raw(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1)) end
	local out = {}
	for i = 1, n do out[i] = mul(c, (select(i, ...))) end
	return table.unpack(out)
end
function cf_methods.ToObjectSpace(c, ...)
	local inv = inverse(c)
	local n = select("#", ...)
	if n <= 1 then return mul(inv, (...) or raw(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1)) end
	local out = {}
	for i = 1, n do out[i] = mul(inv, (select(i, ...))) end
	return table.unpack(out)
end
function cf_methods.PointToWorldSpace(c, ...)
	local out = {}
	for i, v in { ... } do out[i] = point(c, v) end
	return table.unpack(out)
end
function cf_methods.PointToObjectSpace(c, ...)
	local inv = inverse(c)
	local out = {}
	for i, v in { ... } do out[i] = point(inv, v) end
	return table.unpack(out)
end
function cf_methods.VectorToWorldSpace(c, ...)
	local out = {}
	for i, v in { ... } do out[i] = rotate(c, v) end
	return table.unpack(out)
end
function cf_methods.VectorToObjectSpace(c, ...)
	local inv = inverse(c)
	local out = {}
	for i, v in { ... } do out[i] = rotate(inv, v) end
	return table.unpack(out)
end
function cf_methods.GetComponents(c) return table.unpack(c, 1, 12) end
cf_methods.components = cf_methods.GetComponents
function cf_methods.ToEulerAnglesXYZ(c) return to_xyz(c) end
function cf_methods.ToEulerAnglesYXZ(c) return to_yxz(c) end
function cf_methods.ToOrientation(c) return to_yxz(c) end
function cf_methods.ToAxisAngle(c)
	local qx, qy, qz, qw = to_quat(c)
	qw = clamp(qw, -1, 1)
	local angle = 2 * acos(qw)
	local s = sqrt(1 - qw * qw)
	if s < 1e-6 then return vec(1, 0, 0), 0 end
	return vec(qx / s, qy / s, qz / s), angle
end
function cf_methods.Orthonormalize(c) return ortho(c) end
function cf_methods.FuzzyEq(a, b, e)
	e = e or 1e-5
	for i = 1, 12 do if abs(a[i] - b[i]) > e then return false end end
	return true
end
cf_methods.inverse = cf_methods.Inverse
cf_methods.lerp = cf_methods.Lerp
cf_methods.toWorldSpace = cf_methods.ToWorldSpace
cf_methods.toObjectSpace = cf_methods.ToObjectSpace
cf_methods.pointToWorldSpace = cf_methods.PointToWorldSpace
cf_methods.pointToObjectSpace = cf_methods.PointToObjectSpace
cf_methods.vectorToWorldSpace = cf_methods.VectorToWorldSpace
cf_methods.vectorToObjectSpace = cf_methods.VectorToObjectSpace
cf_methods.toEulerAnglesXYZ = cf_methods.ToEulerAnglesXYZ
cf_methods.toAxisAngle = cf_methods.ToAxisAngle

CF.__index = function(c, k)
	local p = cf_props[k]
	if p then return p(c) end
	local f = cf_methods[k]
	if f then return f end
	error(tostring(k) .. " is not a valid member of CFrame", 2)
end
CF.__newindex = function(_, k) error(tostring(k) .. " cannot be assigned to", 2) end
CF.__mul = function(a, b)
	if type(b) == "vector" then return point(a, b) end
	if getmetatable(b) ~= CF then error("invalid argument #2 (CFrame or Vector3 expected)", 2) end
	return mul(a, b)
end
CF.__add = function(a, v) return raw(a[1] + v.X, a[2] + v.Y, a[3] + v.Z, table.unpack(a, 4, 12)) end
CF.__sub = function(a, v) return raw(a[1] - v.X, a[2] - v.Y, a[3] - v.Z, table.unpack(a, 4, 12)) end
CF.__eq = function(a, b)
	for i = 1, 12 do if a[i] ~= b[i] then return false end end
	return true
end
CF.__tostring = function(c)
	local parts = {}
	for i = 1, 12 do parts[i] = string.format("%g", c[i]) end
	return table.concat(parts, ", ")
end

local IDENTITY = raw(0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1)
CF_IDENTITY = IDENTITY

local function cf_new(...)
	local n = select("#", ...)
	if n == 0 then return IDENTITY end
	local a, b = ...
	if type(a) == "vector" then
		if n == 1 then return raw(a.X, a.Y, a.Z, 1, 0, 0, 0, 1, 0, 0, 0, 1) end
		return look_at(a, b)
	end
	local t = { ... }
	if n == 3 then return raw(t[1], t[2], t[3], 1, 0, 0, 0, 1, 0, 0, 0, 1) end
	if n == 7 then return from_quat(t[1], t[2], t[3], t[4], t[5], t[6], t[7]) end
	if n == 12 then return raw(table.unpack(t, 1, 12)) end
	error("Invalid number of arguments: " .. n, 2)
end

CFrame = {
	new = cf_new,
	identity = IDENTITY,
	lookAt = look_at,
	lookAlong = function(at, dir, up) return look_at(at, at + dir, up) end,
	Angles = angles_xyz,
	fromEulerAnglesXYZ = angles_xyz,
	fromEulerAnglesYXZ = angles_yxz,
	fromOrientation = angles_yxz,
	fromEulerAngles = function(a, b, c, order)
		local o = order and order.Name or "XYZ"
		local r = { X = rx(a or 0), Y = ry(b or 0), Z = rz(c or 0) }
		return mul(mul(r[o:sub(1, 1)], r[o:sub(2, 2)]), r[o:sub(3, 3)])
	end,
	fromAxisAngle = axis_angle,
	fromMatrix = from_matrix,
}
EXPORT.CFrame = CFrame

-------------------------------------------------------------------- Color3

local C3 = {}
TYPES[C3] = "Color3"
local function c3(r, g, b) return setmetatable({ R = r or 0, G = g or 0, B = b or 0 }, C3) end
color3 = c3
local function to_hsv(c)
	local r, g, b = c.R, c.G, c.B
	local mx, mn = math.max(r, g, b), math.min(r, g, b)
	local d = mx - mn
	local h = 0
	if d > 0 then
		if mx == r then h = ((g - b) / d) % 6
		elseif mx == g then h = (b - r) / d + 2
		else h = (r - g) / d + 4 end
		h /= 6
	end
	return h, if mx == 0 then 0 else d / mx, mx
end
local function from_hsv(h, s, v)
	h = (h % 1) * 6
	local i = math.floor(h)
	local f = h - i
	local p, q, t = v * (1 - s), v * (1 - s * f), v * (1 - s * (1 - f))
	local r, g, b
	if i == 0 then r, g, b = v, t, p
	elseif i == 1 then r, g, b = q, v, p
	elseif i == 2 then r, g, b = p, v, t
	elseif i == 3 then r, g, b = p, q, v
	elseif i == 4 then r, g, b = t, p, v
	else r, g, b = v, p, q end
	return c3(r, g, b)
end
local c3_methods = {
	Lerp = function(a, b, t) return c3(lerp(a.R, b.R, t), lerp(a.G, b.G, t), lerp(a.B, b.B, t)) end,
	ToHSV = to_hsv,
	ToHex = function(c)
		return string.format("%02X%02X%02X", math.round(clamp(c.R, 0, 1) * 255), math.round(clamp(c.G, 0, 1) * 255), math.round(clamp(c.B, 0, 1) * 255))
	end,
}
C3.__index = function(c, k)
	if k == "r" then return c.R elseif k == "g" then return c.G elseif k == "b" then return c.B end
	local f = c3_methods[k]
	if f then return f end
	error(tostring(k) .. " is not a valid member of Color3", 2)
end
C3.__newindex = function() error("Color3 is read-only", 2) end
C3.__eq = function(a, b) return a.R == b.R and a.G == b.G and a.B == b.B end
C3.__tostring = function(c) return string.format("%g, %g, %g", c.R, c.G, c.B) end
Color3 = {
	new = function(r, g, b) return c3(r or 0, g or 0, b or 0) end,
	fromRGB = function(r, g, b) return c3((r or 0) / 255, (g or 0) / 255, (b or 0) / 255) end,
	fromHSV = from_hsv,
	toHSV = to_hsv,
	fromHex = function(hex)
		hex = hex:gsub("#", "")
		return c3(tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255)
	end,
}
EXPORT.Color3 = Color3
C3_META = C3

-------------------------------------------------------------------- BrickColor

local BC = {}
TYPES[BC] = "BrickColor"
local PALETTE = {
	{ 1, "White", 242, 243, 243 }, { 5, "Brick yellow", 215, 197, 154 }, { 18, "Nougat", 204, 142, 105 },
	{ 21, "Bright red", 196, 40, 28 }, { 23, "Bright blue", 13, 105, 172 }, { 24, "Bright yellow", 245, 205, 48 },
	{ 26, "Black", 27, 42, 53 }, { 28, "Dark green", 40, 127, 71 }, { 37, "Bright green", 75, 151, 75 },
	{ 38, "Dark orange", 160, 95, 53 }, { 45, "Light blue", 180, 210, 228 }, { 102, "Medium blue", 110, 153, 202 },
	{ 104, "Bright violet", 107, 50, 124 }, { 105, "Br. yellowish orange", 226, 155, 64 },
	{ 106, "Bright orange", 218, 133, 65 }, { 119, "Br. yellowish green", 164, 189, 71 },
	{ 135, "Sand blue", 116, 134, 157 }, { 141, "Earth green", 39, 70, 45 }, { 192, "Reddish brown", 105, 64, 40 },
	{ 194, "Medium stone grey", 163, 162, 165 }, { 199, "Dark stone grey", 99, 95, 98 },
	{ 208, "Light stone grey", 229, 228, 223 }, { 217, "Brown", 124, 92, 70 }, { 226, "Cool yellow", 253, 234, 141 },
	{ 1001, "Institutional white", 248, 248, 248 }, { 1002, "Mid gray", 205, 205, 205 },
	{ 1003, "Really black", 17, 17, 17 }, { 1004, "Really red", 255, 0, 0 }, { 1005, "Deep orange", 255, 176, 0 },
	{ 1009, "New Yeller", 255, 255, 0 }, { 1010, "Really blue", 0, 0, 255 }, { 1011, "Navy blue", 0, 32, 96 },
	{ 1013, "Cyan", 4, 175, 236 }, { 1015, "Magenta", 170, 0, 170 }, { 1016, "Pink", 255, 102, 204 },
	{ 1017, "Deep orange", 255, 175, 0 }, { 1019, "Toothpaste", 0, 255, 255 }, { 1020, "Lime green", 0, 255, 0 },
	{ 1031, "Royal purple", 98, 37, 209 }, { 1032, "Hot pink", 255, 0, 191 }, { 1023, "Lavender", 140, 91, 159 },
	{ 1030, "Pastel brown", 255, 204, 153 }, { 1025, "Pastel orange", 255, 201, 201 },
	{ 311, "Fossil", 159, 161, 172 }, { 316, "Steel blue", 82, 124, 174 }, { 362, "Bronze", 126, 104, 63 },
}
local by_name, by_number = {}, {}
local function make_bc(entry)
	local b = setmetatable({ Number = entry[1], Name = entry[2], Color = c3(entry[3] / 255, entry[4] / 255, entry[5] / 255) }, BC)
	by_number[entry[1]] = by_number[entry[1]] or b
	by_name[entry[2]] = by_name[entry[2]] or b
	return b
end
local all_bc = {}
for _, e in PALETTE do table.insert(all_bc, make_bc(e)) end
local function nearest_bc(c)
	local best, bd = all_bc[1], math.huge
	for _, b in all_bc do
		local d = (b.Color.R - c.R) ^ 2 + (b.Color.G - c.G) ^ 2 + (b.Color.B - c.B) ^ 2
		if d < bd then best, bd = b, d end
	end
	return best
end
BC.__index = function(b, k)
	if k == "r" then return b.Color.R elseif k == "g" then return b.Color.G elseif k == "b" then return b.Color.B end
	error(tostring(k) .. " is not a valid member of BrickColor", 2)
end
BC.__eq = function(a, b) return a.Number == b.Number end
BC.__tostring = function(b) return b.Name end
local function bc_new(a, g, b)
	if type(a) == "string" then return by_name[a] or by_number[194] end
	if type(a) == "number" and g == nil then return by_number[a] or by_number[194] end
	if type(a) == "number" then return nearest_bc(c3(a, g, b)) end
	if getmetatable(a) == C3 then return nearest_bc(a) end
	return by_number[194]
end
BrickColor = {
	new = bc_new,
	palette = function(i) return all_bc[(i % #all_bc) + 1] end,
	random = function() return all_bc[math.random(1, #all_bc)] end,
	White = function() return by_number[1] end,
	Gray = function() return by_number[194] end,
	DarkGray = function() return by_number[199] end,
	Black = function() return by_number[26] end,
	Red = function() return by_number[21] end,
	Yellow = function() return by_number[24] end,
	Green = function() return by_number[28] end,
	Blue = function() return by_number[23] end,
}
EXPORT.BrickColor = BrickColor
BC_META = BC

-------------------------------------------------------------------- simple value types

local function value_type(name, fields, extra)
	local mt = {}
	TYPES[mt] = name
	local members = extra or {}
	mt.__index = function(self, k)
		local m = members[k]
		if m ~= nil then
			if type(m) == "function" and members.__props and members.__props[k] then return m(self) end
			return m
		end
		error(tostring(k) .. " is not a valid member of " .. name, 2)
	end
	mt.__newindex = function() error(name .. " is read-only", 2) end
	mt.__tostring = function(self)
		local out = {}
		for i, f in fields do out[i] = tostring(rawget(self, f)) end
		return "{" .. table.concat(out, ", ") .. "}"
	end
	mt.__eq = function(a, b)
		for _, f in fields do if rawget(a, f) ~= rawget(b, f) then return false end end
		return true
	end
	return mt
end

local UDIM = value_type("UDim", { "Scale", "Offset" })
local function udim(s, o) return setmetatable({ Scale = s or 0, Offset = o or 0 }, UDIM) end
UDIM.__add = function(a, b) return udim(a.Scale + b.Scale, a.Offset + b.Offset) end
UDIM.__sub = function(a, b) return udim(a.Scale - b.Scale, a.Offset - b.Offset) end
UDIM.__unm = function(a) return udim(-a.Scale, -a.Offset) end
EXPORT.UDim = { new = udim }

local UDIM2
local udim2_members = {
	__props = {},
	Lerp = function(a, b, t)
		return setmetatable({ X = udim(lerp(a.X.Scale, b.X.Scale, t), lerp(a.X.Offset, b.X.Offset, t)),
			Y = udim(lerp(a.Y.Scale, b.Y.Scale, t), lerp(a.Y.Offset, b.Y.Offset, t)) }, UDIM2)
	end,
}
udim2_members.Width = function(u) return u.X end
udim2_members.Height = function(u) return u.Y end
udim2_members.__props.Width = true
udim2_members.__props.Height = true
UDIM2 = value_type("UDim2", { "X", "Y" }, udim2_members)
local function udim2(xs, xo, ys, yo)
	if getmetatable(xs) == UDIM then return setmetatable({ X = xs, Y = xo }, UDIM2) end
	return setmetatable({ X = udim(xs, xo), Y = udim(ys, yo) }, UDIM2)
end
UDIM2.__add = function(a, b) return setmetatable({ X = a.X + b.X, Y = a.Y + b.Y }, UDIM2) end
UDIM2.__sub = function(a, b) return setmetatable({ X = a.X - b.X, Y = a.Y - b.Y }, UDIM2) end
UDIM2.__eq = function(a, b) return a.X == b.X and a.Y == b.Y end
UDIM2.__tostring = function(u) return string.format("{%g, %g}, {%g, %g}", u.X.Scale, u.X.Offset, u.Y.Scale, u.Y.Offset) end
EXPORT.UDim2 = {
	new = udim2,
	fromScale = function(x, y) return udim2(x, 0, y, 0) end,
	fromOffset = function(x, y) return udim2(0, x, 0, y) end,
}
UDIM_META, UDIM2_META = UDIM, UDIM2

local NR = value_type("NumberRange", { "Min", "Max" })
EXPORT.NumberRange = { new = function(a, b) return setmetatable({ Min = a, Max = b or a }, NR) end }

local KP = value_type("NumberSequenceKeypoint", { "Time", "Value", "Envelope" })
EXPORT.NumberSequenceKeypoint = { new = function(t, v, e) return setmetatable({ Time = t, Value = v, Envelope = e or 0 }, KP) end }
local NS = value_type("NumberSequence", { "Keypoints" })
EXPORT.NumberSequence = {
	new = function(a, b)
		if type(a) == "table" then return setmetatable({ Keypoints = a }, NS) end
		return setmetatable({ Keypoints = { EXPORT.NumberSequenceKeypoint.new(0, a), EXPORT.NumberSequenceKeypoint.new(1, b or a) } }, NS)
	end,
}
local CKP = value_type("ColorSequenceKeypoint", { "Time", "Value" })
EXPORT.ColorSequenceKeypoint = { new = function(t, v) return setmetatable({ Time = t, Value = v }, CKP) end }
local CS = value_type("ColorSequence", { "Keypoints" })
EXPORT.ColorSequence = {
	new = function(a, b)
		if type(a) == "table" and getmetatable(a) ~= C3 then return setmetatable({ Keypoints = a }, CS) end
		return setmetatable({ Keypoints = { EXPORT.ColorSequenceKeypoint.new(0, a), EXPORT.ColorSequenceKeypoint.new(1, b or a) } }, CS)
	end,
}

local RECT_members = { __props = {} }
RECT_members.Width = function(r) return r.Max.X - r.Min.X end
RECT_members.Height = function(r) return r.Max.Y - r.Min.Y end
RECT_members.__props.Width, RECT_members.__props.Height = true, true
local RECT = value_type("Rect", { "Min", "Max" }, RECT_members)
EXPORT.Rect = {
	new = function(a, b, c, d)
		if type(a) == "number" then return setmetatable({ Min = new_v2(a, b), Max = new_v2(c, d) }, RECT) end
		return setmetatable({ Min = a or new_v2(), Max = b or new_v2() }, RECT)
	end,
}

local RAY
local ray_members = { __props = {} }
ray_members.Unit = function(r) return setmetatable({ Origin = r.Origin, Direction = unit(r.Direction) }, RAY) end
ray_members.__props.Unit = true
ray_members.ClosestPoint = function(r, p)
	local d = unit(r.Direction)
	return r.Origin + d * math.max(0, vdot(p - r.Origin, d))
end
ray_members.Distance = function(r, p) return vmag(p - ray_members.ClosestPoint(r, p)) end
RAY = value_type("Ray", { "Origin", "Direction" }, ray_members)
EXPORT.Ray = { new = function(o, d) return setmetatable({ Origin = o or ZERO, Direction = d or ZERO }, RAY) end }

local REGION = value_type("Region3", { "CFrame", "Size" }, { ExpandToGrid = function(r) return r end })
EXPORT.Region3 = {
	new = function(a, b)
		a, b = a or ZERO, b or ZERO
		local mn, mx = vector.min(a, b), vector.max(a, b)
		local c = (mn + mx) / 2
		return setmetatable({ CFrame = cf_new(c), Size = mx - mn }, REGION)
	end,
}
EXPORT.Region3int16 = EXPORT.Region3

local TI = value_type("TweenInfo", { "Time", "EasingStyle", "EasingDirection", "RepeatCount", "Reverses", "DelayTime" })
EXPORT.TweenInfo = {
	new = function(t, style, dir, rep, rev, delay)
		return setmetatable({
			Time = t or 1, EasingStyle = style or Enum.EasingStyle.Quad, EasingDirection = dir or Enum.EasingDirection.Out,
			RepeatCount = rep or 0, Reverses = rev or false, DelayTime = delay or 0,
		}, TI)
	end,
}

local PP = value_type("PhysicalProperties", { "Density", "Friction", "Elasticity", "FrictionWeight", "ElasticityWeight" })
EXPORT.PhysicalProperties = {
	new = function(d, f, e, fw, ew)
		if type(d) ~= "number" then
			local m = d and d.Name or "Plastic"
			local f2 = ({ Ice = 0.02, Rubber = 0.9, Metal = 0.4, Wood = 0.48, Grass = 0.4, Sand = 0.5 })[m] or 0.3
			return setmetatable({ Density = 0.7, Friction = f2, Elasticity = 0.5, FrictionWeight = 1, ElasticityWeight = 1 }, PP)
		end
		return setmetatable({ Density = d, Friction = f or 0.3, Elasticity = e or 0.5, FrictionWeight = fw or 1, ElasticityWeight = ew or 1 }, PP)
	end,
}
PP_META = PP

local AXES = value_type("Axes", { "X", "Y", "Z" })
EXPORT.Axes = { new = function(...) local s = { X = false, Y = false, Z = false } for _, a in { ... } do s[a.Name] = true end return setmetatable(s, AXES) end }
local FACES = value_type("Faces", { "Top", "Bottom", "Left", "Right", "Back", "Front" })
EXPORT.Faces = { new = function(...) local s = { Top = false, Bottom = false, Left = false, Right = false, Back = false, Front = false } for _, a in { ... } do s[a.Name] = true end return setmetatable(s, FACES) end }

local FONT = value_type("Font", { "Family", "Weight", "Style" })
EXPORT.Font = {
	new = function(f, w, s) return setmetatable({ Family = f, Weight = w or Enum.FontWeight.Regular, Style = s or Enum.FontStyle.Normal, Bold = false }, FONT) end,
	fromEnum = function(e) return setmetatable({ Family = "rbxasset://fonts/families/" .. e.Name .. ".json", Weight = Enum.FontWeight.Regular, Style = Enum.FontStyle.Normal, Bold = false }, FONT) end,
	fromName = function(n, w, s) return setmetatable({ Family = "rbxasset://fonts/families/" .. n .. ".json", Weight = w or Enum.FontWeight.Regular, Style = s or Enum.FontStyle.Normal, Bold = false }, FONT) end,
	fromId = function(id, w, s) return setmetatable({ Family = "rbxassetid://" .. id, Weight = w or Enum.FontWeight.Regular, Style = s or Enum.FontStyle.Normal, Bold = false }, FONT) end,
}

local DT = value_type("DateTime", { "UnixTimestampMillis" }, { __props = {} })
local function dt_new(ms) return setmetatable({ UnixTimestampMillis = ms, UnixTimestamp = ms // 1000 }, DT) end
EXPORT.DateTime = {
	now = function() return dt_new(math.floor(native.unix() * 1000)) end,
	fromUnixTimestamp = function(s) return dt_new(math.floor(s * 1000)) end,
	fromUnixTimestampMillis = dt_new,
}

-------------------------------------------------------------------- Random

local RNG = {}
TYPES[RNG] = "Random"
RNG.__index = RNG
local function next_u32(r)
	local x = r._s
	x = bit32.bxor(x, bit32.lshift(x, 13))
	x = bit32.bxor(x, bit32.rshift(x, 17))
	x = bit32.bxor(x, bit32.lshift(x, 5))
	r._s = x
	return x
end
function RNG:NextNumber(a, b)
	local f = next_u32(self) / 4294967296
	if a == nil then return f end
	return a + (b - a) * f
end
function RNG:NextInteger(a, b) return a + math.floor(self:NextNumber() * (b - a + 1)) end
function RNG:NextUnitVector()
	local z = self:NextNumber(-1, 1)
	local t = self:NextNumber(0, math.pi * 2)
	local r = sqrt(1 - z * z)
	return vec(r * cos(t), r * sin(t), z)
end
function RNG:Shuffle(t)
	for i = #t, 2, -1 do
		local j = self:NextInteger(1, i)
		t[i], t[j] = t[j], t[i]
	end
end
function RNG:Clone() return setmetatable({ _s = self._s }, RNG) end
EXPORT.Random = {
	new = function(seed)
		seed = seed and math.floor(seed) or math.floor(native.clock() * 1e6)
		local s = bit32.band(seed, 0xFFFFFFFF)
		if s == 0 then s = 0x9E3779B9 end
		local r = setmetatable({ _s = s }, RNG)
		for _ = 1, 4 do next_u32(r) end
		return r
	end,
}

-------------------------------------------------------------------- raycast params & results

local RP = {}
TYPES[RP] = "RaycastParams"
RP.__index = {
	AddToFilter = function(self, x)
		if type(x) == "table" and not is_instance(x) then
			for _, i in x do table.insert(self.FilterDescendantsInstances, i) end
		else
			table.insert(self.FilterDescendantsInstances, x)
		end
	end,
}
EXPORT.RaycastParams = {
	new = function(init)
		local p = setmetatable({
			FilterDescendantsInstances = {}, FilterType = Enum.RaycastFilterType.Exclude, IgnoreWater = false,
			CollisionGroup = "Default", RespectCanCollide = false, BruteForceAllSlow = false,
		}, RP)
		if init then for k, v in init do p[k] = v end end
		return p
	end,
}
local OP = {}
TYPES[OP] = "OverlapParams"
OP.__index = RP.__index
EXPORT.OverlapParams = {
	new = function(init)
		local p = setmetatable({
			FilterDescendantsInstances = {}, FilterType = Enum.RaycastFilterType.Exclude, MaxParts = 0,
			CollisionGroup = "Default", RespectCanCollide = false, BruteForceAllSlow = false,
		}, OP)
		if init then for k, v in init do p[k] = v end end
		return p
	end,
}
local RR = {}
TYPES[RR] = "RaycastResult"
RR.__index = function(_, k) error(tostring(k) .. " is not a valid member of RaycastResult", 2) end
RR.__tostring = function() return "RaycastResult" end
function raycast_result(inst, pos, normal, dist, material)
	return setmetatable({ Instance = inst, Position = pos, Normal = normal, Distance = dist, Material = material }, RR)
end
