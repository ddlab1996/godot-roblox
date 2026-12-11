--!nocheck
-- The Instance class system. Each Instance is a userdata proxy; its state
-- lives in DATA[proxy]. Classes inherit props/methods/events live via __index.

DATA = setmetatable({}, { __mode = "k" })
CLASSES = {}
local DATA = DATA

local base_typeof = EXPORT.typeof
EXPORT.typeof = function(v)
	if type(v) == "userdata" and DATA[v] then return "Instance" end
	return base_typeof(v)
end
rbx_typeof = EXPORT.typeof

function is_instance(v)
	return type(v) == "userdata" and DATA[v] ~= nil
end

-------------------------------------------------------------------- classes

function defclass(name, super_name, def)
	local super = super_name and CLASSES[super_name]
	if super_name and not super then error("unknown superclass " .. super_name) end
	local cls = {
		name = name,
		super = super,
		props = setmetatable(def.props or {}, { __index = super and super.props }),
		methods = setmetatable(def.methods or {}, { __index = super and super.methods }),
		events = setmetatable({}, { __index = super and super.events }),
		callbacks = setmetatable({}, { __index = super and super.callbacks }),
		creatable = def.creatable ~= false and not def.service and not def.abstract,
		service = def.service,
		init = def.init,
		ancestry = def.ancestry,
		destroyed = def.destroyed,
		loose = def.loose or (super and super.loose),
		value_prop = def.value_prop or (super and super.value_prop),
		own_props = def.props or {},
	}
	for _, e in def.events or {} do
		if type(e) == "string" then cls.events[e] = true else cls.events[e[1]] = e[2] end
	end
	for _, c in def.callbacks or {} do cls.callbacks[c] = true end
	for pname, spec in cls.own_props do
		if type(spec) ~= "table" then cls.own_props[pname] = { default = spec } end
	end
	-- Roblox still accepts the camelCase spelling of most legacy members.
	for mname, fn in def.methods or {} do
		local lower = mname:sub(1, 1):lower() .. mname:sub(2)
		if rawget(cls.methods, lower) == nil then rawset(cls.methods, lower, fn) end
	end
	CLASSES[name] = cls
	return cls
end

local function chain(cls)
	local out = {}
	while cls do
		table.insert(out, 1, cls)
		cls = cls.super
	end
	return out
end

function class_is_a(cls, name)
	while cls do
		if cls.name == name then return true end
		cls = cls.super
	end
	return false
end

local proplist_cache = {}
function proplist_reset() table.clear(proplist_cache) end
function proplist(cls)
	local cached = proplist_cache[cls]
	if cached then return cached end
	local list, seen = {}, {}
	for _, c in chain(cls) do
		for pname, spec in c.own_props do
			if not seen[pname] then
				seen[pname] = true
				table.insert(list, { pname, spec })
			end
		end
	end
	proplist_cache[cls] = list
	return list
end

-------------------------------------------------------------------- type checks

local function expected(prop, want, v)
	error(string.format("Unable to assign property %s. %s expected, got %s", prop, want, rbx_typeof(v)), 4)
end

local META_BY_TYPE -- filled lazily (datatype metatables exist by now)
local function coerce(prop, t, v)
	if t == nil or t == "any" then return v end
	if t == "number" then
		local n = tonumber(v)
		if n == nil then expected(prop, "number", v) end
		return n
	elseif t == "int" then
		local n = tonumber(v)
		if n == nil then expected(prop, "int", v) end
		return if n >= 0 then math.floor(n) else math.ceil(n)
	elseif t == "string" then
		if type(v) == "number" then return tostring(v) end
		if type(v) ~= "string" then expected(prop, "string", v) end
		return v
	elseif t == "bool" then
		if type(v) ~= "boolean" then expected(prop, "bool", v) end
		return v
	elseif t == "Vector3" then
		if type(v) ~= "vector" then expected(prop, "Vector3", v) end
		return v
	elseif t == "Instance" then
		if v ~= nil and not is_instance(v) then expected(prop, "Instance", v) end
		return v
	elseif t == "function" then
		if v ~= nil and type(v) ~= "function" then expected(prop, "function", v) end
		return v
	elseif t:sub(1, 5) == "Enum:" then
		local item = coerce_enum(t:sub(6), v)
		if item == nil then error(string.format("Unable to assign property %s. Invalid value for enum %s", prop, t:sub(6)), 4) end
		return item
	elseif t == "PhysicalProperties?" then
		if v == nil then return nil end
		t = "PhysicalProperties"
	end
	if rbx_typeof(v) ~= t then expected(prop, t, v) end
	return v
