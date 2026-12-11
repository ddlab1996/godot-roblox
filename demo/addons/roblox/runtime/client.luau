--!nocheck
-- Client: input services, Mouse, Camera, default controls, prompts, tools.

local native = native
local vec = vector.create
local vmag = vector.magnitude
local DATA = DATA
local ZERO = vec(0, 0, 0)
local UIT, UIS_STATE, KC = Enum.UserInputType, Enum.UserInputState, Enum.KeyCode

-------------------------------------------------------------------- key mapping

local KEYMAP = {
	Space = "Space", Enter = "Return", Escape = "Escape", Tab = "Tab", Backspace = "Backspace",
	Up = "Up", Down = "Down", Left = "Left", Right = "Right", Delete = "Delete", Insert = "Insert",
	Home = "Home", End = "End", PageUp = "PageUp", PageDown = "PageDown", CapsLock = "CapsLock",
	QuoteLeft = "Backquote", Minus = "Minus", Equal = "Equals", BracketLeft = "LeftBracket",
	BracketRight = "RightBracket", Semicolon = "Semicolon", Apostrophe = "Quote", Comma = "Comma",
	Period = "Period", Slash = "Slash", Backslash = "BackSlash", NumLock = "NumLock", ScrollLock = "ScrollLock",
	["Kp Enter"] = "KeypadEnter", ["Kp Add"] = "KeypadPlus", ["Kp Subtract"] = "KeypadMinus",
	["Kp Multiply"] = "KeypadMultiply", ["Kp Divide"] = "KeypadDivide", ["Kp Period"] = "KeypadPeriod",
	Menu = "Menu", Pause = "Pause",
}
local DIGITS = { [0] = "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" }
for i = 0, 9 do
	KEYMAP[tostring(i)] = DIGITS[i]
	KEYMAP["Kp " .. i] = "Keypad" .. DIGITS[i]
end
for i = 1, 12 do KEYMAP["F" .. i] = "F" .. i end
for i = 65, 90 do KEYMAP[string.char(i)] = string.char(i) end

local function keycode(name, location)
	if name == "Shift" then return location == 2 and KC.RightShift or KC.LeftShift end
	if name == "Ctrl" then return location == 2 and KC.RightControl or KC.LeftControl end
	if name == "Alt" then return location == 2 and KC.RightAlt or KC.LeftAlt end
	if name == "Meta" then return location == 2 and KC.RightMeta or KC.LeftMeta end
	local n = KEYMAP[name]
	return n and KC[n] or KC.Unknown
end

local KEY_CHAR = {}
for i = 65, 90 do KEY_CHAR[KC[string.char(i)]] = string.char(i + 32) end
for i = 0, 9 do KEY_CHAR[KC[DIGITS[i]]] = tostring(i) end
KEY_CHAR[KC.Space] = " "

-------------------------------------------------------------------- InputObject

defclass("InputObject", "Instance", {
	creatable = false,
	props = {
		KeyCode = { default = function() return KC.Unknown end, type = "Enum:KeyCode" },
		UserInputType = { default = function() return UIT.None end, type = "Enum:UserInputType" },
		UserInputState = { default = function() return UIS_STATE.None end, type = "Enum:UserInputState" },
		Position = { default = ZERO, type = "Vector3" },
		Delta = { default = ZERO, type = "Vector3" },
	},
	methods = {
		IsModifierKeyDown = function(_, mod)
			local n = mod.Name
			if n == "Shift" then return KEYS_DOWN[KC.LeftShift] or KEYS_DOWN[KC.RightShift] or false end
			if n == "Ctrl" then return KEYS_DOWN[KC.LeftControl] or KEYS_DOWN[KC.RightControl] or false end
			if n == "Alt" then return KEYS_DOWN[KC.LeftAlt] or KEYS_DOWN[KC.RightAlt] or false end
			return KEYS_DOWN[KC.LeftMeta] or false
		end,
	},
})

local function input_object(kind, state, key, pos, delta)
	local o = new_instance("InputObject")
	local p = DATA[o].p
	p.Name = "InputObject"
	p.UserInputType, p.UserInputState = kind, state
	if key then p.KeyCode = key end
	if pos then p.Position = pos end
	if delta then p.Delta = delta end
	return o
end

KEYS_DOWN = {}
local BUTTONS_DOWN = {}
local mouse_x, mouse_y = 0, 0
local mouse_dx, mouse_dy = 0, 0
local last_input = UIT.Keyboard

-------------------------------------------------------------------- UserInputService

