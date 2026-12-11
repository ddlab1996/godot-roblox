--!nocheck
-- Godot-project assets behind Roblox APIs. MeshId/SoundId/AnimationId may be
-- res:// paths; anything else behaves like an unloaded Roblox asset.

local native = native
local vec = vector.create
local DATA = DATA

local function is_res(s) return type(s) == "string" and s:sub(1, 6) == "res://" end

-------------------------------------------------------------------- MeshPart visuals

local function place_visual(self, d)
	if not d.mesh_size then return end
	local raw = d.attrs.PivotAtOrigin == true
	local s = raw and vec(1, 1, 1) or d.p.Size / vector.max(d.mesh_size, vec(1e-4, 1e-4, 1e-4))
	local offset = raw and CF_IDENTITY or CFrame.new(-d.mesh_center * s)
	native.body_visual_transform(d.body, s.X, s.Y, s.Z, table.unpack(offset, 1, 12))
end

local function style_visual(d)
	if not d.mesh_size then return end
	local t = 1 - (1 - d.p.Transparency) * (1 - (d.p.LocalTransparencyModifier or 0))
	local tint = d.visual_tint
	if tint then native.body_visual_style(d.body, t, tint.R, tint.G, tint.B, d.visual_tint_alpha or 1)
	else native.body_visual_style(d.body, t) end
end

local function load_mesh(self, d)
	local id = d.p.MeshId
	if not is_res(id) then return end
	local path = id:match("^[^#]+")
	local size, clips, center = native.body_set_visual(d.body, path)
	if not size then return end
	d.clips = clips
	-- Models are centered in the part like on Roblox, unless PivotAtOrigin is set.
	d.mesh_size = size
	d.mesh_center = center
	if not d.size_set then
		d.p.Size = size
		native.body_set_shape(d.body, 0, size)
	end
	place_visual(self, d)
	style_visual(d)
	if d.p.CollisionFidelity == Enum.CollisionFidelity.PreciseConvexDecomposition then
		native.body_set_trimesh(d.body, path)
	end
end

local mp = CLASSES.MeshPart
mp.own_props.MeshId.changed = function(self, d) load_mesh(self, d) end
mp.own_props.CollisionFidelity.changed = function(self, d)
	if is_res(d.p.MeshId) and d.p.CollisionFidelity == Enum.CollisionFidelity.PreciseConvexDecomposition then
		native.body_set_trimesh(d.body, d.p.MeshId:match("^[^#]+"))
	end
end
local base_size_changed = CLASSES.BasePart.own_props.Size.changed
mp.own_props.MeshSize = { readonly = true, get = function(_, d) return d.mesh_size or d.p.Size end }
-- Size on a MeshPart scales its model.
local size_spec = table.clone(CLASSES.BasePart.own_props.Size)
size_spec.changed = function(self, d, v)
	d.size_set = true
	base_size_changed(self, d, v)
	place_visual(self, d)
end
mp.own_props.Size = size_spec
local t_spec = table.clone(CLASSES.BasePart.own_props.Transparency)
local base_t = t_spec.changed
t_spec.changed = function(self, d, v) base_t(self, d, v) style_visual(d) end
mp.own_props.Transparency = t_spec
local ltm_spec = table.clone(CLASSES.BasePart.own_props.LocalTransparencyModifier)
local base_ltm = ltm_spec.changed
ltm_spec.changed = function(self, d, v) base_ltm(self, d, v) style_visual(d) end
mp.own_props.LocalTransparencyModifier = ltm_spec
mp.own_props.TextureID = { default = "", type = "string" }
mp.after_clone = function(self, d) load_mesh(self, d) end

-- Scripts may tint a model (used for ghost/stun flashes): Color with
-- attribute "TintModel" = alpha applies an unshaded override.
local base_attr = CLASSES.Instance.methods.SetAttribute
CLASSES.Instance.methods.SetAttribute = function(self, name, value)
	base_attr(self, name, value)
	local d = DATA[self]
	if d.cls.name == "MeshPart" and d.mesh_size then
		if name == "TintModel" then
			if value and value > 0 then d.visual_tint, d.visual_tint_alpha = d.p.Color, value
			else d.visual_tint = nil end
			style_visual(d)
		elseif name == "PivotAtOrigin" then
			place_visual(self, d)
		end
	end