end

-------------------------------------------------------------------- signals

function signal_of(self, d, name)
	local s = d.signals[name]
	if s then return s end
	local spec = d.cls.events[name]
	local hook
	if type(spec) == "function" then hook = function(count) spec(self, d, count) end end
	s = new_signal(name, hook)
	d.signals[name] = s
	return s
end

local function fire(d, name, ...)
	local s = d.signals[name]
	if s then s:Fire(...) end
end
fire_event = fire

function prop_signal(self, d, prop)
	d.psignals = d.psignals or {}
	local s = d.psignals[prop]
	if not s then
		s = new_signal(prop)
		d.psignals[prop] = s
	end
	return s
end

function notify_changed(self, d, prop)
	if d.cls.value_prop == prop then
		fire(d, "Changed", d.p[prop])
	else
		fire(d, "Changed", prop)
	end
	local ps = d.psignals and d.psignals[prop]
	if ps then ps:Fire() end
end

-------------------------------------------------------------------- proxies

local INSTANCE_MT_FIELDS = {}

local function full_name(self)
	local parts = {}
	local cur = self
	while cur do
		local d = DATA[cur]
		if d.cls.name == "DataModel" then break end
		table.insert(parts, 1, d.p.Name)
		cur = d.parent
	end
	return table.concat(parts, ".")
end

local function find_child(d, name)
	for _, c in d.children do
		if DATA[c].p.Name == name then return c end
	end
	return nil
end
find_child_named = find_child

local function index(self, k)
	local d = DATA[self]
	local cls = d.cls
	local spec = cls.props[k]
	if spec then
		if spec.get then return spec.get(self, d) end
		return d.p[k]
	end
	local m = cls.methods[k]
	if m then return m end
	if cls.events[k] then return signal_of(self, d, k) end
	if cls.callbacks[k] then
		error(k .. " is a callback member of " .. cls.name .. "; you can only set the callback value, get is not available", 2)
	end
	local child = find_child(d, k)
	if child then return child end
	if cls.loose then return d.p[k] end
	error(string.format("%s is not a valid member of %s \"%s\"", tostring(k), cls.name, full_name(self)), 2)
end

function set_prop(self, d, k, v, internal)
	local spec = d.cls.props[k]
	if not spec then
		if d.cls.callbacks[k] then
			d.callbacks = d.callbacks or {}
			d.callbacks[k] = coerce(k, "function", v)
			return
		end
		if d.cls.loose then
			d.p[k] = v
			return
		end
		error(string.format("%s is not a valid member of %s \"%s\"", tostring(k), d.cls.name, full_name(self)), 3)
	end
	if spec.readonly and not internal then
		error(string.format("Unable to assign property %s. Property is read only", k), 3)
	end
	v = coerce(k, spec.type, v)
	if spec.set then
		spec.set(self, d, v)
		return
	end
	local old = d.p[k]
	if old == v then return end
	d.p[k] = v
	if spec.changed then spec.changed(self, d, v, old) end
	notify_changed(self, d, k)
end

local function newindex(self, k, v)
	set_prop(self, DATA[self], k, v)
end

local function tostring_inst(self)
	return DATA[self].p.Name
end

function new_instance(class_name)
	local cls = CLASSES[class_name]
	local proxy = newproxy(true)
	local mt = getmetatable(proxy)
	mt.__index = index
	mt.__newindex = newindex
	mt.__tostring = tostring_inst
	mt.__metatable = "The metatable is locked"
	local d = { cls = cls, p = {}, children = {}, signals = {}, attrs = {}, tags = {}, parent = nil }
	DATA[proxy] = d
	for _, entry in proplist(cls) do
		local pname, spec = entry[1], entry[2]
		if not spec.get or spec.default ~= nil then
			local def = spec.default
			if type(def) == "function" and spec.type ~= "function" then def = def(proxy, d) end
			if not spec.get then d.p[pname] = def end
		end
	end
	d.p.Name = class_name
	for _, c in chain(cls) do
		if c.init then c.init(proxy, d) end
	end
	return proxy