local UIS_CLASS = defclass("UserInputService", "Instance", {
	service = true,
	props = {
		MouseBehavior = { default = function() return Enum.MouseBehavior.Default end, type = "Enum:MouseBehavior",
			changed = function(_, _, v) native.mouse_mode(v.Value) end },
		MouseIconEnabled = { default = true, type = "bool", changed = function(_, _, v) native.mouse_icon(v) end },
		MouseIcon = { default = "", type = "string" },
		MouseDeltaSensitivity = { default = 1, type = "number" },
		ModalEnabled = { default = false, type = "bool" },
		OverrideMouseIconBehavior = { default = "None", type = "any" },
		TouchEnabled = { readonly = true, get = function() return native.touch_screen() end },
		KeyboardEnabled = { readonly = true, get = function() return true end },
		MouseEnabled = { readonly = true, get = function() return not native.touch_screen() end },
		GamepadEnabled = { readonly = true, get = function() return false end },
		AccelerometerEnabled = { readonly = true, get = function() return false end },
		GyroscopeEnabled = { readonly = true, get = function() return false end },
		VREnabled = { readonly = true, get = function() return false end },
		PreferredInput = { readonly = true, get = function() return "KeyboardAndMouse" end },
		OnScreenKeyboardVisible = { readonly = true, get = function() return false end },
	},
	events = { "InputBegan", "InputEnded", "InputChanged", "JumpRequest", "TouchStarted", "TouchMoved", "TouchEnded",
		"TouchTap", "TouchTapInWorld", "TouchLongPress", "TouchPan", "TouchPinch", "TouchRotate", "TouchSwipe",
		"WindowFocused", "WindowFocusReleased", "LastInputTypeChanged", "TextBoxFocused", "TextBoxFocusReleased",
		"GamepadConnected", "GamepadDisconnected", "PointerAction", "DeviceAccelerationChanged", "DeviceGravityChanged",
		"DeviceRotationChanged", "StatusBarTapped" },
	methods = {
		IsKeyDown = function(_, k) return KEYS_DOWN[k] == true end,
		IsMouseButtonPressed = function(_, t) return BUTTONS_DOWN[t] == true end,
		GetKeysPressed = function()
			local out = {}
			for k in KEYS_DOWN do table.insert(out, input_object(UIT.Keyboard, UIS_STATE.Begin, k)) end
			return out
		end,
		GetMouseButtonsPressed = function()
			local out = {}
			for t in BUTTONS_DOWN do table.insert(out, input_object(t, UIS_STATE.Begin)) end
			return out
		end,
		GetMouseLocation = function() return Vector2.new(mouse_x, mouse_y) end,
		GetMouseDelta = function() return Vector2.new(mouse_dx, mouse_dy) end,
		GetFocusedTextBox = function() return nil end,
		GetLastInputType = function() return last_input end,
		GetConnectedGamepads = function() return {} end,
		GetGamepadConnected = function() return false end,
		GetNavigationGamepads = function() return {} end,
		GetSupportedGamepadKeyCodes = function() return {} end,
		GetGamepadState = function() return {} end,
		IsGamepadButtonDown = function() return false end,
		IsNavigationGamepad = function() return false end,
		GamepadSupports = function() return false end,
		GetStringForKeyCode = function(_, k) return (KEY_CHAR[k] or k.Name):upper() end,
		GetImageForKeyCode = function() return "" end,
		GetPlatform = function() return native.touch_screen() and Enum.Platform.Android or Enum.Platform.Linux end,
		GetDeviceAcceleration = function() return nil end,
		GetDeviceGravity = function() return nil end,
		GetDeviceRotation = function() return nil end,
		RecenterUserHeadCFrame = function() end,
		GetUserCFrame = function() return CF_IDENTITY end,
	},
})

-------------------------------------------------------------------- ContextActionService

local ACTIONS = {} -- stack, newest last
defclass("ContextActionService", "Instance", {
	service = true,
	events = { "LocalToolEquipped", "LocalToolUnequipped" },
	methods = {
		BindAction = function(_, name, fn, touch, ...)
			for i, a in ACTIONS do if a.name == name then table.remove(ACTIONS, i) break end end
			table.insert(ACTIONS, { name = name, fn = fn, inputs = { ... }, priority = 2000, touch = touch })
		end,
		BindActionAtPriority = function(_, name, fn, touch, priority, ...)
			for i, a in ACTIONS do if a.name == name then table.remove(ACTIONS, i) break end end
			table.insert(ACTIONS, { name = name, fn = fn, inputs = { ... }, priority = priority or 2000, touch = touch })
		end,
		UnbindAction = function(_, name)
			for i, a in ACTIONS do
				if a.name == name then
					table.remove(ACTIONS, i)
					task.spawn(a.fn, name, UIS_STATE.Cancel, input_object(UIT.None, UIS_STATE.Cancel))
					return
				end
			end
		end,
		UnbindAllActions = function() table.clear(ACTIONS) end,
		GetBoundActionInfo = function(_, name)
			for _, a in ACTIONS do
				if a.name == name then return { inputTypes = a.inputs, priorityLevel = a.priority, createTouchButton = a.touch, stackOrder = 0 } end
			end
			return {}
		end,
		GetAllBoundActionInfo = function()
			local out = {}
			for _, a in ACTIONS do out[a.name] = { inputTypes = a.inputs, priorityLevel = a.priority } end
			return out
		end,
		CallFunction = function(_, name, state, input)
			for _, a in ACTIONS do if a.name == name then return a.fn(name, state, input) end end
		end,
		GetButton = function() return nil end,
		SetTitle = function() end, SetDescription = function() end, SetImage = function() end, SetPosition = function() end,
		BindActivate = function() end, UnbindActivate = function() end,
		GetCurrentLocalToolIcon = function() return "" end,
	},
})

local function run_actions(input)
	local p = DATA[input].p
	local candidates = {}
	for i, a in ACTIONS do
		for _, t in a.inputs do
			if t == p.KeyCode or t == p.UserInputType then
				table.insert(candidates, { a, i })
				break
			end
		end
	end
	table.sort(candidates, function(x, y)
		if x[1].priority ~= y[1].priority then return x[1].priority > y[1].priority end
		return x[2] > y[2]
	end)
	for _, c in candidates do
		local a = c[1]
		local ok, result = pcall(a.fn, a.name, p.UserInputState, input)
		if not ok then report(result) end
		if result ~= Enum.ContextActionResult.Pass then return true end
	end
	return false
end

-------------------------------------------------------------------- Mouse

local function mouse_ray(x, y)
	local o, d = native.screen_ray(x, y)
	return o, d
end

local function character_filter()
	local list = {}
	local c = LOCAL_PLAYER and DATA[LOCAL_PLAYER].p.Character
	if c then table.insert(list, c) end
	return list
end

local function mouse_hit()
	local md = DATA[LOCAL_MOUSE]
	if md.hit_frame == FRAME then return md.hit end
	local o, d = mouse_ray(mouse_x, mouse_y)
	local params = EXPORT.RaycastParams.new()
	local filter = character_filter()
	if md.p.TargetFilter then table.insert(filter, md.p.TargetFilter) end
	params.FilterDescendantsInstances = filter
	local r = world_raycast(o, d * 1000, params)
	md.hit_frame = FRAME
	if r then
		md.hit = { r.Instance, CFrame.lookAt(r.Position, r.Position + d), r.Normal }
	else
		md.hit = { nil, CFrame.lookAt(o + d * 1000, o + d * 1001), ZERO }
	end
	return md.hit
end