end

proplist_reset()

-------------------------------------------------------------------- animation tracks on GLB clips

local function animated_part(animator)
	local cur = DATA[animator].parent
	local model = cur and (class_is_a(DATA[cur].cls, "Model") and cur or DATA[cur].parent)
	if not model then return nil end
	local found
	for_each_descendant(model, function(x)
		local xd = DATA[x]
		if not found and xd.cls.name == "MeshPart" and xd.clips and #xd.clips > 0 then found = x end
	end)
	return found
end

local function clip_name(anim)
	local id = DATA[anim].p.AnimationId or ""
	return id:match("#(.+)$") or (not id:find("rbxassetid") and id ~= "" and id) or nil
end

local track = CLASSES.AnimationTrack
local base_play, base_stop = track.methods.Play, track.methods.Stop
track.methods.Play = function(self, fade, weight, speed)
	local d = DATA[self]
	local part = d.animator and animated_part(d.animator)
	local clip = d.p.Animation and clip_name(d.p.Animation)
	if part and clip then
		local length = native.body_play(DATA[part].body, clip, fade or 0.1, (speed or d.p.Speed or 1), d.p.Looped)
		if length then
			d.p.Length = length
			d.native_part = part
			local animator = DATA[d.animator]
			-- One clip plays at a time on a Godot AnimationPlayer.
			for _, other in table.clone(animator.playing) do
				if other ~= self then base_stop(other) end
			end
		end
	end
	base_play(self, fade, weight, speed)
end
track.methods.AdjustSpeed = function(self, s)
	local d = DATA[self]
	set_prop(self, d, "Speed", s or 1, true)
	if d.native_part and d.p.IsPlaying then native.body_anim_speed(DATA[d.native_part].body, s or 1) end
end
track.methods.Stop = function(self, fade)
	base_stop(self, fade)
end
proplist_reset()

-------------------------------------------------------------------- sounds

local snd = CLASSES.Sound
local base_sound = { Play = snd.methods.Play, Stop = snd.methods.Stop, Pause = snd.methods.Pause, Resume = snd.methods.Resume }
local function stop_native(d)
	if d.audio then native.audio_stop(d.audio) d.audio = nil end
end
snd.methods.Play = function(self)
	local d = DATA[self]
	if not is_res(d.p.SoundId) then return base_sound.Play(self) end
	stop_native(d)
	d.audio = native.audio_play(d.p.SoundId, d.p.Volume, d.p.Looped, d.p.PlaybackSpeed)
	d.p.Playing = true
	fire_event(d, "Played", d.p.SoundId)
	local id = d.audio
	task.spawn(function()
		while d.audio == id do
			task.wait(0.25)
			if d.audio == id and not native.audio_playing(id) then
				if d.p.Looped then
					d.audio = native.audio_play(d.p.SoundId, d.p.Volume, true, d.p.PlaybackSpeed)
					id = d.audio
					fire_event(d, "DidLoop", d.p.SoundId, 1)
				else
					d.audio = nil
					d.p.Playing = false
					fire_event(d, "Ended", d.p.SoundId)
				end
			end
		end
	end)
end
snd.methods.Stop = function(self)
	local d = DATA[self]
	stop_native(d)
	base_sound.Stop(self)
end
snd.methods.Pause = function(self)
	local d = DATA[self]
	stop_native(d)
	base_sound.Pause(self)
end
snd.methods.Resume = function(self) snd.methods.Play(self) end
snd.own_props.Volume = { default = 0.5, type = "number", changed = function(_, d, v) if d.audio then native.audio_volume(d.audio, v) end end }
snd.destroyed = function(_, d) stop_native(d) end
proplist_reset()

-------------------------------------------------------------------- point lights