end

-------------------------------------------------------------------- hierarchy

local function each_descendant(inst, fn)
	for _, c in table.clone(DATA[inst].children) do
		fn(c)
		each_descendant(c, fn)
	end
end
for_each_descendant = each_descendant

local function run_ancestry_hooks(inst)
	local d = DATA[inst]
	local parent = d.parent
	local pd = parent and DATA[parent]
	d.in_game = pd ~= nil and (pd.cls.name == "DataModel" or pd.in_game == true)
	d.in_world = pd ~= nil and (pd.cls.name == "Workspace" or pd.in_world == true)
	for _, c in chain(d.cls) do
		if c.ancestry then c.ancestry(inst, d) end
	end
	for _, child in d.children do run_ancestry_hooks(child) end
end
refresh_ancestry = run_ancestry_hooks

local function is_ancestor(a, b)
	-- true when a is an ancestor of b
	local cur = DATA[b].parent
	while cur do
		if cur == a then return true end
		cur = DATA[cur].parent
	end
	return false
end

local function fire_up(start, name, arg)
	local cur = start
	while cur do
		fire(DATA[cur], name, arg)
		cur = DATA[cur].parent
	end
end

function set_parent(self, d, new_parent)
	if new_parent ~= nil and not is_instance(new_parent) then expected("Parent", "Instance", new_parent) end
	local old = d.parent
	if old == new_parent then return end
	if d.locked then
		error(string.format("The Parent property of %s is locked, current parent: NULL, new parent %s", d.p.Name,
			new_parent and DATA[new_parent].p.Name or "NULL"), 3)
	end
	if new_parent == self or (new_parent and is_ancestor(self, new_parent)) then
		error(string.format("Attempt to set parent of %s to %s would result in circular reference", full_name(self), full_name(new_parent)), 3)
	end
	if old then
		local od = DATA[old]
		fire_up(old, "DescendantRemoving", self)
		each_descendant(self, function(x) fire_up(old, "DescendantRemoving", x) end)
		local idx = table.find(od.children, self)
		if idx then table.remove(od.children, idx) end
		fire(od, "ChildRemoved", self)
	end
	d.parent = new_parent
	if new_parent then
		table.insert(DATA[new_parent].children, self)
	end
	run_ancestry_hooks(self)
	fire(d, "AncestryChanged", self, new_parent)
	each_descendant(self, function(x) fire(DATA[x], "AncestryChanged", self, new_parent) end)
	notify_changed(self, d, "Parent")
	if new_parent then
		fire(DATA[new_parent], "ChildAdded", self)
		fire_up(new_parent, "DescendantAdded", self)
		each_descendant(self, function(x) fire_up(new_parent, "DescendantAdded", x) end)
	end
end

local function destroy(self)
	local d = DATA[self]
	if d.destroyed then return end
	fire(d, "Destroying")
	d.destroyed = true
	for _, child in table.clone(d.children) do destroy(child) end
	if d.parent then set_parent(self, d, nil) end
	d.locked = true
	for _, c in chain(d.cls) do
		if c.destroyed then c.destroyed(self, d) end
	end
	for _, s in d.signals do s:DisconnectAll() end
	if d.psignals then for _, s in d.psignals do s:DisconnectAll() end end
	if d.attr_signals then for _, s in d.attr_signals do s:DisconnectAll() end end
	d.signals = {}
end
destroy_instance = destroy

-------------------------------------------------------------------- clone

local function clone_tree(src, map)
	local sd = DATA[src]
	if not sd.p.Archivable then return nil end
	local copy = new_instance(sd.cls.name)
	local cd = DATA[copy]
	map[src] = copy
	for _, entry in proplist(sd.cls) do
		local pname, spec = entry[1], entry[2]
		if pname ~= "Parent" and not spec.readonly and spec.clone ~= false then
			local v
			if spec.get then v = spec.get(src, sd) else v = sd.p[pname] end
			if spec.set then spec.set(copy, cd, v) else cd.p[pname] = v end
		end
	end
	if sd.callbacks then cd.callbacks = table.clone(sd.callbacks) end
	for k, v in sd.attrs do cd.attrs[k] = v end
	for k in sd.tags do cd.tags[k] = true end
	if sd.cls.clone then sd.cls.clone(src, copy, sd, cd) end
	for _, c in sd.children do
		local cc = clone_tree(c, map)
		if cc then set_parent(cc, DATA[cc], copy) end
	end
	return copy
