--!nocheck
-- 2D GUI: Roblox layout rules evaluated every frame, rendered by native Controls.

local native = native
local vec = vector.create
local DATA = DATA
local ZERO = vec(0, 0, 0)

GUI_INSET = 36
BILLBOARDS = {}
local HIT = {}        -- interactive elements this frame, in draw order
local seen_nodes = {} -- gui node ids touched this frame
local all_nodes = {}  -- instance -> node id

local function udim2(a, b, c, d) return EXPORT.UDim2.new(a, b, c, d) end
local function c3(r, g, b) return Color3.fromRGB(r, g, b) end
local function v2(x, y) return Vector2.new(x, y) end
local function any(v) return { default = v, type = "any" } end
local function enum(name, item) return { default = function() return Enum[name][item] end, type = "Enum:" .. name } end
local function num(v) return { default = v, type = "number" } end
local function bool(v) return { default = v, type = "bool" } end
local function str(v) return { default = v, type = "string" } end
local function col(r, g, b) return { default = function() return c3(r, g, b) end, type = "Color3" } end
local function ud2(a, b, c, d) return { default = function() return udim2(a, b, c, d) end, type = "UDim2" } end
local function vec2(x, y) return { default = function() return v2(x, y) end, type = "Vector2" } end
local function udim(s, o) return { default = function() return EXPORT.UDim.new(s, o) end, type = "UDim" } end

local function abs_get(field)
	return { readonly = true, get = function(_, d)
		local a = d.abs
		if not a then return field == "rot" and 0 or v2(0, 0) end
		if field == "pos" then return v2(a[1], a[2] - GUI_INSET) end
		if field == "size" then return v2(a[3], a[4]) end
		return a[5] or 0
	end }
end

local function release_node(self, d)
	if d.gui_node then
		native.gui_free(d.gui_node)
		all_nodes[self] = nil
		d.gui_node = nil
	end
end

defclass("GuiBase2d", "Instance", {
	abstract = true,
	props = {
		AbsolutePosition = abs_get("pos"), AbsoluteSize = abs_get("size"), AbsoluteRotation = abs_get("rot"),
		AutoLocalize = bool(true), RootLocalizationTable = any(nil), SelectionGroup = bool(false),
		SelectionBehaviorUp = any(nil), SelectionBehaviorDown = any(nil), SelectionBehaviorLeft = any(nil), SelectionBehaviorRight = any(nil),
	},
	destroyed = function(self, d) release_node(self, d) end,
})

defclass("LayerCollector", "GuiBase2d", {
	abstract = true,
	props = { Enabled = bool(true), ResetOnSpawn = bool(true), ZIndexBehavior = enum("ZIndexBehavior", "Sibling") },
})
defclass("ScreenGui", "LayerCollector", {
	props = {
		DisplayOrder = { default = 0, type = "int" }, IgnoreGuiInset = bool(false),
		ScreenInsets = enum("ScreenInsets", "CoreUISafeInsets"), SafeAreaCompatibility = enum("SafeAreaCompatibility", "FullscreenExtension"),
		ClipToDeviceSafeArea = bool(true),
	},
})
defclass("BillboardGui", "LayerCollector", {
	props = {
		Adornee = { default = nil, type = "Instance" }, Size = ud2(0, 0, 0, 0), SizeOffset = vec2(0, 0),
		StudsOffset = { default = ZERO, type = "Vector3" }, StudsOffsetWorldSpace = { default = ZERO, type = "Vector3" },
		ExtentsOffset = { default = ZERO, type = "Vector3" }, ExtentsOffsetWorldSpace = { default = ZERO, type = "Vector3" },
		AlwaysOnTop = bool(false), MaxDistance = num(math.huge), LightInfluence = num(1), Brightness = num(1),
		Active = bool(false), ClipsDescendants = bool(false), DistanceLowerLimit = num(0), DistanceUpperLimit = num(-1),
		DistanceStep = num(0), PlayerToHideFrom = { default = nil, type = "Instance" },
	},
	init = function(self) BILLBOARDS[self] = true end,
	destroyed = function(self) BILLBOARDS[self] = nil end,
})
defclass("SurfaceGui", "LayerCollector", {
	props = {
		Adornee = { default = nil, type = "Instance" }, Face = enum("NormalId", "Front"), CanvasSize = vec2(800, 600),
		AlwaysOnTop = bool(false), LightInfluence = num(1), Brightness = num(1), PixelsPerStud = num(50),
		SizingMode = any("FixedSize"), Active = bool(true), ClipsDescendants = bool(true), ToolPunchThroughDistance = num(0),
		ZOffset = num(0), MaxDistance = num(1000),
	},
})

-------------------------------------------------------------------- GuiObject

local function tween_props(self, goals, dir, style, time, override, callback)
	local d = DATA[self]
	if d.gui_tween and not override then return false end
	if d.gui_tween then d.gui_tween:Cancel() end
	local info = EXPORT.TweenInfo.new(time or 1, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out)
	local tw = SERVICES.TweenService or game_service("TweenService")
	local t = tw:Create(self, info, goals)
	d.gui_tween = t
	t.Completed:Connect(function(state)
		if d.gui_tween == t then d.gui_tween = nil end
		if callback then callback(state) end
	end)
	t:Play()
	return true
end