defclass("Mouse", "Instance", {
	creatable = false,
	props = {
		Hit = { readonly = true, get = function() return mouse_hit()[2] end },
		hit = { readonly = true, get = function() return mouse_hit()[2] end },
		Target = { readonly = true, get = function() return mouse_hit()[1] end },
		target = { readonly = true, get = function() return mouse_hit()[1] end },
		TargetFilter = { default = nil, type = "Instance" },
		TargetSurface = { readonly = true, get = function()
			local n = mouse_hit()[3]
			if vmag(n) == 0 then return Enum.NormalId.Top end
			local t = mouse_hit()[1]
			local l = t and part_cframe(t, DATA[t]):VectorToObjectSpace(n) or n
			local ax = { { l.X, Enum.NormalId.Right, Enum.NormalId.Left }, { l.Y, Enum.NormalId.Top, Enum.NormalId.Bottom }, { l.Z, Enum.NormalId.Back, Enum.NormalId.Front } }
			table.sort(ax, function(a, b) return math.abs(a[1]) > math.abs(b[1]) end)
			return ax[1][1] > 0 and ax[1][2] or ax[1][3]
		end },
		Origin = { readonly = true, get = function()
			local o, d = mouse_ray(mouse_x, mouse_y)
			return CFrame.lookAt(o, o + d)
		end },
		UnitRay = { readonly = true, get = function()
			local o, d = mouse_ray(mouse_x, mouse_y)
			return EXPORT.Ray.new(o, d)
		end },
		X = { readonly = true, get = function() return math.floor(mouse_x) end },
		Y = { readonly = true, get = function() return math.floor(mouse_y - GUI_INSET) end },
		ViewSizeX = { readonly = true, get = function() local w = native.viewport_size() return w end },
		ViewSizeY = { readonly = true, get = function() local _, h = native.viewport_size() return h - GUI_INSET end },
		Icon = { default = "", type = "string" },
	},
	events = { "Button1Down", "Button1Up", "Button2Down", "Button2Up", "Move", "Idle", "WheelForward", "WheelBackward", "KeyDown", "KeyUp" },
})
defclass("PlayerMouse", "Mouse", { creatable = false })

-------------------------------------------------------------------- Camera

local cam_state = { yaw = 0, pitch = -0.35, zoom = 12.5, rotating = false, first_person = false }

function part_free_camera_cframe()
	return CAMERA and DATA[CAMERA].p.CFrame or CF_IDENTITY
end

local function apply_camera()
	local d = DATA[CAMERA]
	local c = d.p.CFrame
	native.camera_set(c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9], c[10], c[11], c[12], d.p.FieldOfView)
end

local function viewport_ray(x, y, depth)
	local o, d = native.screen_ray(x, y)
	return EXPORT.Ray.new(o + d * (depth or 0), d)
end

defclass("Camera", "PVInstance", {
	props = {
		CFrame = { default = function() return CFrame.new(0, 20, 20) end, type = "CFrame" },
		CoordinateFrame = { type = "CFrame", clone = false, get = function(_, d) return d.p.CFrame end, set = function(s, _, v) s.CFrame = v end },
		Focus = { default = function() return CF_IDENTITY end, type = "CFrame" },
		FieldOfView = { default = 70, type = "number", changed = function(_, d, v) d.p.FieldOfView = math.clamp(v, 1, 120) end },
		FieldOfViewMode = { default = function() return Enum.FieldOfViewMode.Vertical end, type = "Enum:FieldOfViewMode" },
		DiagonalFieldOfView = { readonly = true, get = function(_, d) return d.p.FieldOfView * 1.6 end },
		MaxAxisFieldOfView = { readonly = true, get = function(_, d) return d.p.FieldOfView * 1.4 end },
		CameraType = { default = function() return Enum.CameraType.Fixed end, type = "Enum:CameraType" },
		CameraSubject = { default = nil, type = "Instance" },
		HeadLocked = { default = true, type = "bool" },
		HeadScale = { default = 1, type = "number" },
		VRTiltAndRollEnabled = { default = false, type = "bool" },
		NearPlaneZ = { readonly = true, get = function() return -0.1 end },
		ViewportSize = { readonly = true, get = function() local w, h = native.viewport_size() return Vector2.new(w, h) end },
	},
	events = { "InterpolationFinished" },
	methods = {
		ScreenPointToRay = function(_, x, y, depth) return viewport_ray(x, y + GUI_INSET, depth) end,
		ViewportPointToRay = function(_, x, y, depth) return viewport_ray(x, y, depth) end,
		WorldToScreenPoint = function(self, p)
			local x, y, front = native.world_to_screen(p)
			local depth = DATA[self].p.CFrame:PointToObjectSpace(p).Z * -1
			return vec(x, y - GUI_INSET, depth), front
		end,
		WorldToViewportPoint = function(self, p)
			local x, y, front = native.world_to_screen(p)
			local depth = DATA[self].p.CFrame:PointToObjectSpace(p).Z * -1
			return vec(x, y, depth), front
		end,
		GetPartsObscuringTarget = function(self, points, ignore)
			local out = {}
			local params = EXPORT.RaycastParams.new()
			params.FilterDescendantsInstances = ignore or {}
			local from = DATA[self].p.CFrame.Position
			for _, p in points do
				local r = world_raycast(from, p - from, params)
				if r then table.insert(out, r.Instance) end
			end
			return out
		end,
		Interpolate = function(self, cf, focus, duration)
			local d = DATA[self]
			local start, sf = d.p.CFrame, d.p.Focus
			task.spawn(function()
				local t0 = now()
				while now() - t0 < duration do
					local a = (now() - t0) / duration
					self.CFrame = start:Lerp(cf, a)
					self.Focus = sf:Lerp(focus, a)
					task.wait()
				end
				self.CFrame, self.Focus = cf, focus
				fire_event(d, "InterpolationFinished")
			end)
		end,
		GetRenderCFrame = function(self) return DATA[self].p.CFrame end,
		GetRoll = function() return 0 end,
		SetRoll = function() end,
		ZoomToExtents = function() end,
		PanUnits = function() end, TiltUnits = function() return true end,
		SetImageServerView = function() end, SetCameraPanMode = function() end,
	},
})