end

local function clone(self)
	local map = {}
	local copy = clone_tree(self, map)
	if not copy then return nil end
	-- References inside the cloned tree point at the clones, as on Roblox.
	for old, new in map do
		local nd = DATA[new]
		for _, entry in proplist(nd.cls) do
			local pname, spec = entry[1], entry[2]
			if spec.type == "Instance" and pname ~= "Parent" then
				local v = if spec.get then spec.get(new, nd) else nd.p[pname]
				if v and map[v] then
					if spec.set then spec.set(new, nd, map[v]) else nd.p[pname] = map[v] end
				end
			end
		end
	end
	for _, new in map do
		local nd = DATA[new]
		if nd.cls.after_clone then nd.cls.after_clone(new, nd) end
	end
	return copy
end
clone_instance = clone

-------------------------------------------------------------------- Instance

local ATTRIBUTE_TYPES = {
	string = true, boolean = true, number = true, Vector3 = true, Vector2 = true, CFrame = true, Color3 = true,
	BrickColor = true, UDim = true, UDim2 = true, NumberRange = true, NumberSequence = true, ColorSequence = true,
	Rect = true, Font = true, EnumItem = true,
}

local function check_class_arg(name, fname)
	if type(name) ~= "string" then arg_error(1, fname, "string", name) end
end