defclass("GuiObject", "GuiBase2d", {
	abstract = true,
	props = {
		Size = ud2(0, 100, 0, 100), Position = ud2(0, 0, 0, 0), AnchorPoint = vec2(0, 0), Rotation = num(0),
		BackgroundColor3 = col(163, 162, 165), BackgroundTransparency = num(0),
		BackgroundColor = { type = "BrickColor", clone = false, get = function(_, d) return BrickColor.new(d.p.BackgroundColor3) end,
			set = function(self, _, b) self.BackgroundColor3 = b.Color end },
		BorderColor3 = col(27, 42, 53), BorderSizePixel = { default = 0, type = "int" }, BorderMode = enum("BorderMode", "Outline"),
		Transparency = { type = "number", clone = false, get = function(_, d) return d.p.BackgroundTransparency end,
			set = function(self, _, v) self.BackgroundTransparency = v end },
		Visible = bool(true), ZIndex = { default = 1, type = "int" }, LayoutOrder = { default = 0, type = "int" },
		ClipsDescendants = bool(false), Active = bool(false), Selectable = bool(false), Interactable = bool(true),
		SizeConstraint = enum("SizeConstraint", "RelativeXY"), AutomaticSize = enum("AutomaticSize", "None"),
		NextSelectionUp = any(nil), NextSelectionDown = any(nil), NextSelectionLeft = any(nil), NextSelectionRight = any(nil),
		SelectionImageObject = any(nil), SelectionOrder = num(0), GuiState = any(nil), Draggable = bool(false),
	},
	events = { "InputBegan", "InputEnded", "InputChanged", "MouseEnter", "MouseLeave", "MouseMoved", "MouseWheelForward",
		"MouseWheelBackward", "SelectionGained", "SelectionLost", "TouchTap", "TouchPan", "TouchPinch", "TouchLongPress",
		"TouchRotate", "TouchSwipe", "DragBegin", "DragStopped" },
	methods = {
		TweenPosition = function(self, pos, dir, style, time, override, cb) return tween_props(self, { Position = pos }, dir, style, time, override, cb) end,
		TweenSize = function(self, size, dir, style, time, override, cb) return tween_props(self, { Size = size }, dir, style, time, override, cb) end,
		TweenSizeAndPosition = function(self, size, pos, dir, style, time, override, cb)
			return tween_props(self, { Size = size, Position = pos }, dir, style, time, override, cb)
		end,
	},
})

defclass("Frame", "GuiObject", { props = { Style = enum("FrameStyle", "Custom") } })
defclass("CanvasGroup", "GuiObject", { props = { GroupTransparency = num(0), GroupColor3 = col(255, 255, 255) } })
defclass("ViewportFrame", "GuiObject", { props = { CurrentCamera = any(nil), ImageColor3 = col(255, 255, 255), ImageTransparency = num(0),
	Ambient = col(200, 200, 200), LightColor = col(140, 140, 140), LightDirection = { default = vec(-1, -1, -1), type = "Vector3" } } })
defclass("VideoFrame", "GuiObject", { props = { Video = str(""), Playing = bool(false), Looped = bool(false), Volume = num(1) },
	methods = { Play = function(self) self.Playing = true end, Pause = function(self) self.Playing = false end } })
defclass("ScrollingFrame", "GuiObject", {
	props = {
		CanvasSize = ud2(0, 0, 2, 0), CanvasPosition = vec2(0, 0), ScrollBarThickness = { default = 12, type = "int" },
		ScrollingDirection = enum("ScrollingDirection", "XY"), ScrollingEnabled = bool(true),
		AutomaticCanvasSize = enum("AutomaticSize", "None"), ElasticBehavior = any("WhenScrollable"),
		ScrollBarImageColor3 = col(0, 0, 0), ScrollBarImageTransparency = num(0), VerticalScrollBarInset = any("None"),
		HorizontalScrollBarInset = any("None"), VerticalScrollBarPosition = any("Right"), TopImage = str(""), MidImage = str(""), BottomImage = str(""),
		AbsoluteCanvasSize = { readonly = true, get = function(_, d) return d.canvas and v2(d.canvas[1], d.canvas[2]) or v2(0, 0) end },
		AbsoluteWindowSize = { readonly = true, get = function(_, d) return d.abs and v2(d.abs[3], d.abs[4]) or v2(0, 0) end },
	},
	init = function(_, d) d.p.ClipsDescendants = true d.p.BackgroundColor3 = c3(255, 255, 255) end,
})

local text_props = {
	Text = str("Label"), TextColor3 = col(0, 0, 0), TextSize = num(14), TextScaled = bool(false), TextWrapped = bool(false),
	TextWrap = { type = "bool", clone = false, get = function(_, d) return d.p.TextWrapped end, set = function(s, _, v) s.TextWrapped = v end },
	Font = enum("Font", "Legacy"), FontFace = any(nil), TextXAlignment = enum("TextXAlignment", "Center"),
	TextYAlignment = enum("TextYAlignment", "Center"), TextTransparency = num(0), TextStrokeColor3 = col(0, 0, 0),
	TextStrokeTransparency = num(1), RichText = bool(false), LineHeight = num(1), MaxVisibleGraphemes = { default = -1, type = "int" },
	TextTruncate = enum("TextTruncate", "None"), TextDirection = any("Auto"), OpenTypeFeatures = str(""),
	TextBounds = { readonly = true, get = function(_, d)
		local w, h = native.gui_measure(tostring(d.p.Text), d.text_size or d.p.TextSize, d.p.TextWrapped and d.abs and d.abs[3] or -1)
		return v2(w, h)
	end },
	TextFits = { readonly = true, get = function() return true end },
	ContentText = { readonly = true, get = function(_, d) return (tostring(d.p.Text):gsub("<[^>]->", "")) end },
	LocalizationMatchIdentifier = str(""), LocalizationMatchedSourceText = str(""),
}
local function text_class(name, super, extra)
	local props = table.clone(text_props)
	for k, v in extra or {} do props[k] = v end
	return defclass(name, super, { props = props, init = function(_, d)
		d.p.FontFace = EXPORT.Font.fromEnum(Enum.Font.Legacy)
		d.p.BackgroundColor3 = c3(255, 255, 255)
		if name ~= "TextLabel" then d.p.Text = name == "TextBox" and "TextBox" or "Button" end
		d.p.Size = udim2(0, 200, 0, 50)
	end })
end