local function subject_focus(subject)
	local sd = DATA[subject]
	if sd.destroyed then return nil end
	if sd.cls.name == "Humanoid" then
		local root = sd.cls.props.RootPart.get(subject, sd)
		if not root or not WORLD_PARTS[root] then return nil end
		local head = sd.parent and find_child_named(DATA[sd.parent], "Head")
		local base = part_cframe(root, DATA[root]).Position + vec(0, 1.5, 0)
		return base, sd.p.CameraOffset
	elseif class_is_a(sd.cls, "BasePart") and WORLD_PARTS[subject] then
		return part_cframe(subject, sd).Position, ZERO
	elseif class_is_a(sd.cls, "Model") and sd.in_world then
		return subject:GetPivot().Position, ZERO
	end
	return nil
end

local function set_character_local_transparency(t)
	local c = LOCAL_PLAYER and DATA[LOCAL_PLAYER].p.Character
	if not c then return end
	for_each_descendant(c, function(x)
		local xd = DATA[x]
		if class_is_a(xd.cls, "BasePart") and xd.p.LocalTransparencyModifier ~= t then
			set_prop(x, xd, "LocalTransparencyModifier", t)
		end
	end)
end

local function update_camera()
	local d = DATA[CAMERA]
	local ct = d.p.CameraType
	if ct == Enum.CameraType.Scriptable or ct == Enum.CameraType.Fixed then
		apply_camera()
		return
	end
	local subject = d.p.CameraSubject
	if not subject then apply_camera() return end
	local focus, offset = subject_focus(subject)
	if not focus then apply_camera() return end
	local player = LOCAL_PLAYER and DATA[LOCAL_PLAYER].p
	local minz = player and player.CameraMinZoomDistance or 0.5
	local maxz = player and player.CameraMaxZoomDistance or 128
	if player and player.CameraMode == Enum.CameraMode.LockFirstPerson then maxz = 0.5 end
	cam_state.zoom = math.clamp(cam_state.zoom, minz, math.max(minz, maxz))
	local rot = CFrame.fromOrientation(cam_state.pitch, cam_state.yaw, 0)
	local f = focus + cf_rotate(CFrame.fromOrientation(0, cam_state.yaw, 0), offset or ZERO)
	local first = cam_state.zoom <= 0.6
	local dist = first and 0 or cam_state.zoom
	if ct == Enum.CameraType.Watch then
		local cf = CFrame.lookAt(d.p.CFrame.Position, f)
		d.p.CFrame = cf
	else
		local back = cf_rotate(rot, vec(0, 0, dist))
		local pos = f + back
		if dist > 0 then
			-- Pull in when the view is blocked by world geometry.
			local params = EXPORT.RaycastParams.new()
			params.FilterDescendantsInstances = character_filter()
			params.RespectCanCollide = true
			local hit = world_raycast(f, back, params)
			if hit then pos = hit.Position - vunit(back) * 0.5 end
		end
		d.p.CFrame = cf_raw(pos.X, pos.Y, pos.Z, table.unpack(rot, 4, 12))
	end
	d.p.Focus = CFrame.new(f)
	if first ~= cam_state.first_person then
		cam_state.first_person = first
		set_character_local_transparency(first and 1 or 0)
		local uis = SERVICES.UserInputService
		if uis then uis.MouseBehavior = first and Enum.MouseBehavior.LockCenter or Enum.MouseBehavior.Default end
	end
	-- First person and shift lock turn the character with the camera.
	local hum = DATA[subject].cls.name == "Humanoid" and DATA[subject]
	if hum then
		local mb = SERVICES.UserInputService and DATA[SERVICES.UserInputService].p.MouseBehavior
		if first or cam_state.shift_lock then
			local look = d.p.CFrame.LookVector
			hum.face_dir = vunit(vec(look.X, 0, look.Z))
		else
			hum.face_dir = nil
		end
	end
	notify_changed(CAMERA, d, "CFrame")
	apply_camera()
end

-------------------------------------------------------------------- default controls (PlayerModule)

local controls_enabled = true
local touch_move = { id = nil, ox = 0, oy = 0, x = 0, y = 0 }
local touch_cam = {}
local touch_jump = false
local sunk_keys = {}

CONTROLS = {
	Enable = function(_, on) controls_enabled = on ~= false end,
	Disable = function() controls_enabled = false end,
	GetMoveVector = function() return CONTROL_VECTOR or ZERO end,
	GetActiveController = function() return CONTROLS end,
	IsEnabled = function() return controls_enabled end,
	SelectComputerMovementModule = function() end,
	SelectTouchModule = function() end,
}
CAMERAS = {
	GetCameraToSubjectDistance = function() return cam_state.zoom end,
	SetCameraToSubjectDistance = function(_, z) cam_state.zoom = z end,
	SetMouseLockEnabled = function(_, on) cam_state.shift_lock = on end,
}
CONTROL_VECTOR = ZERO

local function key(k) return KEYS_DOWN[k] and not sunk_keys[k] end

