--!nocheck
-- Enum.<Type>.<Item>. Items are unique objects, so == works as on Roblox.

local ITEM = {}
TYPES[ITEM] = "EnumItem"
local ENUMTYPE = {}
TYPES[ENUMTYPE] = "Enum"

ITEM.__index = function(self, k)
	if k == "IsA" then return function(s, name) return rawget(s, "EnumType")._name == name end end
	error(tostring(k) .. " is not a valid member of \"" .. tostring(self) .. "\"", 2)
end
ITEM.__newindex = function() error("EnumItem is read-only", 2) end
ITEM.__tostring = function(self) return "Enum." .. rawget(self, "EnumType")._name .. "." .. rawget(self, "Name") end
ENUM_ITEM_META = ITEM

local enum_methods = {
	GetEnumItems = function(e) return table.clone(e._list) end,
	FromName = function(e, n) return e._items[n] end,
	FromValue = function(e, v) return e._values[v] end,
}
ENUMTYPE.__index = function(self, k)
	local item = rawget(self, "_items")[k]
	if item then return item end
	local m = enum_methods[k]
	if m then return m end
	error(tostring(k) .. " is not a valid member of \"Enum." .. rawget(self, "_name") .. "\"", 2)
end
ENUMTYPE.__newindex = function() error("Enum is read-only", 2) end
ENUMTYPE.__tostring = function(self) return rawget(self, "_name") end

local ENUMS = {}
local function define(name, items)
	local e = setmetatable({ _name = name, _items = {}, _values = {}, _list = {} }, ENUMTYPE)
	local value = 0
	for _, entry in items do
		local item_name, v, alias
		if type(entry) == "table" then item_name, v, alias = entry[1], entry[2], entry[3] else item_name, v = entry, value end
		value = v + 1
		local existing = alias and e._items[alias]
		local item = existing or setmetatable({ Name = item_name, Value = v, EnumType = e }, ITEM)
		e._items[item_name] = item
		if not existing then
			e._values[v] = e._values[v] or item
			table.insert(e._list, item)
		end
	end
	ENUMS[name] = e
	return e
end

local function seq(...) return { ... } end

-- KeyCode values follow Roblox's numbering.
local keys = {
	{ "Unknown", 0 }, { "Backspace", 8 }, { "Tab", 9 }, { "Clear", 12 }, { "Return", 13 }, { "Pause", 19 }, { "Escape", 27 },
	{ "Space", 32 }, { "QuotedDouble", 34 }, { "Hash", 35 }, { "Dollar", 36 }, { "Percent", 37 }, { "Ampersand", 38 },
	{ "Quote", 39 }, { "LeftParenthesis", 40 }, { "RightParenthesis", 41 }, { "Asterisk", 42 }, { "Plus", 43 },
	{ "Comma", 44 }, { "Minus", 45 }, { "Period", 46 }, { "Slash", 47 },
	{ "Zero", 48 }, { "One", 49 }, { "Two", 50 }, { "Three", 51 }, { "Four", 52 }, { "Five", 53 }, { "Six", 54 },
	{ "Seven", 55 }, { "Eight", 56 }, { "Nine", 57 }, { "Colon", 58 }, { "Semicolon", 59 }, { "LessThan", 60 },
	{ "Equals", 61 }, { "GreaterThan", 62 }, { "Question", 63 }, { "At", 64 }, { "LeftBracket", 91 },
	{ "BackSlash", 92 }, { "RightBracket", 93 }, { "Caret", 94 }, { "Underscore", 95 }, { "Backquote", 96 },
}
for i = 0, 25 do table.insert(keys, { string.char(65 + i), 97 + i }) end
for _, k in {
	{ "LeftCurly", 123 }, { "Pipe", 124 }, { "RightCurly", 125 }, { "Tilde", 126 }, { "Delete", 127 },
	{ "KeypadZero", 256 }, { "KeypadOne", 257 }, { "KeypadTwo", 258 }, { "KeypadThree", 259 }, { "KeypadFour", 260 },
	{ "KeypadFive", 261 }, { "KeypadSix", 262 }, { "KeypadSeven", 263 }, { "KeypadEight", 264 }, { "KeypadNine", 265 },
	{ "KeypadPeriod", 266 }, { "KeypadDivide", 267 }, { "KeypadMultiply", 268 }, { "KeypadMinus", 269 },
	{ "KeypadPlus", 270 }, { "KeypadEnter", 271 }, { "KeypadEquals", 272 },
	{ "Up", 273 }, { "Down", 274 }, { "Right", 275 }, { "Left", 276 }, { "Insert", 277 }, { "Home", 278 },
	{ "End", 279 }, { "PageUp", 280 }, { "PageDown", 281 },
	{ "F1", 282 }, { "F2", 283 }, { "F3", 284 }, { "F4", 285 }, { "F5", 286 }, { "F6", 287 }, { "F7", 288 },
	{ "F8", 289 }, { "F9", 290 }, { "F10", 291 }, { "F11", 292 }, { "F12", 293 },
	{ "NumLock", 300 }, { "CapsLock", 301 }, { "ScrollLock", 302 }, { "RightShift", 303 }, { "LeftShift", 304 },
	{ "RightControl", 305 }, { "LeftControl", 306 }, { "RightAlt", 307 }, { "LeftAlt", 308 }, { "RightMeta", 309 },
	{ "LeftMeta", 310 }, { "LeftSuper", 311 }, { "RightSuper", 312 }, { "Menu", 319 },
	{ "ButtonX", 1000 }, { "ButtonY", 1001 }, { "ButtonA", 1002 }, { "ButtonB", 1003 }, { "ButtonR1", 1004 },
	{ "ButtonL1", 1005 }, { "ButtonR2", 1006 }, { "ButtonL2", 1007 }, { "ButtonR3", 1008 }, { "ButtonL3", 1009 },
	{ "ButtonStart", 1010 }, { "ButtonSelect", 1011 }, { "DPadLeft", 1012 }, { "DPadRight", 1013 },
	{ "DPadUp", 1014 }, { "DPadDown", 1015 }, { "Thumbstick1", 1016 }, { "Thumbstick2", 1017 },
	{ "MouseLeftButton", 1018 }, { "MouseRightButton", 1019 }, { "MouseMiddleButton", 1020 },
} do table.insert(keys, k) end
define("KeyCode", keys)