defclass("GuiLabel", "GuiObject", { abstract = true })
defclass("GuiButton", "GuiObject", {
	abstract = true,
	props = { AutoButtonColor = bool(true), Modal = bool(false), Selected = bool(false), Style = enum("ButtonStyle", "Custom") },
	events = { "MouseButton1Click", "MouseButton1Down", "MouseButton1Up", "MouseButton2Click", "MouseButton2Down",
		"MouseButton2Up", "Activated", "SecondaryActivated" },
	init = function(_, d) d.p.Active = true end,
})
text_class("TextLabel", "GuiLabel")
text_class("TextButton", "GuiButton")
text_class("TextBox", "GuiObject", {
	PlaceholderText = str(""), PlaceholderColor3 = col(178, 178, 178), ClearTextOnFocus = bool(true), MultiLine = bool(false),
	TextEditable = bool(true), CursorPosition = { default = 1, type = "int" }, SelectionStart = { default = -1, type = "int" },
	ShowNativeInput = bool(true), TextInputType = any("Default"),
})
local tb = CLASSES.TextBox
tb.events.FocusLost = true
tb.events.Focused = true
tb.events.ReturnPressedFromOnScreenKeyboard = true
tb.methods.CaptureFocus = function(self) local d = DATA[self] if d.gui_node then native.gui_focus(d.gui_node, true) end end
tb.methods.ReleaseFocus = function(self) local d = DATA[self] if d.gui_node then native.gui_focus(d.gui_node, false) end end
tb.methods.IsFocused = function(self) local d = DATA[self] return d.gui_node ~= nil and native.gui_focused(d.gui_node) end
tb.methods.captureFocus = tb.methods.CaptureFocus

local image_props = {
	Image = str(""), ImageContent = any(""), ImageColor3 = col(255, 255, 255), ImageTransparency = num(0),
	ScaleType = enum("ScaleType", "Stretch"), SliceCenter = any(nil), SliceScale = num(1), TileSize = ud2(1, 0, 1, 0),
	ImageRectOffset = vec2(0, 0), ImageRectSize = vec2(0, 0), ResampleMode = enum("ResamplerMode", "Default"),
	IsLoaded = { readonly = true, get = function() return true end },
}
local image_button_props = table.clone(image_props)
image_button_props.HoverImage = str("")
image_button_props.PressedImage = str("")
defclass("ImageLabel", "GuiLabel", { props = image_props, init = function(_, d) d.p.BackgroundColor3 = c3(255, 255, 255) end })
defclass("ImageButton", "GuiButton", { props = image_button_props, init = function(_, d) d.p.BackgroundColor3 = c3(255, 255, 255) end })

-------------------------------------------------------------------- UI components

defclass("UIBase", "Instance", { abstract = true })
defclass("UIComponent", "UIBase", { abstract = true })
defclass("UIConstraint", "UIComponent", { abstract = true })
defclass("UILayout", "UIComponent", { abstract = true })
defclass("UIGridStyleLayout", "UILayout", {
	abstract = true,
	props = {
		FillDirection = enum("FillDirection", "Vertical"), HorizontalAlignment = enum("HorizontalAlignment", "Left"),
		VerticalAlignment = enum("VerticalAlignment", "Top"), SortOrder = enum("SortOrder", "LayoutOrder"),
		AbsoluteContentSize = { readonly = true, get = function(_, d) return d.content and v2(d.content[1], d.content[2]) or v2(0, 0) end },
	},
	methods = { ApplyLayout = function() end },
})
defclass("UIListLayout", "UIGridStyleLayout", { props = {
	Padding = udim(0, 0), Wraps = bool(false), HorizontalFlex = any("None"), VerticalFlex = any("None"), ItemLineAlignment = any("Automatic"),
} })
defclass("UIGridLayout", "UIGridStyleLayout", { props = {
	CellSize = ud2(0, 100, 0, 100), CellPadding = ud2(0, 5, 0, 5), FillDirectionMaxCells = { default = 0, type = "int" },
	StartCorner = any("TopLeft"),
}, init = function(_, d) d.p.FillDirection = Enum.FillDirection.Horizontal end })
defclass("UITableLayout", "UIGridStyleLayout", { props = { Padding = ud2(0, 0, 0, 0), FillEmptySpaceColumns = bool(false), FillEmptySpaceRows = bool(false), MajorAxis = any("RowMajor") } })
defclass("UIPageLayout", "UIGridStyleLayout", { props = { Padding = udim(0, 0), Animated = bool(true), Circular = bool(false),
	EasingStyle = enum("EasingStyle", "Back"), EasingDirection = enum("EasingDirection", "Out"), TweenTime = num(1),
	CurrentPage = { default = nil, type = "Instance", readonly = true }, GamepadInputEnabled = bool(true), ScrollWheelInputEnabled = bool(true), TouchInputEnabled = bool(true) },
	methods = { Next = function() end, Previous = function() end, JumpTo = function() end, JumpToIndex = function() end },
	events = { "PageEnter", "PageLeave", "Stopped" } })