local function step_controls()
	local x, z = 0, 0
	local typing = native.gui_wants_keyboard()
	if not typing then
		if key(KC.W) or key(KC.Up) then z -= 1 end
		if key(KC.S) or key(KC.Down) then z += 1 end
		if key(KC.A) then x -= 1 end
		if key(KC.D) then x += 1 end
	end
	if touch_move.id then
		local dx, dy = touch_move.x - touch_move.ox, touch_move.y - touch_move.oy
		local m = math.sqrt(dx * dx + dy * dy)
		if m > 4 then
			local s = math.min(m / 60, 1) / m
			x, z = dx * s, dy * s
		end
	end
	local v = vec(x, 0, z)
	if vmag(v) > 1 then v = vunit(v) end
	CONTROL_VECTOR = v
	local player = LOCAL_PLAYER
	local c = player and DATA[player].p.Character
	local hum = c and DATA[c].cls.methods.FindFirstChildOfClass(c, "Humanoid")
	if not hum then return end
	local hd = DATA[hum]
	-- Seats read throttle/steer from the raw vector.
	local seat = hd.p.SeatPart
	if seat and DATA[seat].cls.name == "VehicleSeat" then
		local sd = DATA[seat]
		local th, st = -math.sign(z), math.sign(x)
		if sd.p.Throttle ~= th then set_prop(seat, sd, "Throttle", th) set_prop(seat, sd, "ThrottleFloat", -z) end
		if sd.p.Steer ~= st then set_prop(seat, sd, "Steer", st) set_prop(seat, sd, "SteerFloat", x) end
	end
	if not controls_enabled then return end
	-- Idle input must not override a script's Humanoid:Move.
	if vmag(v) > 0 or LAST_CONTROL_MOVE then hum:Move(v, true) end
	LAST_CONTROL_MOVE = vmag(v) > 0
	local jump = (not typing and key(KC.Space)) or touch_jump
	if jump and not hd.p.Jump then hum.Jump = true end
	-- Left/Right arrows turn the camera, as on Roblox.
	if not typing then
		if key(KC.Left) then cam_state.yaw += FRAME_DT * 2.5 end
		if key(KC.Right) then cam_state.yaw -= FRAME_DT * 2.5 end
	end
end

-------------------------------------------------------------------- click detectors

local function detector_for(part)
	local cur = part
	for _ = 1, 3 do
		if not cur then return nil end
		local cd = DATA[cur].cls.methods.FindFirstChildOfClass(cur, "ClickDetector")
		if cd then return cd end
		cur = DATA[cur].parent
		if cur == WORKSPACE then return nil end
	end
	return nil
end

local function character_distance(pos)
	local c = LOCAL_PLAYER and DATA[LOCAL_PLAYER].p.Character
	local root = c and (find_child_named(DATA[c], "HumanoidRootPart") or find_child_named(DATA[c], "Head"))
	if not root then return 0 end
	return vmag(part_cframe(root, DATA[root]).Position - pos)
end

local hovered_detector
defclass("ClickDetector", "Instance", {
	props = { MaxActivationDistance = { default = 32, type = "number" }, CursorIcon = { default = "", type = "string" } },
	events = { "MouseClick", "RightMouseClick", "MouseHoverEnter", "MouseHoverLeave" },
})

local function detector_under_mouse()
	local hit = mouse_hit()
	local part = hit[1]
	if not part then return nil end
	local det = detector_for(part)
	if not det then return nil end
	local dd = DATA[det]
	if character_distance(hit[2].Position) > dd.p.MaxActivationDistance then return nil end
	return det
end

-------------------------------------------------------------------- proximity prompts

PROMPTS = {}
local prompt_nodes = {}
local shown_prompts = {}
local holding = {}

defclass("ProximityPrompt", "Instance", {
	props = {
		ActionText = { default = "Interact", type = "string" }, ObjectText = { default = "", type = "string" },
		KeyboardKeyCode = { default = function() return KC.E end, type = "Enum:KeyCode" },
		GamepadKeyCode = { default = function() return KC.ButtonX end, type = "Enum:KeyCode" },
		HoldDuration = { default = 0, type = "number" }, MaxActivationDistance = { default = 10, type = "number" },
		Enabled = { default = true, type = "bool" }, RequiresLineOfSight = { default = true, type = "bool" },
		ClickablePrompt = { default = true, type = "bool" }, AutoLocalize = { default = true, type = "bool" },
		Exclusivity = { default = function() return Enum.ProximityPromptExclusivity.OnePerButton end, type = "Enum:ProximityPromptExclusivity" },
		Style = { default = function() return Enum.ProximityPromptStyle.Default end, type = "Enum:ProximityPromptStyle" },
		UIOffset = { default = function() return Vector2.new(0, 0) end, type = "Vector2" },
		RootLocalizationTable = { default = nil, type = "Instance" },
	},
	events = { "Triggered", "TriggerEnded", "PromptShown", "PromptHidden", "PromptButtonHoldBegan", "PromptButtonHoldEnded" },
	methods = {
		InputHoldBegin = function(self) begin_prompt(self) end,
		InputHoldEnd = function(self) end_prompt(self) end,
	},
	init = function(self) PROMPTS[self] = true end,
	destroyed = function(self, d)
		PROMPTS[self] = nil
		if prompt_nodes[self] then native.gui_free(prompt_nodes[self]) prompt_nodes[self] = nil end
	end,
})

local function prompt_position(p)
	local parent = DATA[p].parent
	if not parent then return nil end
	local pd = DATA[parent]
	if class_is_a(pd.cls, "BasePart") and WORLD_PARTS[parent] then return part_cframe(parent, pd).Position end
	if pd.cls.name == "Attachment" and pd.parent and WORLD_PARTS[pd.parent] then return attachment_world(parent).Position end
	if class_is_a(pd.cls, "Model") and pd.in_world then return parent:GetPivot().Position end
	return nil
end

local function prompt_service_fire(name, ...)
	local s = SERVICES.ProximityPromptService
	if s then fire_event(DATA[s], name, ...) end
end

function begin_prompt(p)
	local d = DATA[p]
	if d.p.HoldDuration <= 0 then
		fire_event(d, "Triggered", LOCAL_PLAYER)
		prompt_service_fire("PromptTriggered", p, LOCAL_PLAYER)
		holding[p] = -1
	else
		holding[p] = 0
		fire_event(d, "PromptButtonHoldBegan", LOCAL_PLAYER)
		prompt_service_fire("PromptButtonHoldBegan", p, LOCAL_PLAYER)
	end
end
function end_prompt(p)
	local t = holding[p]
	if t == nil then return end
	holding[p] = nil
	local d = DATA[p]
	if t >= 0 then
		fire_event(d, "PromptButtonHoldEnded", LOCAL_PLAYER)
		prompt_service_fire("PromptButtonHoldEnded", p, LOCAL_PLAYER)
	end
	if t == -1 or t == -2 then
		fire_event(d, "TriggerEnded", LOCAL_PLAYER)
		prompt_service_fire("PromptTriggerEnded", p, LOCAL_PLAYER)
	end