define("UserInputType", seq("MouseButton1", "MouseButton2", "MouseButton3", "MouseWheel", "MouseMovement", { "Touch", 7 },
	{ "Keyboard", 8 }, "Focus", "Accelerometer", "Gyro", "Gamepad1", "Gamepad2", "Gamepad3", "Gamepad4", "Gamepad5",
	"Gamepad6", "Gamepad7", "Gamepad8", "TextInput", "InputMethod", "None"))
define("UserInputState", seq("Begin", "Change", "End", "Cancel", "None"))
define("ModifierKey", seq("Shift", "Ctrl", "Alt", "Meta"))
define("MouseBehavior", seq("Default", "LockCenter", "LockCurrentPosition"))
define("ContextActionResult", seq("Sink", "Pass"))
define("ContextActionPriority", seq({ "Low", 1000 }, { "Medium", 2000 }, { "Default", 2000, "Medium" }, { "High", 3000 }))
define("Material", seq({ "Plastic", 256 }, { "SmoothPlastic", 272 }, { "Neon", 288 }, { "Wood", 512 },
	{ "WoodPlanks", 528 }, { "Marble", 784 }, { "Basalt", 788 }, { "Slate", 800 }, { "CrackedLava", 804 },
	{ "Concrete", 816 }, { "Limestone", 820 }, { "Granite", 832 }, { "Pavement", 836 }, { "Brick", 848 },
	{ "Pebble", 864 }, { "Cobblestone", 880 }, { "Rock", 896 }, { "Sandstone", 912 }, { "CorrodedMetal", 1040 },
	{ "DiamondPlate", 1056 }, { "Foil", 1072 }, { "Metal", 1088 }, { "Grass", 1280 }, { "LeafyGrass", 1284 },
	{ "Sand", 1296 }, { "Fabric", 1312 }, { "Snow", 1328 }, { "Mud", 1344 }, { "Ground", 1360 }, { "Asphalt", 1376 },
	{ "Salt", 1392 }, { "Ice", 1536 }, { "Glacier", 1552 }, { "Glass", 1568 }, { "ForceField", 1584 }, { "Air", 1792 },
	{ "Water", 2048 }, { "Cardboard", 2304 }, { "Carpet", 2305 }, { "CeramicTiles", 2306 }, { "ClayRoofTiles", 2307 },
	{ "RoofShingles", 2308 }, { "Leather", 2309 }, { "Plaster", 2310 }, { "Rubber", 2311 }))