defclass("UICorner", "UIComponent", { props = { CornerRadius = udim(0, 8) } })
defclass("UIStroke", "UIComponent", { props = {
	Thickness = num(1), Color = col(0, 0, 0), Transparency = num(0), Enabled = bool(true),
	ApplyStrokeMode = enum("ApplyStrokeMode", "Contextual"), LineJoinMode = enum("LineJoinMode", "Round"),
} })
defclass("UIGradient", "UIComponent", { props = {
	Color = { default = function() return EXPORT.ColorSequence.new(Color3.new(1, 1, 1)) end, type = "ColorSequence" },
	Transparency = { default = function() return EXPORT.NumberSequence.new(0) end, type = "NumberSequence" },
	Offset = vec2(0, 0), Rotation = num(0), Enabled = bool(true),
} })
defclass("UIPadding", "UIComponent", { props = {
	PaddingLeft = udim(0, 0), PaddingRight = udim(0, 0), PaddingTop = udim(0, 0), PaddingBottom = udim(0, 0),
} })
defclass("UIScale", "UIComponent", { props = { Scale = num(1) } })
defclass("UIAspectRatioConstraint", "UIConstraint", { props = {
	AspectRatio = num(1), AspectType = enum("AspectType", "FitWithinMaxSize"), DominantAxis = enum("DominantAxis", "Width"),
} })
defclass("UISizeConstraint", "UIConstraint", { props = { MinSize = vec2(0, 0), MaxSize = vec2(math.huge, math.huge) } })
defclass("UITextSizeConstraint", "UIConstraint", { props = { MinTextSize = { default = 1, type = "int" }, MaxTextSize = { default = 100, type = "int" } } })
defclass("UIFlexItem", "UIComponent", { props = { FlexMode = any("None"), GrowRatio = num(0), ShrinkRatio = num(0), ItemLineAlignment = any("Automatic") } })
defclass("UIDragDetector", "UIComponent", { loose = true, props = { Enabled = bool(true) }, events = { "DragStart", "DragContinue", "DragEnd" } })

-------------------------------------------------------------------- layout

local function child_of_class(d, cn)
	for _, c in d.children do
		local cd = DATA[c]
		if class_is_a(cd.cls, cn) then return c, cd end
	end
	return nil
end

local function resolve_size(d, pw, ph)
	local s = d.p.Size
	local base_w, base_h = pw, ph
	local sc = d.p.SizeConstraint
	if sc == Enum.SizeConstraint.RelativeXX then base_h = pw
	elseif sc == Enum.SizeConstraint.RelativeYY then base_w = ph end
	local w = base_w * s.X.Scale + s.X.Offset
	local h = base_h * s.Y.Scale + s.Y.Offset
	for _, c in d.children do
		local cd = DATA[c]
		local cn = cd.cls.name
		if cn == "UISizeConstraint" then
			w = math.clamp(w, cd.p.MinSize.X, math.max(cd.p.MinSize.X, cd.p.MaxSize.X))
			h = math.clamp(h, cd.p.MinSize.Y, math.max(cd.p.MinSize.Y, cd.p.MaxSize.Y))
		elseif cn == "UIAspectRatioConstraint" then
			local r = math.max(cd.p.AspectRatio, 1e-3)
			if cd.p.AspectType == Enum.AspectType.FitWithinMaxSize then
				if w / h > r then w = h * r else h = w / r end
			elseif cd.p.DominantAxis == Enum.DominantAxis.Width then h = w / r
			else w = h * r end
		elseif cn == "UIScale" then
			w *= cd.p.Scale
			h *= cd.p.Scale
		end
	end
	return w, h
end

local function is_text(d) return d.cls.props.TextScaled ~= nil end

local function text_size(d, w, h)
	local size = d.p.TextSize
	local tc = child_of_class(d, "UITextSizeConstraint")
	if d.p.TextScaled then
		local text = tostring(d.p.Text):gsub("<[^>]->", "")
		local tw = native.gui_measure(text ~= "" and text or " ", 100)
		size = math.min(h * 0.9, w / math.max(tw / 100, 0.01) * 0.95)
		size = math.min(size, 100)
	end
	if tc then size = math.clamp(size, DATA[tc].p.MinTextSize, DATA[tc].p.MaxTextSize) end
	return math.max(1, math.floor(size))
end

local function sorted_layout_children(d, layout_d)
	local list = {}
	for i, c in d.children do
		local cd = DATA[c]
		if class_is_a(cd.cls, "GuiObject") and cd.p.Visible then table.insert(list, { c, cd, i }) end
	end
	if layout_d.p.SortOrder == Enum.SortOrder.Name then
		table.sort(list, function(a, b) return a[2].p.Name < b[2].p.Name end)
	elseif layout_d.p.SortOrder == Enum.SortOrder.LayoutOrder then
		table.sort(list, function(a, b)
			if a[2].p.LayoutOrder == b[2].p.LayoutOrder then return a[3] < b[3] end
			return a[2].p.LayoutOrder < b[2].p.LayoutOrder
		end)
	end
	return list
end

local layout_object

local function color_alpha(c, t) return c.R, c.G, c.B, 1 - math.clamp(t, 0, 1) end