local function refresh_light(self, d)
	local parent = d.parent
	local part = parent and class_is_a(DATA[parent].cls, "BasePart") and parent
	if d.light_body and d.light_body ~= (part and DATA[part].body) then
		pcall(native.body_light, d.light_body, false, 0, 0, 0, 0, 0, false)
		d.light_body = nil
	end
	if not part then return end
	local pd = DATA[part]
	local c = d.p.Color
	native.body_light(pd.body, d.p.Enabled ~= false and not d.destroyed, c.R, c.G, c.B, d.p.Range or 8, (d.p.Brightness or 1), d.p.Shadows == true)
	d.light_body = pd.body
end
for _, name in { "PointLight", "SpotLight", "SurfaceLight" } do
	local cls = CLASSES[name]
	cls.ancestry = function(self, d) refresh_light(self, d) end
	cls.destroyed = function(self, d) d.destroyed = true refresh_light(self, d) end
end
local base_loose_set = set_prop
-- Light properties are loose; refresh on any assignment.
local light_watch = { Color = true, Range = true, Brightness = true, Enabled = true, Shadows = true }
set_prop = function(self, d, k, v, internal)
	base_loose_set(self, d, k, v, internal)
	if light_watch[k] and (d.cls.name == "PointLight" or d.cls.name == "SpotLight" or d.cls.name == "SurfaceLight") then
		refresh_light(self, d)
	end
end

-------------------------------------------------------------------- particle emitters
-- ParticleEmitter -> native CPUParticles3D on the parent part (or the part holding the parent
-- Attachment). Color/Transparency/Size sequences become gradients and curves.

local NORMAL_DIR = {
	[Enum.NormalId.Top] = { x = 0, y = 1, z = 0 }, [Enum.NormalId.Bottom] = { x = 0, y = -1, z = 0 },
	[Enum.NormalId.Front] = { x = 0, y = 0, z = -1 }, [Enum.NormalId.Back] = { x = 0, y = 0, z = 1 },
	[Enum.NormalId.Right] = { x = 1, y = 0, z = 0 }, [Enum.NormalId.Left] = { x = -1, y = 0, z = 0 },
}
local next_emitter = 0