end

local function step_prompts(dt)
	local best = {}
	local c = LOCAL_PLAYER and DATA[LOCAL_PLAYER].p.Character
	for p in PROMPTS do
		local d = DATA[p]
		local pos = d.p.Enabled and d.in_world and prompt_position(p)
		if pos and c then
			local dist = character_distance(pos)
			local ok = dist <= d.p.MaxActivationDistance
			if ok and d.p.RequiresLineOfSight then
				local cam = DATA[CAMERA].p.CFrame.Position
				local params = EXPORT.RaycastParams.new()
				local filter = character_filter()
				table.insert(filter, d.parent)
				params.FilterDescendantsInstances = filter
				params.RespectCanCollide = true
				if world_raycast(cam, pos - cam, params) then ok = false end
			end
			if ok then
				local k = d.p.Exclusivity == Enum.ProximityPromptExclusivity.AlwaysShow and p or d.p.KeyboardKeyCode
				if not best[k] or dist < best[k][2] then best[k] = { p, dist, pos } end
			end
		end
	end
	local now_shown = {}
	for _, e in best do now_shown[e[1]] = e[3] end
	for p in shown_prompts do
		if not now_shown[p] then
			shown_prompts[p] = nil
			end_prompt(p)
			if DATA[p] then fire_event(DATA[p], "PromptHidden") end
			prompt_service_fire("PromptHidden", p)
			if prompt_nodes[p] then native.gui_rect(prompt_nodes[p], 0, 0, 0, 0, 0, 0, false, false) end
		end
	end
	for p, pos in now_shown do
		local d = DATA[p]
		if not shown_prompts[p] then
			shown_prompts[p] = true
			fire_event(d, "PromptShown", Enum.ProximityPromptInputType.Keyboard)
			prompt_service_fire("PromptShown", p, Enum.ProximityPromptInputType.Keyboard)
		end
		if holding[p] and holding[p] >= 0 then
			holding[p] += dt
			if holding[p] >= d.p.HoldDuration then
				holding[p] = -2
				fire_event(d, "PromptButtonHoldEnded", LOCAL_PLAYER)
				fire_event(d, "Triggered", LOCAL_PLAYER)
				prompt_service_fire("PromptTriggered", p, LOCAL_PLAYER)
			end
		end
		if d.p.Style == Enum.ProximityPromptStyle.Default then
			local node = prompt_nodes[p]
			if not node then node = native.gui_new(0) prompt_nodes[p] = node end
			local sx, sy, front = native.world_to_screen(pos)
			local label = "[" .. (KEY_CHAR[d.p.KeyboardKeyCode] or d.p.KeyboardKeyCode.Name):upper() .. "]  " .. d.p.ActionText
			if d.p.ObjectText ~= "" then label = d.p.ObjectText .. "\n" .. label end
			if holding[p] and holding[p] > 0 and d.p.HoldDuration > 0 then
				label ..= string.format("  %d%%", math.floor(holding[p] / d.p.HoldDuration * 100))
			end
			native.gui_parent(node, -1)
			native.gui_rect(node, sx - 90 + d.p.UIOffset.X, sy - 30 + d.p.UIOffset.Y, 180, 56, 0, 800, front, false)
			native.gui_style(node, 0.05, 0.05, 0.07, 0.7, 8, 0, 0, 0, 0, 0)
			native.gui_text(node, label, 16, 1, 1, 1, 1, 2, 1, true, 0, 0, 0, 0, 0)
		end
	end
end

-------------------------------------------------------------------- hotbar (CoreGui backpack)

local hotbar_nodes = {}
local function backpack_tools()
	local out = {}
	local pd = LOCAL_PLAYER and DATA[LOCAL_PLAYER]
	if not pd or not pd.backpack then return out end
	local c = pd.p.Character
	local equipped = c and DATA[c].cls.methods.FindFirstChildOfClass(c, "Tool")
	local order = pd.tool_order or {}
	pd.tool_order = order
	for i = #order, 1, -1 do
		local t = order[i]
		local td = DATA[t]
		if td.destroyed or (td.parent ~= pd.backpack and td.parent ~= c) then table.remove(order, i) end
	end
	local function add(t) if not table.find(order, t) then table.insert(order, t) end end
	for _, t in DATA[pd.backpack].children do if DATA[t].cls.name == "Tool" then add(t) end end
	if equipped then add(equipped) end
	return order, equipped
end