defclass("Instance", nil, {
	abstract = true,
	props = {
		Name = { default = "Instance", type = "string" },
		Archivable = { default = true, type = "bool" },
		ClassName = { readonly = true, get = function(_, d) return d.cls.name end },
		className = { readonly = true, get = function(_, d) return d.cls.name end },
		Parent = { type = "Instance", get = function(_, d) return d.parent end, set = set_parent },
		RobloxLocked = { default = false, type = "bool", clone = false },
		SourceAssetId = { default = -1, type = "number" },
		UniqueId = { readonly = true, get = function(self) return tostring(self) end },
	},
	events = { "ChildAdded", "ChildRemoved", "DescendantAdded", "DescendantRemoving", "AncestryChanged", "Changed",
		"Destroying", "AttributeChanged", "StyledPropertiesChanged" },
	methods = {
		Destroy = function(self) destroy(self) end,
		Remove = function(self)
			local d = DATA[self]
			set_parent(self, d, nil)
		end,
		ClearAllChildren = function(self)
			for _, c in table.clone(DATA[self].children) do destroy(c) end
		end,
		Clone = function(self) return clone(self) end,
		GetChildren = function(self) return table.clone(DATA[self].children) end,
		GetDescendants = function(self)
			local out = {}
			each_descendant(self, function(x) table.insert(out, x) end)
			return out
		end,
		FindFirstChild = function(self, name, recursive)
			if name == nil then arg_error(1, "FindFirstChild", "string", name) end
			name = tostring(name)
			local d = DATA[self]
			local c = find_child(d, name)
			if c or not recursive then return c end
			for _, child in d.children do
				local found = DATA[child].cls.methods.FindFirstChild(child, name, true)
				if found then return found end
			end
			return nil
		end,
		FindFirstChildOfClass = function(self, cn)
			check_class_arg(cn, "FindFirstChildOfClass")
			for _, c in DATA[self].children do
				if DATA[c].cls.name == cn then return c end
			end
			return nil
		end,
		FindFirstChildWhichIsA = function(self, cn, recursive)
			check_class_arg(cn, "FindFirstChildWhichIsA")
			for _, c in DATA[self].children do
				if class_is_a(DATA[c].cls, cn) then return c end
			end
			if recursive then
				for _, c in DATA[self].children do
					local found = DATA[c].cls.methods.FindFirstChildWhichIsA(c, cn, true)
					if found then return found end
				end
			end
			return nil
		end,
		FindFirstAncestor = function(self, name)
			local cur = DATA[self].parent
			while cur do
				if DATA[cur].p.Name == name then return cur end
				cur = DATA[cur].parent
			end
			return nil
		end,
		FindFirstAncestorOfClass = function(self, cn)
			local cur = DATA[self].parent
			while cur do
				if DATA[cur].cls.name == cn then return cur end
				cur = DATA[cur].parent
			end
			return nil
		end,
		FindFirstAncestorWhichIsA = function(self, cn)
			local cur = DATA[self].parent
			while cur do
				if class_is_a(DATA[cur].cls, cn) then return cur end
				cur = DATA[cur].parent
			end
			return nil
		end,
		FindFirstDescendant = function(self, name)
			local found
			each_descendant(self, function(x)
				if not found and DATA[x].p.Name == name then found = x end
			end)
			return found
		end,
		IsA = function(self, cn) return class_is_a(DATA[self].cls, cn) end,
		IsDescendantOf = function(self, other)
			if other == nil then return false end
			return is_ancestor(other, self)
		end,
		IsAncestorOf = function(self, other)
			if other == nil then return false end
			return is_ancestor(self, other)
		end,
		GetFullName = function(self) return full_name(self) end,
		WaitForChild = function(self, name, timeout)
			local d = DATA[self]
			local start = now()
			local warned = false
			while true do
				local c = find_child(d, name)
				if c then return c end
				if timeout and now() - start >= timeout then return nil end
				if not timeout and not warned and now() - start >= 5 then
					warned = true
					EXPORT.warn(string.format("Infinite yield possible on '%s:WaitForChild(\"%s\")'", full_name(self), tostring(name)))
				end
				if not coroutine.isyieldable() then return nil end
				task.wait()
			end
		end,
		GetAttribute = function(self, name) return DATA[self].attrs[name] end,
		GetAttributes = function(self) return table.clone(DATA[self].attrs) end,
		SetAttribute = function(self, name, value)
			local d = DATA[self]
			if type(name) ~= "string" then arg_error(1, "SetAttribute", "string", name) end
			if value ~= nil and not ATTRIBUTE_TYPES[rbx_typeof(value)] then
				error("SetAttribute: " .. rbx_typeof(value) .. " is not a supported attribute type", 2)
			end
			if d.attrs[name] == value then return end
			d.attrs[name] = value
			fire(d, "AttributeChanged", name)
			local s = d.attr_signals and d.attr_signals[name]
			if s then s:Fire() end
		end,
		GetAttributeChangedSignal = function(self, name)
			local d = DATA[self]
			d.attr_signals = d.attr_signals or {}
			d.attr_signals[name] = d.attr_signals[name] or new_signal(name)
			return d.attr_signals[name]
		end,
		GetPropertyChangedSignal = function(self, prop)
			local d = DATA[self]
			if not d.cls.props[prop] and not d.cls.loose then
				error(tostring(prop) .. " is not a valid property name.", 2)
			end
			return prop_signal(self, d, prop)
		end,
		AddTag = function(self, tag) tag_add(self, tag) end,
		RemoveTag = function(self, tag) tag_remove(self, tag) end,
		HasTag = function(self, tag) return DATA[self].tags[tag] == true end,
		GetTags = function(self)
			local out = {}
			for t in DATA[self].tags do table.insert(out, t) end
			return out
		end,
		GetDebugId = function(self) return tostring(self) end,
		GetActor = function() return nil end,
		IsPropertyModified = function() return false end,
		ResetPropertyToDefault = function() end,
		GetStyled = function(self, prop) return self[prop] end,
	},
})
CLASSES.Instance.methods.children = CLASSES.Instance.methods.GetChildren
CLASSES.Instance.methods.FindFirstChildOfClass = CLASSES.Instance.methods.FindFirstChildOfClass

EXPORT.Instance = {
	new = function(class_name, parent)
		if type(class_name) ~= "string" then arg_error(1, "Instance.new", "string", class_name) end
		local cls = CLASSES[class_name]
		if not cls then error("Unable to create an Instance of type \"" .. class_name .. "\"", 2) end
		if not cls.creatable then error("Unable to create an Instance of type \"" .. class_name .. "\"", 2) end
		local inst = new_instance(class_name)
		if parent ~= nil then inst.Parent = parent end
		return inst
	end,
	fromExisting = function(inst)
		local copy = clone(inst)
		if copy then copy:ClearAllChildren() end
		return copy
	end,
}

-- Generic containers.
defclass("Folder", "Instance", {})
defclass("Configuration", "Instance", {})
defclass("Actor", "Instance", {})
defclass("PackageLink", "Instance", { props = { PackageId = { default = "", type = "string" } } })