define("PartType", seq("Ball", "Block", "Cylinder", "Wedge", "CornerWedge"))
define("SurfaceType", seq("Smooth", "Glue", "Weld", "Studs", "Inlet", "Universal", "Hinge", "Motor", "SteppingMotor", { "SmoothNoOutlines", 10 }))
define("NormalId", seq("Right", "Top", "Back", "Left", "Bottom", "Front"))
define("Axis", seq("X", "Y", "Z"))
define("FormFactor", seq("Symmetric", "Brick", "Plate", "Custom"))
define("HumanoidStateType", seq({ "FallingDown", 0 }, { "Ragdoll", 1 }, { "GettingUp", 2 }, { "Jumping", 3 },
	{ "Swimming", 4 }, { "Freefall", 5 }, { "Flying", 6 }, { "Landed", 7 }, { "Running", 8 },
	{ "RunningNoPhysics", 10 }, { "StrafingNoPhysics", 11 }, { "Climbing", 12 }, { "Seated", 13 },
	{ "PlatformStanding", 14 }, { "Dead", 15 }, { "Physics", 16 }, { "None", 18 }))
define("HumanoidRigType", seq("R6", "R15"))
define("HumanoidDisplayDistanceType", seq("Viewer", "Subject", "None"))
define("HumanoidHealthDisplayType", seq("DisplayWhenDamaged", "AlwaysOn", "AlwaysOff"))
define("HumanoidCollisionType", seq("OuterBox", "InnerBox"))
define("BodyPart", seq("Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg"))
define("Limb", seq("Head", "Torso", "LeftArm", "RightArm", "LeftLeg", "RightLeg", "Unknown"))
define("EasingStyle", seq("Linear", "Sine", "Back", "Quad", "Quart", "Quint", "Bounce", "Elastic", "Exponential", "Circular", "Cubic"))
define("EasingDirection", seq("In", "Out", "InOut"))
define("PlaybackState", seq("Begin", "Delayed", "Playing", "Paused", "Completed", "Cancelled"))
define("RaycastFilterType", seq({ "Blacklist", 0 }, { "Exclude", 0, "Blacklist" }, { "Whitelist", 1 }, { "Include", 1, "Whitelist" }))
define("CameraType", seq("Fixed", "Attach", "Watch", "Track", "Follow", "Custom", "Scriptable", "Orbital"))
define("CameraMode", seq("Classic", "LockFirstPerson"))
define("FieldOfViewMode", seq("Vertical", "Diagonal", "MaxAxis"))
define("ActuatorRelativeTo", seq("Attachment0", "Attachment1", "World"))
define("ActuatorType", seq("None", "Motor", "Servo"))
define("VelocityConstraintMode", seq("Line", "Plane", "Vector"))
define("ForceLimitMode", seq("Magnitude", "PerAxis"))
define("PositionAlignmentMode", seq("OneAttachment", "TwoAttachment"))
define("OrientationAlignmentMode", seq("OneAttachment", "TwoAttachment"))
define("AlignType", seq("Parallel", "Perpendicular", "PrimaryAxisParallel", "PrimaryAxisPerpendicular", "PrimaryAxisLookAt", "AllAxes"))
define("RenderPriority", seq({ "First", 0 }, { "Input", 100 }, { "Camera", 200 }, { "Character", 300 }, { "Last", 2000 }))
define("RotationType", seq("MovementRelative", "CameraRelative"))
define("RunContext", seq("Legacy", "Server", "Client", "Plugin"))
define("AnimationPriority", seq({ "Idle", 0 }, { "Movement", 1 }, { "Action", 2 }, { "Action2", 3 }, { "Action3", 4 }, { "Action4", 5 }, { "Core", 1000 }))
define("CoreGuiType", seq("PlayerList", "Health", "Backpack", "Chat", "All", "EmotesMenu", "SelfView", "Captures"))
define("Font", seq("Legacy", "Arial", "ArialBold", "SourceSans", "SourceSansBold", "SourceSansSemibold", "SourceSansLight",
	"SourceSansItalic", "Bodoni", "Garamond", "Cartoon", "Code", "Highway", "SciFi", "Arcade", "Fantasy", "Antique",
	"Gotham", "GothamMedium", "GothamBold", "GothamBlack", "AmaticSC", "Bangers", "Creepster", "DenkOne", "Fondamento",
	"FredokaOne", "GrenzeGotisch", "IndieFlower", "JosefinSans", "Jura", "Kalam", "LuckiestGuy", "Merriweather",
	"Michroma", "Nunito", "Oswald", "PatrickHand", "PermanentMarker", "Roboto", "RobotoCondensed", "RobotoMono",
	"Sarpanch", "SpecialElite", "TitilliumWeb", "Ubuntu", "BuilderSans", "BuilderSansMedium", "BuilderSansBold",
	"BuilderSansExtraBold", "Arimo", "ArimoBold", "Unknown"))