local function step_hotbar(vw, vh)
	local tools, equipped = backpack_tools()
	for i = 1, math.max(#tools, #hotbar_nodes) do
		local node = hotbar_nodes[i]
		local t = tools[i]
		if t and i <= 9 then
			if not node then node = native.gui_new(0) hotbar_nodes[i] = node end
			local total = math.min(#tools, 9) * 66
			local x = vw / 2 - total / 2 + (i - 1) * 66
			native.gui_parent(node, -1)
			native.gui_rect(node, x, vh - 74, 60, 60, 0, 700, true, false)
			local on = t == equipped
			native.gui_style(node, 0.12, 0.12, 0.14, 0.6, 6, on and 3 or 0, 0.4, 0.75, 1, 1)
			native.gui_text(node, i .. "\n" .. DATA[t].p.Name, 12, 1, 1, 1, 1, 2, 1, true, 0, 0, 0, 0, 0)
		elseif node then
			native.gui_rect(node, 0, 0, 0, 0, 0, 0, false, false)
		end
	end
end

local function toggle_tool(i)
	local tools, equipped = backpack_tools()
	local t = tools[i]
	local c = LOCAL_PLAYER and DATA[LOCAL_PLAYER].p.Character
	local hum = c and DATA[c].cls.methods.FindFirstChildOfClass(c, "Humanoid")
	if not t or not hum then return end
	if t == equipped then hum:UnequipTools() else hum:EquipTool(t) end
end

local function equipped_tool()
	local c = LOCAL_PLAYER and DATA[LOCAL_PLAYER].p.Character
	return c and DATA[c].cls.methods.FindFirstChildOfClass(c, "Tool")
end

-------------------------------------------------------------------- touch overlay

local touch_nodes = {}
local function touch_node(i)
	if not touch_nodes[i] then touch_nodes[i] = native.gui_new(0) end
	return touch_nodes[i]
end
local function draw_touch(vw, vh)
	if not native.touch_screen() then return end
	local jn = touch_node(1)
	native.gui_parent(jn, -1)
	native.gui_rect(jn, vw - 130, vh - 150, 96, 96, 0, 650, true, false)
	native.gui_style(jn, 1, 1, 1, touch_jump and 0.45 or 0.25, 48, 2, 1, 1, 1, 0.5)
	native.gui_text(jn, "JUMP", 16, 1, 1, 1, 0.9, 2, 1, false, 0, 0, 0, 0, 0)
	local base, knob = touch_node(2), touch_node(3)
	if touch_move.id then
		native.gui_parent(base, -1)
		native.gui_rect(base, touch_move.ox - 60, touch_move.oy - 60, 120, 120, 0, 650, true, false)
		native.gui_style(base, 1, 1, 1, 0.15, 60, 2, 1, 1, 1, 0.4)
		native.gui_text(base, "", 1, 0, 0, 0, 0, 0, 0, false, 0, 0, 0, 0, 0)
		local dx, dy = touch_move.x - touch_move.ox, touch_move.y - touch_move.oy
		local m = math.sqrt(dx * dx + dy * dy)
		if m > 60 then dx, dy = dx / m * 60, dy / m * 60 end
		native.gui_parent(knob, -1)
		native.gui_rect(knob, touch_move.ox + dx - 26, touch_move.oy + dy - 26, 52, 52, 0, 651, true, false)
		native.gui_style(knob, 1, 1, 1, 0.5, 26, 0, 0, 0, 0, 0)
		native.gui_text(knob, "", 1, 0, 0, 0, 0, 0, 0, false, 0, 0, 0, 0, 0)
	else
		native.gui_rect(base, 0, 0, 0, 0, 0, 0, false, false)
		native.gui_rect(knob, 0, 0, 0, 0, 0, 0, false, false)
	end
end

-------------------------------------------------------------------- input dispatch

local function uis_fire(name, ...)
	local uis = SERVICES.UserInputService
	if uis then fire_event(DATA[uis], name, ...) end
end
local function mouse_fire(name, ...)
	if LOCAL_MOUSE then fire_event(DATA[LOCAL_MOUSE], name, ...) end
end

local BUTTON_TYPES = { [1] = UIT.MouseButton1, [2] = UIT.MouseButton2, [3] = UIT.MouseButton3 }

local function screen_pos(x, y) return vec(x, y - GUI_INSET, 0) end

local function handle_key(ev)
	local kc = keycode(ev.key, ev.location)
	local state = ev.pressed and UIS_STATE.Begin or UIS_STATE.End
	if ev.pressed then KEYS_DOWN[kc] = true else KEYS_DOWN[kc] = nil end
	last_input = UIT.Keyboard
	local input = input_object(UIT.Keyboard, state, kc, screen_pos(mouse_x, mouse_y))
	local gp = native.gui_wants_keyboard()
	local sunk = false
	if not gp then sunk = run_actions(input) end
	if sunk and ev.pressed then sunk_keys[kc] = true end
	if not ev.pressed then sunk_keys[kc] = nil end
	uis_fire(ev.pressed and "InputBegan" or "InputEnded", input, gp or sunk)
	local ch = KEY_CHAR[kc]
	if ch then mouse_fire(ev.pressed and "KeyDown" or "KeyUp", ch) end
	if gp or sunk then return end
	if ev.pressed then
		if kc == KC.Space then uis_fire("JumpRequest") end
		for i = 1, 9 do
			if kc == KC[DIGITS[i]] then toggle_tool(i) end
		end
		if kc == KC.Backspace then
			local t = equipped_tool()
			if t and DATA[t].p.CanBeDropped then t.Parent = WORKSPACE end
		end
		for p in shown_prompts do
			if DATA[p].p.KeyboardKeyCode == kc and DATA[p].p.Enabled then begin_prompt(p) end
		end
		if (kc == KC.LeftShift or kc == KC.RightShift) and STARTER_PLAYER and DATA[STARTER_PLAYER].p.EnableMouseLockOption and LOCAL_PLAYER and DATA[LOCAL_PLAYER].p.DevEnableMouseLock then
			if cam_state.shift_lock_toggle then
				cam_state.shift_lock = not cam_state.shift_lock
				local uis = SERVICES.UserInputService
				if uis then uis.MouseBehavior = cam_state.shift_lock and Enum.MouseBehavior.LockCenter or Enum.MouseBehavior.Default end
			end
		end
		if kc == KC.I or kc == KC.O then
			cam_state.zoom *= kc == KC.I and 0.8 or 1.25
		end
	else
		for p in shown_prompts do
			if DATA[p].p.KeyboardKeyCode == kc then end_prompt(p) end
		end
	end
end

local function handle_button(ev)
	local t = BUTTON_TYPES[ev.button]
	if not t then return end
	mouse_x, mouse_y = ev.x, ev.y
	last_input = t
	if ev.pressed then BUTTONS_DOWN[t] = true else BUTTONS_DOWN[t] = nil end
	local state = ev.pressed and UIS_STATE.Begin or UIS_STATE.End
	local input = input_object(t, state, KC.Unknown, screen_pos(ev.x, ev.y))
	local gp = gui_pointer(ev.pressed and "down" or "up", ev.x, ev.y, ev.button, input)
	local sunk = run_actions(input)
	uis_fire(ev.pressed and "InputBegan" or "InputEnded", input, gp or sunk)
	if gp then return end
	if ev.button == 1 then
		mouse_fire(ev.pressed and "Button1Down" or "Button1Up")
		local tool = equipped_tool()
		if tool and DATA[tool].p.Enabled and not DATA[tool].p.ManualActivationOnly then
			fire_event(DATA[tool], ev.pressed and "Activated" or "Deactivated")
		end
		if not ev.pressed then
			local det = detector_under_mouse()
			if det then fire_event(DATA[det], "MouseClick", LOCAL_PLAYER) end
		end
	elseif ev.button == 2 then
		mouse_fire(ev.pressed and "Button2Down" or "Button2Up")
		cam_state.rotating = ev.pressed
		if not ev.pressed then
			local det = detector_under_mouse()
			if det then fire_event(DATA[det], "RightMouseClick", LOCAL_PLAYER) end
		end
	end
end

local function rotate_camera(dx, dy)
	local sens = 0.008
	local uis = SERVICES.UserInputService
	if uis then sens *= DATA[uis].p.MouseDeltaSensitivity end
	cam_state.yaw -= dx * sens
	cam_state.pitch = math.clamp(cam_state.pitch - dy * sens, -1.4, 1.4)
end

local function handle_motion(ev)
	mouse_x, mouse_y = ev.x, ev.y
	mouse_dx, mouse_dy = ev.dx, ev.dy
	last_input = UIT.MouseMovement
	gui_pointer("motion", ev.x, ev.y)
	local input = input_object(UIT.MouseMovement, UIS_STATE.Change, KC.Unknown, screen_pos(ev.x, ev.y), vec(ev.dx, ev.dy, 0))
	uis_fire("InputChanged", input, false)
	mouse_fire("Move")
	local uis = SERVICES.UserInputService
	local locked = uis and DATA[uis].p.MouseBehavior ~= Enum.MouseBehavior.Default
	if cam_state.rotating or locked then rotate_camera(ev.dx, ev.dy) end
	local det = detector_under_mouse()
	if det ~= hovered_detector then
		if hovered_detector and DATA[hovered_detector] then fire_event(DATA[hovered_detector], "MouseHoverLeave", LOCAL_PLAYER) end
		if det then fire_event(DATA[det], "MouseHoverEnter", LOCAL_PLAYER) end
		hovered_detector = det
	end
end

local function handle_wheel(ev)
	local gp = gui_pointer("wheel", ev.x, ev.y, ev.delta)
	local input = input_object(UIT.MouseWheel, UIS_STATE.Change, KC.Unknown, vec(ev.x, ev.y - GUI_INSET, ev.delta))
	uis_fire("InputChanged", input, gp)
	if gp then return end
	mouse_fire(ev.delta > 0 and "WheelForward" or "WheelBackward")
	cam_state.zoom = cam_state.zoom * (ev.delta > 0 and 0.85 or 1.18)
	if ev.delta > 0 and cam_state.zoom < 1 then cam_state.zoom = 0.5 end
	if ev.delta < 0 and cam_state.zoom < 1.5 then cam_state.zoom = 2 end
end

local touches = {}
local function handle_touch(ev)
	local vw, vh = native.viewport_size()
	last_input = UIT.Touch
	local pos = screen_pos(ev.x, ev.y)
	if ev.kind == "touch" then
		local state = ev.pressed and UIS_STATE.Begin or UIS_STATE.End
		local input = input_object(UIT.Touch, state, KC.Unknown, pos)
		local gp = gui_pointer(ev.pressed and "down" or "up", ev.x, ev.y, 1, input)
		if ev.pressed then
			touches[ev.index] = { x = ev.x, y = ev.y, t = now(), gp = gp }
			if not gp then
				if ev.x >= vw - 130 and ev.y >= vh - 150 and ev.x <= vw - 34 and ev.y <= vh - 54 then
					touch_jump = true
					touches[ev.index].jump = true
				elseif ev.x < vw * 0.4 and ev.y > vh * 0.35 and not touch_move.id then
					touch_move.id, touch_move.ox, touch_move.oy, touch_move.x, touch_move.y = ev.index, ev.x, ev.y, ev.x, ev.y
				else
					touch_cam[ev.index] = true
				end
			end
			uis_fire("TouchStarted", input, gp)
			uis_fire("InputBegan", input, gp)
		else
			local t = touches[ev.index]
			if t and t.jump then touch_jump = false end
			if touch_move.id == ev.index then touch_move.id = nil end
			touch_cam[ev.index] = nil
			if t and now() - t.t < 0.25 and math.abs(ev.x - t.x) + math.abs(ev.y - t.y) < 12 then
				uis_fire("TouchTap", { Vector2.new(ev.x, ev.y - GUI_INSET) }, t.gp)
				if not t.gp then uis_fire("TouchTapInWorld", Vector2.new(ev.x, ev.y - GUI_INSET), false) end
			end
			touches[ev.index] = nil
			uis_fire("TouchEnded", input, gp)
			uis_fire("InputEnded", input, gp)
		end
	else
		local input = input_object(UIT.Touch, UIS_STATE.Change, KC.Unknown, pos, vec(ev.dx, ev.dy, 0))
		if touch_move.id == ev.index then touch_move.x, touch_move.y = ev.x, ev.y
		elseif touch_cam[ev.index] then rotate_camera(ev.dx * 1.4, ev.dy * 1.4) end
		uis_fire("TouchMoved", input, false)
		uis_fire("InputChanged", input, false)
	end
end

FRAME = 0
FRAME_DT = 1 / 60
function step_client(dt)
	FRAME += 1
	FRAME_DT = dt
	mouse_dx, mouse_dy = 0, 0
	for _, ev in native.poll_input() do
		local k = ev.kind
		if k == "key" then handle_key(ev)
		elseif k == "button" then handle_button(ev)
		elseif k == "motion" then handle_motion(ev)
		elseif k == "wheel" then handle_wheel(ev)
		elseif k == "touch" or k == "drag" then handle_touch(ev) end
	end
	step_controls()
	step_prompts(dt)
	local vw, vh = native.viewport_size()
	step_hotbar(vw, vh)
	draw_touch(vw, vh)
end

function step_camera() update_camera() end

function reset_camera_behind(model)
	local c = model and model:GetPivot()
	if c then
		local x, y = c:ToOrientation()
		cam_state.yaw = y
		cam_state.pitch = -0.35
	end
end