local function render(inst, d, parent_node, px, py, x, y, w, h, z, group_t, mx, my, order)
	local node = d.gui_node
	if not node then
		node = native.gui_new(d.cls.name == "TextBox" and 1 or 0)
		d.gui_node = node
		all_nodes[inst] = node
	end
	seen_nodes[node] = true
	native.gui_parent(node, parent_node)
	local visible = d.p.Visible ~= false
	native.gui_rect(node, x - px, y - py, w, h, d.p.Rotation or 0, z, visible, d.p.ClipsDescendants == true)
	local old = d.abs
	d.abs = { x, y, w, h, d.p.Rotation or 0 }
	if not old or old[3] ~= w or old[4] ~= h then
		local ps = d.psignals and d.psignals.AbsoluteSize
		if ps and old then ps:Fire() end
	end
	if not old or old[1] ~= x or old[2] ~= y then
		local ps = d.psignals and d.psignals.AbsolutePosition
		if ps and old then ps:Fire() end
	end
	-- Background, corners and border.
	local bt = d.p.BackgroundTransparency or 1
	local bg = d.p.BackgroundColor3 or Color3.new(1, 1, 1)
	if d.cls.name == "ScreenGui" or d.cls.name == "BillboardGui" then bt = 1 end
	if class_is_a(d.cls, "GuiButton") and d.p.AutoButtonColor and d.hover then
		bg = bg:Lerp(Color3.new(0, 0, 0), d.pressed and 0.3 or 0.15)
	end
	local corner, border, bc, btrans = 0, 0, Color3.new(0, 0, 0), 0
	local stroke_text = 0
	local stroke_col, stroke_t = Color3.new(0, 0, 0), 0
	for _, c in d.children do
		local cd = DATA[c]
		local cn = cd.cls.name
		if cn == "UICorner" then
			corner = cd.p.CornerRadius.Scale * math.min(w, h) + cd.p.CornerRadius.Offset
		elseif cn == "UIStroke" and cd.p.Enabled then
			if is_text(d) and cd.p.ApplyStrokeMode == Enum.ApplyStrokeMode.Contextual then
				stroke_text, stroke_col, stroke_t = cd.p.Thickness, cd.p.Color, cd.p.Transparency
			else
				border, bc, btrans = cd.p.Thickness, cd.p.Color, cd.p.Transparency
			end
		end
	end
	if border == 0 and (d.p.BorderSizePixel or 0) > 0 then
		border, bc, btrans = d.p.BorderSizePixel, d.p.BorderColor3, bt
	end
	local r, g, b, a = color_alpha(bg, bt)
	a *= 1 - group_t
	native.gui_style(node, r, g, b, a, corner, border, bc.R, bc.G, bc.B, (1 - btrans) * (1 - group_t))
	if is_text(d) then
		local size = text_size(d, w, h)
		d.text_size = size
		local text = tostring(d.p.Text)
		if d.p.RichText then text = text:gsub("<[^>]->", "") end
		local tcol = d.p.TextColor3
		local tt = d.p.TextTransparency
		if d.cls.name == "TextBox" and text == "" then tcol = d.p.PlaceholderColor3 end
		if d.p.TextStrokeTransparency < 1 and stroke_text == 0 then
			stroke_text, stroke_col, stroke_t = 2, d.p.TextStrokeColor3, d.p.TextStrokeTransparency
		end
		local xa = d.p.TextXAlignment.Value
		local ya = d.p.TextYAlignment.Value
		local face = d.p.FontFace
		local family = face and face.Family
		local font_path = (type(family) == "string" and (family:sub(1, 6) == "res://" or family:sub(1, 7) == "user://")) and family or nil
		native.gui_text(node, text, size, tcol.R, tcol.G, tcol.B, (1 - tt) * (1 - group_t), xa, ya, (d.p.TextWrapped or d.p.TextScaled) and 1 or 0,
			math.floor(stroke_text * 2), stroke_col.R, stroke_col.G, stroke_col.B, (1 - stroke_t) * (1 - group_t), font_path)
		if d.cls.name == "TextBox" then
			native.gui_textbox(node, tostring(d.p.PlaceholderText), d.p.TextEditable)
			local live = native.gui_get_text(node)
			if native.gui_focused(node) and live ~= d.p.Text then
				d.p.Text = live
				notify_changed(inst, d, "Text")
			end
		end
	end
	local cn = d.cls.name
	if cn == "ImageLabel" or cn == "ImageButton" then
		-- res:// / user:// images (png, jpg, svg) and res://...glb model portraits.
		local img = d.p.Image
		if cn == "ImageButton" and d.hover then
			if d.pressed and d.p.PressedImage ~= "" then img = d.p.PressedImage
			elseif d.p.HoverImage ~= "" then img = d.p.HoverImage end
		end
		img = tostring(img or "")
		if img:sub(1, 6) ~= "res://" and img:sub(1, 7) ~= "user://" then img = "" end
		local ic = d.p.ImageColor3
		native.gui_image(node, img, ic.R, ic.G, ic.B, (1 - d.p.ImageTransparency) * (1 - group_t))
	end
	if visible and (class_is_a(d.cls, "GuiButton") or d.cls.name == "TextBox" or d.p.Active) then
		table.insert(HIT, { inst, d, x, y, w, h, order })
	end
	return node, visible
end