define("FontWeight", seq({ "Thin", 100 }, { "ExtraLight", 200 }, { "Light", 300 }, { "Regular", 400 }, { "Medium", 500 },
	{ "SemiBold", 600 }, { "Bold", 700 }, { "ExtraBold", 800 }, { "Heavy", 900 }))
define("FontStyle", seq("Normal", "Italic"))
define("TextXAlignment", seq({ "Left", 0 }, { "Right", 1 }, { "Center", 2 }))
define("TextYAlignment", seq({ "Top", 0 }, { "Center", 1 }, { "Bottom", 2 }))
define("TextTruncate", seq("None", "AtEnd", "SplitWord"))
define("ZIndexBehavior", seq("Global", "Sibling"))
define("SizeConstraint", seq("RelativeXY", "RelativeXX", "RelativeYY"))
define("AutomaticSize", seq("None", "X", "Y", "XY"))
define("FillDirection", seq("Horizontal", "Vertical"))
define("HorizontalAlignment", seq("Center", "Left", "Right"))
define("VerticalAlignment", seq("Center", "Top", "Bottom"))
define("SortOrder", seq({ "Name", 0 }, { "Custom", 1 }, { "LayoutOrder", 2 }))
define("ScaleType", seq("Stretch", "Slice", "Tile", "Fit", "Crop"))
define("ResamplerMode", seq("Default", "Pixelated"))
define("BorderMode", seq("Outline", "Middle", "Inset"))
define("ApplyStrokeMode", seq("Contextual", "Border"))
define("LineJoinMode", seq("Round", "Bevel", "Miter"))
define("AspectType", seq("FitWithinMaxSize", "ScaleWithParentSize"))
define("DominantAxis", seq("Width", "Height"))
define("ScrollingDirection", seq({ "X", 1 }, { "Y", 2 }, { "XY", 4 }))
define("ScreenInsets", seq("None", "DeviceSafeInsets", "CoreUISafeInsets", "TopbarSafeInsets"))
define("SelectionBehavior", seq("Escape", "Stop"))
define("ButtonStyle", seq("Custom", "RobloxButtonDefault", "RobloxButton", "RobloxRoundButton", "RobloxRoundDefaultButton", "RobloxRoundDropdownButton"))
define("FrameStyle", seq("Custom", "ChatBlue", "RobloxSquare", "RobloxRound", "ChatGreen", "ChatRed", "DropShadow"))
define("ThumbnailType", seq("HeadShot", "AvatarBust", "AvatarThumbnail"))
define("ThumbnailSize", seq("Size48x48", "Size180x180", "Size420x420", "Size60x60", "Size100x100", "Size150x150", "Size352x352"))
define("MeshType", seq("Head", "Torso", "Wedge", "Prism", "Pyramid", "ParallelRamp", "RightAngleRamp", "CornerWedge", "Brick", "FileMesh", "Sphere", "Cylinder"))
define("RenderFidelity", seq("Automatic", "Precise", "Performance"))
define("CollisionFidelity", seq("Default", "Hull", "Box", "PreciseConvexDecomposition"))
define("HighlightDepthMode", seq("AlwaysOnTop", "Occluded"))
define("Technology", seq("Legacy", "Voxel", "Compatibility", "ShadowMap", "Future", "Unified"))
define("ExplosionType", seq("NoCraters", "Craters"))
define("ParticleOrientation", seq("FacingCamera", "FacingCameraWorldUp", "VelocityParallel", "VelocityPerpendicular"))
define("ProximityPromptStyle", seq("Default", "Custom"))
define("ProximityPromptExclusivity", seq("OnePerButton", "OneGlobally", "AlwaysShow"))
define("ProximityPromptInputType", seq("Keyboard", "Gamepad", "Touch"))
define("PathStatus", seq({ "Success", 0 }, { "ClosestNoPath", 1 }, { "ClosestOutOfRange", 2 }, { "FailStartNotEmpty", 3 }, { "FailFinishNotEmpty", 4 }, { "NoPath", 5 }))
define("PathWaypointAction", seq("Walk", "Jump", "Custom"))
define("DevComputerMovementMode", seq("UserChoice", "KeyboardMouse", "ClickToMove", "Scriptable"))
define("DevTouchMovementMode", seq("UserChoice", "Thumbstick", "DPad", "Thumbpad", "ClickToMove", "Scriptable", "DynamicThumbstick"))
define("DevCameraOcclusionMode", seq("Zoom", "Invisicam"))
define("DevComputerCameraMovementMode", seq("UserChoice", "Classic", "Follow", "Orbital", "CameraToggle"))
define("SavedQualitySetting", seq("Automatic", "QualityLevel1", "QualityLevel2", "QualityLevel3", "QualityLevel4", "QualityLevel5", "QualityLevel6", "QualityLevel7", "QualityLevel8", "QualityLevel9", "QualityLevel10"))
define("SoundType", seq("NoSound", "Boing", "Bomb", "Break", "Click", "Clock", "Slingshot", "Page", "Ping", "Snap", "Splat", "Step", "StepOn", "Swoosh", "Victory"))
define("RollOffMode", seq("Inverse", "Linear", "InverseTapered", "LinearSquare"))
define("KeyInterpolationMode", seq("Constant", "Linear", "Cubic"))
define("InfoType", seq("Asset", "Product", "GamePass", "Subscription", "Bundle"))
define("MembershipType", seq({ "None", 0 }, { "BuildersClub", 1 }, { "TurboBuildersClub", 2 }, { "OutrageousBuildersClub", 3 }, { "Premium", 4 }))
define("ProductPurchaseDecision", seq("NotProcessedYet", "PurchaseGranted"))
define("ChatColor", seq("Blue", "Green", "Red", "White"))
define("Platform", seq("Windows", "OSX", "IOS", "Android", "XBoxOne", "PS4", "PS3", "XBox360", "WiiU", "NX", "Ouya", "AndroidTV", "Chromecast", "Linux", "SteamOS", "WebOS", "DOS", "BeOS", "UWP", "PS5", "MetaOS", "None"))
define("CreatorType", seq("User", "Group"))
define("AccessoryType", seq("Unknown", "Hat", "Hair", "Face", "Neck", "Shoulder", "Front", "Back", "Waist"))
define("EasingFunction", seq("In", "Out", "InOut", "OutIn"))
define("MessageType", seq("MessageOutput", "MessageInfo", "MessageWarning", "MessageError"))
define("HttpContentType", seq("ApplicationJson", "ApplicationXml", "ApplicationUrlEncoded", "TextPlain", "TextXml"))
define("SortDirection", seq("Ascending", "Descending"))
define("TeleportResult", seq("Success", "Failure", "GameNotFound", "GameEnded", "GameFull", "Unauthorized", "Flooded", "IsTeleporting"))
define("ConnectionState", seq("Connected", "Disconnected"))
define("AnimationClipFromVideoStatus", seq("Initializing"))
define("ModelStreamingMode", seq("Default", "Atomic", "Persistent", "PersistentPerPlayer", "Nonatomic"))
define("StreamingPauseMode", seq("Default", "Disabled", "ClientPhysicsPause"))
define("SpecialKey", seq("Insert", "Home", "End", "PageUp", "PageDown", "ChatHotkey"))
define("RotationOrder", seq("XYZ", "XZY", "YZX", "YXZ", "ZXY", "ZYX"))
define("DebrisPhysicsType", seq("Default"))
define("AnimationPriorityLevel", seq("Default"))
define("PoseEasingStyle", seq("Linear", "Constant", "Elastic", "Cubic", "Bounce", "CubicV2"))
define("PoseEasingDirection", seq("In", "Out", "InOut"))
define("Style", seq("AlternatingSupports", "BridgeStyleSupports", "NoSupports"))
define("TriStateBoolean", seq("Unknown", "True", "False"))
define("NameOcclusion", seq("NoOcclusion", "EnemyOcclusion", "OccludeAll"))
define("SafeAreaCompatibility", seq("None", "FullscreenExtension"))

local ROOT = {}
TYPES[ROOT] = "Enums"
ROOT.__index = function(_, k)
	local e = ENUMS[k]
	if e then return e end
	if k == "GetEnums" then return function() local out = {} for _, x in ENUMS do table.insert(out, x) end return out end end
	error(tostring(k) .. " is not a valid member of \"Enum\"", 2)
end
ROOT.__newindex = function() error("Enum is read-only", 2) end
ROOT.__tostring = function() return "Enum" end
Enum = setmetatable({}, ROOT)
EXPORT.Enum = Enum

function is_enum(v) return getmetatable(v) == ITEM end

-- Coerce strings and numbers to EnumItems for typed properties (as Roblox does).
function coerce_enum(enum_name, v)
	local e = ENUMS[enum_name]
	if getmetatable(v) == ITEM then
		if rawget(v, "EnumType") ~= e then return nil end
		return v
	end
	if type(v) == "string" then return e._items[v] end
	if type(v) == "number" then return e._values[v] end
	return nil
end
