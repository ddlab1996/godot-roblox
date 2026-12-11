--!nocheck
-- Loads the Roblox engine API, written in Luau, into a private environment.
-- Only the public Roblox globals are copied into _G; the host sandboxes _G
-- afterwards, so scripts cannot reach the runtime's internals.
local native = native
local ENV = setmetatable({}, { __index = _G })
ENV.ENV = ENV
ENV.EXPORT = {}

local MODULES = {
	"core", "datatypes", "enums", "instance", "parts", "movers",
	"humanoid", "services", "gui", "client", "assets", "loader", "net",
}
for _, name in MODULES do
	local path = "res://addons/roblox/runtime/" .. name .. ".luau"
	local source = native.fs_read(path)
	if not source then error("missing runtime module " .. path) end
	local fn, err = native.load(source, "=RobloxRuntime." .. name, ENV)
	if not fn then error(err) end
	fn()
end

for k, v in ENV.EXPORT do
	rawset(_G, k, v)
end