local function layout_children(inst, d, node, x, y, w, h, z, group_t, depth, order)
	-- Padding shrinks the content rect.
	local pad = child_of_class(d, "UIPadding")
	local cx, cy, cw, ch = x, y, w, h
	if pad then
		local pp = DATA[pad].p
		local l = pp.PaddingLeft.Scale * w + pp.PaddingLeft.Offset
		local r = pp.PaddingRight.Scale * w + pp.PaddingRight.Offset
		local t = pp.PaddingTop.Scale * h + pp.PaddingTop.Offset
		local b = pp.PaddingBottom.Scale * h + pp.PaddingBottom.Offset
		cx, cy, cw, ch = x + l, y + t, math.max(0, w - l - r), math.max(0, h - t - b)
	end
	local scroll_w, scroll_h = cw, ch
	if d.cls.name == "ScrollingFrame" then
		local cs = d.p.CanvasSize
		scroll_w = math.max(cw, w * cs.X.Scale + cs.X.Offset)
		scroll_h = math.max(ch, h * cs.Y.Scale + cs.Y.Offset)
		local cp = d.p.CanvasPosition
		cx -= cp.X
		cy -= cp.Y
	end
	local list = child_of_class(d, "UIListLayout")
	local grid = child_of_class(d, "UIGridLayout")
	local extent_x, extent_y = 0, 0
	if list or grid then
		local ld = DATA[list or grid]
		local items = sorted_layout_children(d, ld)
		local vertical = ld.p.FillDirection == Enum.FillDirection.Vertical
		local positions = {}
		if list then
			local pad_px = vertical and (ld.p.Padding.Scale * ch + ld.p.Padding.Offset) or (ld.p.Padding.Scale * cw + ld.p.Padding.Offset)
			local total = 0
			local sizes = {}
			for i, it in items do
				local iw, ih = resolve_size(it[2], scroll_w, scroll_h)
				sizes[i] = { iw, ih }
				total += (vertical and ih or iw) + (i > 1 and pad_px or 0)
			end
			local cursor = 0
			if vertical then
				if ld.p.VerticalAlignment == Enum.VerticalAlignment.Center then cursor = (ch - total) / 2
				elseif ld.p.VerticalAlignment == Enum.VerticalAlignment.Bottom then cursor = ch - total end
			else
				if ld.p.HorizontalAlignment == Enum.HorizontalAlignment.Center then cursor = (cw - total) / 2
				elseif ld.p.HorizontalAlignment == Enum.HorizontalAlignment.Right then cursor = cw - total end
			end
			local cross = 0
			for i, it in items do
				local iw, ih = sizes[i][1], sizes[i][2]
				local ix, iy
				if vertical then
					iy = cy + cursor
					if ld.p.HorizontalAlignment == Enum.HorizontalAlignment.Center then ix = cx + (cw - iw) / 2
					elseif ld.p.HorizontalAlignment == Enum.HorizontalAlignment.Right then ix = cx + cw - iw
					else ix = cx end
					cursor += ih + pad_px
					cross = math.max(cross, iw)
				else
					ix = cx + cursor
					if ld.p.VerticalAlignment == Enum.VerticalAlignment.Center then iy = cy + (ch - ih) / 2
					elseif ld.p.VerticalAlignment == Enum.VerticalAlignment.Bottom then iy = cy + ch - ih
					else iy = cy end
					cursor += iw + pad_px
					cross = math.max(cross, ih)
				end
				positions[it[1]] = { ix, iy, iw, ih }
			end
			ld.content = vertical and { cross, total } or { total, cross }
		else
			local cell = ld.p.CellSize
			local gap = ld.p.CellPadding
			local cwid = cell.X.Scale * cw + cell.X.Offset
			local chei = cell.Y.Scale * ch + cell.Y.Offset
			local gx = gap.X.Scale * cw + gap.X.Offset
			local gy = gap.Y.Scale * ch + gap.Y.Offset
			local per = vertical and math.max(1, math.floor((ch + gy) / (chei + gy))) or math.max(1, math.floor((cw + gx) / (cwid + gx)))
			if ld.p.FillDirectionMaxCells > 0 then per = math.min(per, ld.p.FillDirectionMaxCells) end
			local rows = math.ceil(#items / per)
			for i, it in items do
				local k = i - 1
				local major, minor = k % per, k // per
				local col_i, row_i = vertical and minor or major, vertical and major or minor
				positions[it[1]] = { cx + col_i * (cwid + gx), cy + row_i * (chei + gy), cwid, chei }
			end
			local cols = vertical and rows or math.min(per, #items)
			local rws = vertical and math.min(per, #items) or rows
			ld.content = { cols * (cwid + gx) - gx, rws * (chei + gy) - gy }
		end
		for _, it in items do
			local pos = positions[it[1]]
			layout_object(it[1], it[2], node, x, y, pos[1], pos[2], pos[3], pos[4], z, group_t, depth + 1, true)
			extent_x = math.max(extent_x, pos[1] + pos[3] - cx)
			extent_y = math.max(extent_y, pos[2] + pos[4] - cy)
		end
		for _, c in d.children do
			local cd = DATA[c]
			if class_is_a(cd.cls, "GuiObject") and not positions[c] and cd.gui_node then
				native.gui_rect(cd.gui_node, 0, 0, 0, 0, 0, 0, false, false)
				seen_nodes[cd.gui_node] = true
			end
		end
	else
		for _, c in d.children do
			local cd = DATA[c]
			if class_is_a(cd.cls, "GuiObject") then
				local ex, ey = layout_object(c, cd, node, x, y, cx, cy, scroll_w, scroll_h, z, group_t, depth + 1, false)
				if ex then
					extent_x = math.max(extent_x, ex - cx)
					extent_y = math.max(extent_y, ey - cy)
				end
			end
		end
	end
	if d.cls.name == "ScrollingFrame" then
		local auto = d.p.AutomaticCanvasSize
		local cw2, ch2 = scroll_w, scroll_h
		if auto == Enum.AutomaticSize.Y or auto == Enum.AutomaticSize.XY then ch2 = math.max(ch, extent_y) end
		if auto == Enum.AutomaticSize.X or auto == Enum.AutomaticSize.XY then cw2 = math.max(cw, extent_x) end
		d.canvas = { cw2, ch2 }
		d.scroll_limit = { math.max(0, cw2 - cw), math.max(0, ch2 - ch) }
	end
end

-- Lays out one GuiObject inside a parent rect (absolute pixels). Returns its far corner.
layout_object = function(inst, d, parent_node, px, py, rx, ry, rw, rh, z, group_t, depth, placed)
	local x, y, w, h
	if placed then
		x, y, w, h = rx, ry, rw, rh
	else
		w, h = resolve_size(d, rw, rh)
		local p = d.p.Position
		local ap = d.p.AnchorPoint
		x = rx + rw * p.X.Scale + p.X.Offset - ap.X * w
		y = ry + rh * p.Y.Scale + p.Y.Offset - ap.Y * h
	end
	if is_text(d) then
		local auto = d.p.AutomaticSize
		if auto ~= Enum.AutomaticSize.None then
			local tw, th = native.gui_measure(tostring(d.p.Text):gsub("<[^>]->", ""), d.p.TextSize, d.p.TextWrapped and w or -1)
			if auto == Enum.AutomaticSize.X or auto == Enum.AutomaticSize.XY then w = math.max(w, tw + 4) end
			if auto == Enum.AutomaticSize.Y or auto == Enum.AutomaticSize.XY then h = math.max(h, th + 2) end
		end
	end
	local gt = group_t
	if d.cls.name == "CanvasGroup" then gt = 1 - (1 - gt) * (1 - d.p.GroupTransparency) end
	local zi = d.p.ZIndex or 1
	local node, visible = render(inst, d, parent_node, px, py, x, y, w, h, zi, gt, nil, nil, depth)
	if visible then layout_children(inst, d, node, x, y, w, h, zi, gt, depth, depth) end
	return x + w, y + h
end

local function layout_root(gui, d, x, y, w, h, z)
	local node, visible = render(gui, d, -1, 0, 0, x, y, w, h, z, 0, nil, nil, 0)
	native.gui_rect(node, x, y, w, h, 0, z, visible and d.p.Enabled ~= false, false)
	if visible and d.p.Enabled ~= false then layout_children(gui, d, node, x, y, w, h, 0, 0, 0, 0) end
end

local function camera_fov()
	return CAMERA and DATA[CAMERA].p.FieldOfView or 70
end

local function billboard_target(d)
	local adornee = d.p.Adornee or d.parent
	if not adornee or DATA[adornee].destroyed then return nil end
	local ad = DATA[adornee]
	if class_is_a(ad.cls, "BasePart") then
		if not WORLD_PARTS[adornee] then return nil end
		return part_cframe(adornee, ad).Position, ad.p.Size
	elseif ad.cls.name == "Attachment" or ad.cls.name == "Bone" then
		return attachment_world(adornee).Position, vec(1, 1, 1)
	elseif class_is_a(ad.cls, "Model") and ad.in_world then
		local c = adornee:GetPivot()
		return c.Position, vec(4, 4, 4)
	end
	return nil
end

-------------------------------------------------------------------- leaderstats board (CoreGui player list)

local board = {}
local function board_node(i)
	if not board[i] then board[i] = native.gui_new(0) end
	seen_nodes[board[i]] = true
	return board[i]
end
local function draw_leaderstats(vw)
	local player = LOCAL_PLAYER
	if not player then return end
	local ls = find_child_named(DATA[player], "leaderstats")
	if not ls then return end
	local stats = {}
	for _, c in DATA[ls].children do
		local cd = DATA[c]
		if class_is_a(cd.cls, "ValueBase") then table.insert(stats, cd) end
	end
	if #stats == 0 then return end
	local colw = 90
	local width = 140 + colw * #stats
	local x0 = vw - width - 8
	local bgn = board_node(1)
	native.gui_parent(bgn, -1)
	native.gui_rect(bgn, x0, 8, width, 56, 0, 900, true, false)
	native.gui_style(bgn, 0.1, 0.1, 0.12, 0.65, 6, 0, 0, 0, 0, 0)
	native.gui_text(bgn, "", 1, 1, 1, 1, 0, 0, 0, false, 0, 0, 0, 0, 0)
	local hdr = board_node(2)
	native.gui_parent(hdr, bgn)
	native.gui_rect(hdr, 8, 4, 132, 22, 0, 1, true, false)
	native.gui_style(hdr, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
	native.gui_text(hdr, "Player", 14, 0.75, 0.75, 0.8, 1, 0, 1, false, 0, 0, 0, 0, 0)
	local nm = board_node(3)
	native.gui_parent(nm, bgn)
	native.gui_rect(nm, 8, 28, 132, 24, 0, 1, true, false)
	native.gui_style(nm, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
	native.gui_text(nm, DATA[player].p.DisplayName, 16, 1, 1, 1, 1, 0, 1, false, 0, 0, 0, 0, 0)
	for i, sd in stats do
		local h = board_node(2 + i * 2)
		native.gui_parent(h, bgn)
		native.gui_rect(h, 140 + (i - 1) * colw, 4, colw, 22, 0, 1, true, false)
		native.gui_style(h, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
		native.gui_text(h, sd.p.Name, 14, 0.75, 0.75, 0.8, 1, 2, 1, false, 0, 0, 0, 0, 0)
		local v = board_node(3 + i * 2)
		native.gui_parent(v, bgn)
		native.gui_rect(v, 140 + (i - 1) * colw, 28, colw, 24, 0, 1, true, false)
		native.gui_style(v, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
		local value = sd.p.Value
		if is_instance(value) then value = DATA[value].p.Name end
		native.gui_text(v, tostring(value), 16, 1, 1, 1, 1, 2, 1, false, 0, 0, 0, 0, 0)
	end
end

-------------------------------------------------------------------- per-frame pass

function step_gui()
	table.clear(HIT)
	table.clear(seen_nodes)
	local vw, vh = native.viewport_size()
	local player = LOCAL_PLAYER
	local pg = player and DATA[player].gui
	if pg then
		local guis = {}
		for _, g in DATA[pg].children do
			local gd = DATA[g]
			if gd.cls.name == "ScreenGui" then table.insert(guis, { g, gd }) end
		end
		table.sort(guis, function(a, b) return a[2].p.DisplayOrder < b[2].p.DisplayOrder end)
		for i, e in guis do
			local gd = e[2]
			local top = gd.p.IgnoreGuiInset and 0 or GUI_INSET
			layout_root(e[1], gd, 0, top, vw, vh - top, gd.p.DisplayOrder * 10 + i)
		end
	end
	-- Billboards anywhere in the world.
	local cam = CAMERA and part_free_camera_cframe and part_free_camera_cframe()
	for bb in BILLBOARDS do
		local d = DATA[bb]
		if d.in_game and d.p.Enabled then
			local pos, size = billboard_target(d)
			if pos and cam then
				local world = pos + d.p.StudsOffsetWorldSpace + d.p.ExtentsOffsetWorldSpace * size / 2
				world += cf_rotate(cam, d.p.StudsOffset + d.p.ExtentsOffset * size / 2)
				local sx, sy, front = native.world_to_screen(world)
				local dist = vector.magnitude(world - cam.Position)
				if front and dist <= d.p.MaxDistance then
					local px_per_stud = vh / (2 * dist * math.tan(math.rad(camera_fov()) / 2))
					local s = d.p.Size
					local w = s.X.Offset + s.X.Scale * px_per_stud
					local h = s.Y.Offset + s.Y.Scale * px_per_stud
					local x = sx - w / 2 + d.p.SizeOffset.X * w
					local y = sy - h / 2 - d.p.SizeOffset.Y * h
					layout_root(bb, d, x, y, w, h, d.p.AlwaysOnTop and 500 or -100)
				elseif d.gui_node then
					native.gui_rect(d.gui_node, 0, 0, 0, 0, 0, 0, false, false)
					seen_nodes[d.gui_node] = true
				end
			elseif d.gui_node then
				native.gui_rect(d.gui_node, 0, 0, 0, 0, 0, 0, false, false)
				seen_nodes[d.gui_node] = true
			end
		end
	end
	draw_leaderstats(vw)
	-- Anything not laid out this frame is hidden (unparented guis, disabled screens).
	for inst, node in all_nodes do
		if not seen_nodes[node] then
			local d = DATA[inst]
			if d and d.gui_node then native.gui_rect(node, 0, 0, 0, 0, 0, 0, false, false) end
		end
	end
	for i, node in board do
		if not seen_nodes[node] then native.gui_rect(node, 0, 0, 0, 0, 0, 0, false, false) end
	end
	-- TextBox focus events.
	local ev = native.poll_gui()
	for i = 1, #ev, 2 do
		local id, kind = ev[i], ev[i + 1]
		for inst, node in all_nodes do
			if node == id then
				local d = DATA[inst]
				if kind == 3 then
					if d.p.ClearTextOnFocus then d.p.Text = "" notify_changed(inst, d, "Text") end
					fire_event(d, "Focused")
				else
					local live = native.gui_get_text(id)
					if live ~= d.p.Text then d.p.Text = live notify_changed(inst, d, "Text") end
					fire_event(d, "FocusLost", kind == 2, nil)
				end
				break
			end
		end
	end
end

-------------------------------------------------------------------- pointer routing

local function contains(e, x, y) return x >= e[3] and y >= e[4] and x <= e[3] + e[5] and y <= e[4] + e[6] end

local hovered = {}
local pressed_btn = {}

-- Returns true when the GUI consumed the input (gameProcessedEvent).
function gui_pointer(kind, x, y, button, input)
	local top
	for i = #HIT, 1, -1 do
		local e = HIT[i]
		if contains(e, x, y) and e[2].p.Visible ~= false and e[2].p.Interactable ~= false then
			if not top or e[7] >= top[7] then top = e end
		end
	end
	if kind == "motion" then
		local now_hover = {}
		for _, e in HIT do
			if contains(e, x, y) then now_hover[e[1]] = e end
		end
		for inst, e in now_hover do
			if not hovered[inst] then e[2].hover = true fire_event(e[2], "MouseEnter", x, y - GUI_INSET) end
			fire_event(e[2], "MouseMoved", x, y - GUI_INSET)
		end
		for inst, e in hovered do
			if not now_hover[inst] then
				local d = DATA[inst]
				if d then d.hover = false d.pressed = false fire_event(d, "MouseLeave", x, y - GUI_INSET) end
			end
		end
		hovered = now_hover
		return false
	end
	if kind == "wheel" then
		for i = #HIT, 1, -1 do end
		-- Scroll the innermost ScrollingFrame under the pointer.
		local best
		local function visit(inst)
			local d = DATA[inst]
			if d.cls.name == "ScrollingFrame" and d.abs and d.p.ScrollingEnabled then
				local a = d.abs
				if x >= a[1] and y >= a[2] and x <= a[1] + a[3] and y <= a[2] + a[4] then best = inst end
			end
			for _, c in d.children do visit(c) end
		end
		local pg = LOCAL_PLAYER and DATA[LOCAL_PLAYER].gui
		if pg then visit(pg) end
		if best then
			local d = DATA[best]
			local lim = d.scroll_limit or { 0, 0 }
			local cp = d.p.CanvasPosition
			best.CanvasPosition = v2(cp.X, math.clamp(cp.Y - button * 40, 0, lim[2]))
			return true
		end
		return top ~= nil
	end
	if not top then return false end
	local d = top[2]
	if kind == "down" then
		if button == 1 then
			d.pressed = true
			pressed_btn[1] = top[1]
			fire_event(d, "MouseButton1Down", x, y - GUI_INSET)
		elseif button == 2 then
			pressed_btn[2] = top[1]
			fire_event(d, "MouseButton2Down", x, y - GUI_INSET)
		end
		if input then fire_event(d, "InputBegan", input) end
		return d.p.Active or class_is_a(d.cls, "GuiButton") or d.cls.name == "TextBox"
	elseif kind == "up" then
		if button == 1 then
			d.pressed = false
			fire_event(d, "MouseButton1Up", x, y - GUI_INSET)
			if pressed_btn[1] == top[1] then
				fire_event(d, "MouseButton1Click")
				fire_event(d, "Activated", input, 1)
			end
			pressed_btn[1] = nil
		elseif button == 2 then
			fire_event(d, "MouseButton2Up", x, y - GUI_INSET)
			if pressed_btn[2] == top[1] then
				fire_event(d, "MouseButton2Click")
				fire_event(d, "SecondaryActivated", input)
			end
			pressed_btn[2] = nil
		end
		if input then fire_event(d, "InputEnded", input) end
		return true
	end
	return false
end

function gui_objects_at(x, y)
	local out = {}
	local function visit(inst)
		local d = DATA[inst]
		if class_is_a(d.cls, "GuiObject") and d.abs and d.p.Visible then
			local a = d.abs
			if x >= a[1] and y >= a[2] and x <= a[1] + a[3] and y <= a[2] + a[4] then table.insert(out, 1, inst) end
		end
		for _, c in d.children do visit(c) end
	end
	local pg = LOCAL_PLAYER and DATA[LOCAL_PLAYER].gui
	if pg then visit(pg) end
	return out
end