local function seq_sample(kps, t)
	if #kps == 0 then return 0 end
	if t <= kps[1].Time then return kps[1].Value end
	for i = 2, #kps do
		local a, b = kps[i - 1], kps[i]
		if t <= b.Time then
			local k = if b.Time > a.Time then (t - a.Time) / (b.Time - a.Time) else 0
			if typeof(a.Value) == "Color3" then return a.Value:Lerp(b.Value, k) end
			return a.Value + (b.Value - a.Value) * k
		end
	end
	return kps[#kps].Value
end

local function emitter_part(d)
	local parent = d.parent
	if not parent then return nil end
	local pd = DATA[parent]
	if class_is_a(pd.cls, "BasePart") then return parent end
	if pd.cls.name == "Attachment" and pd.parent and class_is_a(DATA[pd.parent].cls, "BasePart") then return pd.parent end
	return nil
end

local function emitter_settings(d, part)
	local p = d.p
	local function range(v, def)
		if type(v) == "table" and v.Min then return v.Min, v.Max end
		if type(v) == "number" then return v, v end
		return def, def
	end
	local life_min, life_max = range(p.Lifetime, 1)
	local speed_min, speed_max = range(p.Speed, 5)
	local rot_min, rot_max = range(p.Rotation, 0)
	local rs_min, rs_max = range(p.RotSpeed, 0)
	-- colour + alpha keyed at every time either sequence has a keypoint
	local ck = p.Color and p.Color.Keypoints or {}
	local tk = p.Transparency and p.Transparency.Keypoints or {}
	local times, seen = {}, {}
	for _, kp in ck do if not seen[kp.Time] then seen[kp.Time] = true table.insert(times, kp.Time) end end
	for _, kp in tk do if not seen[kp.Time] then seen[kp.Time] = true table.insert(times, kp.Time) end end
	table.sort(times)
	local colors = {}
	for _, t in times do
		local c = if #ck > 0 then seq_sample(ck, t) else Color3.new(1, 1, 1)
		local tr = if #tk > 0 then seq_sample(tk, t) else 0
		table.insert(colors, { t = t, r = c.R, g = c.G, b = c.B, a = math.clamp(1 - tr, 0, 1) })
	end
	local sizes = {}
	for _, kp in (p.Size and p.Size.Keypoints or {}) do
		table.insert(sizes, { t = kp.Time, s = kp.Value })
	end
	local spread = p.SpreadAngle or Vector2.new(0, 0)
	local acc = p.Acceleration or Vector3.zero
	local size = DATA[part].p.Size
	local tex = tostring(p.Texture or "")
	return {
		enabled = p.Enabled ~= false, rate = p.Rate or 20,
		life_min = life_min, life_max = life_max, speed_min = speed_min, speed_max = speed_max,
		rot_min = rot_min, rot_max = rot_max, rotspeed_min = rs_min, rotspeed_max = rs_max,
		spread = math.max(spread.X, spread.Y), dir = NORMAL_DIR[p.EmissionDirection] or NORMAL_DIR[Enum.NormalId.Top],
		accel = { x = acc.X, y = acc.Y, z = acc.Z }, drag = p.Drag or 0, timescale = p.TimeScale or 1,
		locked = p.LockedToPart == true, light_emission = p.LightEmission or 0, brightness = p.Brightness or 1,
		texture = if is_res(tex) or tex:sub(1, 7) == "user://" then tex else "",
		box = if DATA[d.parent].cls.name == "Attachment" then { x = 0.05, y = 0.05, z = 0.05 }
			else { x = size.X / 2, y = size.Y / 2, z = size.Z / 2 },
		colors = colors, sizes = sizes,
	}
end

local function refresh_emitter(self, d)
	local part = emitter_part(d)
	local body = part and DATA[part].body
	if d.emitter_id and (d.destroyed or not body) then
		pcall(native.emitter_remove, d.emitter_id, false)
		d.emitter_id = nil
		return
	end
	if not body or d.destroyed then return end
	if not d.emitter_id then
		next_emitter += 1
		d.emitter_id = next_emitter
	end
	native.emitter_set(body, d.emitter_id, emitter_settings(d, part))
end

local pe = CLASSES.ParticleEmitter
pe.ancestry = function(self, d) refresh_emitter(self, d) end
pe.destroyed = function(self, d) d.destroyed = true refresh_emitter(self, d) end
pe.methods.Emit = function(self, count)
	local d = DATA[self]
	local part = emitter_part(d)
	if part and DATA[part].body then
		native.emitter_emit(DATA[part].body, emitter_settings(d, part), math.max(1, math.floor(tonumber(count) or 16)))
	end
end
pe.methods.Clear = function(self)
	local d = DATA[self]
	if d.emitter_id then native.emitter_remove(d.emitter_id, true) end
end
local base_particle_set = set_prop
set_prop = function(self, d, k, v, internal)
	base_particle_set(self, d, k, v, internal)
	if d.cls.name == "ParticleEmitter" and k ~= "Parent" and k ~= "Name" then
		refresh_emitter(self, d)
	end
end

-------------------------------------------------------------------- navigation meshes

local nav_loaded
local path_cls = CLASSES.Path
local base_compute = path_cls.methods.ComputeAsync
path_cls.methods.ComputeAsync = function(self, start, finish)
	local mesh = WORKSPACE and DATA[WORKSPACE].attrs.NavigationMesh
	if is_res(mesh) then
		if nav_loaded ~= mesh then
			nav_loaded = native.nav_load(mesh) and mesh
			task.wait()
		end
		local pts = native.nav_path(start, finish)
		if pts and #pts > 0 then
			local d = DATA[self]
			d.points = {}
			for i, p in pts do
				local action = Enum.PathWaypointAction.Walk
				if i > 1 and p.Y - pts[i - 1].Y > 1.2 then action = Enum.PathWaypointAction.Jump end
				table.insert(d.points, EXPORT.PathWaypoint.new(p, action))
			end
			local last = pts[#pts]
			local status = vector.magnitude(last - finish) < 3 and Enum.PathStatus.Success or Enum.PathStatus.ClosestNoPath
			set_prop(self, d, "Status", status, true)
			return
		end
	end
	return base_compute(self, start, finish)
end
