--!nocheck
-- LAN networking. The transport (ENet) lives in addons/roblox/net.gd; this module turns
-- RemoteEvent traffic and player joins into messages for it.
--   offline: one process, server and client share the VM (the default, as before)
--   host:    runs server Scripts and its own client; remote players join as Player objects
--   client:  runs only LocalScripts; FireServer goes to the host (peer 1)
-- What is networked: RemoteEvent / UnreliableRemoteEvent and Players join/leave.
-- Not networked: Instance replication (both sides load the same place) and RemoteFunction.

local HOST_PEER = 1

-------------------------------------------------------------------- argument encoding
local function path_of(inst)
	local names = {}
	local cur = inst
	while cur and cur ~= game do
		table.insert(names, 1, DATA[cur].p.Name)
		cur = DATA[cur].parent
	end
	return names
end

local function resolve(names)
	local cur = game
	for _, n in names do
		cur = cur and find_child_named(DATA[cur], n)
		if not cur then return nil end
	end
	return cur
end

local enc
enc = function(v, depth)
	if depth > 32 then error("RemoteEvent argument nested too deeply", 0) end
	local t = typeof(v)
	if v == nil then return { ["$nil"] = true } end
	if t == "string" or t == "boolean" then return v end
	if t == "number" then
		if v ~= v then return { ["$num"] = "nan" } end
		if v == math.huge then return { ["$num"] = "inf" } end
		if v == -math.huge then return { ["$num"] = "-inf" } end
		return v
	end
	if t == "Instance" then
		local d = DATA[v]
		if d.cls.name == "Player" then return { ["$p"] = d.p.UserId } end
		return { ["$i"] = path_of(v) }
	end
	if t == "Vector3" then return { ["$v3"] = { v.X, v.Y, v.Z } } end
	if t == "Vector2" then return { ["$v2"] = { v.X, v.Y } } end
	if t == "Color3" then return { ["$c3"] = { v.R, v.G, v.B } } end
	if t == "CFrame" then return { ["$cf"] = { v:GetComponents() } } end
	if t == "table" then
		local pairs_out = {}
		for k, x in v do
			table.insert(pairs_out, { enc(k, depth + 1), enc(x, depth + 1) })
		end
		return { ["$t"] = pairs_out }
	end
	return { ["$nil"] = true } -- functions, threads, signals: not sendable (same as Roblox)
end

local dec
dec = function(v)
	if type(v) ~= "table" then return v end
	if v["$nil"] then return nil end
	if v["$num"] then return if v["$num"] == "nan" then 0 / 0 elseif v["$num"] == "inf" then math.huge else -math.huge end
	if v["$p"] then
		for _, p in PLAYERS_LIST do
			if DATA[p].p.UserId == v["$p"] then return p end
		end
		return nil
	end
	if v["$i"] then return resolve(v["$i"]) end
	if v["$v3"] then local a = v["$v3"] return Vector3.new(a[1], a[2], a[3]) end
	if v["$v2"] then local a = v["$v2"] return Vector2.new(a[1], a[2]) end
	if v["$c3"] then local a = v["$c3"] return Color3.new(a[1], a[2], a[3]) end
	if v["$cf"] then return CFrame.new(table.unpack(v["$cf"])) end
	if v["$t"] then
		local out = {}
		for _, kv in v["$t"] do
			local k = dec(kv[1])
			if k ~= nil then out[k] = dec(kv[2]) end
		end
		return out
	end
	return nil
end

local function pack(remote, ...)
	local n = select("#", ...)
	local args = {}
	for i = 1, n do
		args[i] = enc((select(i, ...)), 0)
	end
	return { r = path_of(remote), n = n, a = args }
end

local function unpack_args(msg)
	local out = {}
	for i = 1, msg.n or 0 do
		out[i] = dec(msg.a[i])
	end
	return out, msg.n or 0
end

local function reliable(remote)
	return DATA[remote].cls.name ~= "UnreliableRemoteEvent"
end

local function send(peer, msg, rel)
	native.net_send(peer, native.json_encode(msg), rel ~= false)
end

-------------------------------------------------------------------- hooks used by RemoteEvent
NET = {
	mode = native.net_mode(),
	peers = {}, -- host: peer id -> Player
}

-- client: FireServer goes over the wire. Returns true when handled.
function NET.fire_server(remote, ...)
	if NET.mode ~= "client" then return false end
	local msg = pack(remote, ...)
	msg.t = "fs"
	send(HOST_PEER, msg, reliable(remote))
	return true
end

-- host: FireClient to a remote player. Returns true when handled.
function NET.fire_client(remote, player, ...)
	local peer = DATA[player].net_peer
	if NET.mode ~= "host" or not peer then return false end
	local msg = pack(remote, ...)
	msg.t = "fc"
	send(peer, msg, reliable(remote))
	return true
end

-- host: FireAllClients also reaches every remote player.
function NET.fire_all(remote, ...)
	if NET.mode ~= "host" or next(NET.peers) == nil then return end
	local msg = pack(remote, ...)
	msg.t = "fc"
	local payload = native.json_encode(msg)
	local rel = reliable(remote)
	for peer in NET.peers do
		native.net_send(peer, payload, rel)
	end
end

-------------------------------------------------------------------- inbound
local function remote_join(peer, name)
	if NET.peers[peer] then return end
	local plr = new_instance("Player")
	local pd = DATA[plr]
	pd.net_peer = peer
	pd.p.UserId = peer
	pd.p.Name = if name and name ~= "" then name else "Player" .. peer
	pd.p.DisplayName = pd.p.Name
	NET.peers[peer] = plr
	table.insert(PLAYERS_LIST, plr)
	set_parent(plr, pd, PLAYERS)
	fire_event(DATA[PLAYERS], "PlayerAdded", plr)
end

local function remote_leave(peer)
	local plr = NET.peers[peer]
	if not plr then return end
	NET.peers[peer] = nil
	fire_event(DATA[PLAYERS], "PlayerRemoving", plr)
	local i = table.find(PLAYERS_LIST, plr)
	if i then table.remove(PLAYERS_LIST, i) end
	plr:Destroy()
end

function __net_in(peer, payload)
	local ok, msg = pcall(native.json_decode, payload)
	if not ok or type(msg) ~= "table" then return end
	local t = msg.t
	if NET.mode == "host" then
		if t == "join" then
			remote_join(peer, msg.name)
		elseif t == "leave" then
			remote_leave(peer)
		elseif t == "fs" then
			local plr = NET.peers[peer]
			local remote = resolve(msg.r or {})
			if plr and remote and class_is_a(DATA[remote].cls, "BaseRemoteEvent") then
				local args, n = unpack_args(msg)
				NET_FIRE(DATA[remote], "OnServerEvent", plr, table.unpack(args, 1, n))
			end
		end
	elseif NET.mode == "client" then
		if t == "fc" then
			local remote = resolve(msg.r or {})
			if remote and class_is_a(DATA[remote].cls, "BaseRemoteEvent") then
				local args, n = unpack_args(msg)
				NET_FIRE(DATA[remote], "OnClientEvent", table.unpack(args, 1, n))
			end
		end
	end
	flush_deferred()
end
EXPORT.__net_in = __net_in

-- client: identity from the transport, then announce ourselves to the host.
if NET.mode == "client" then
	local pd = DATA[LOCAL_PLAYER]
	local name = native.net_name()
	pd.p.UserId = native.net_local_id()
	pd.p.Name = if name ~= "" then name else "Player" .. pd.p.UserId
	pd.p.DisplayName = pd.p.Name
	send(HOST_PEER, { t = "join", name = pd.p.Name }, true)
elseif NET.mode == "host" then
	local name = native.net_name()
	if name ~= "" then
		DATA[LOCAL_PLAYER].p.Name = name
		DATA[LOCAL_PLAYER].p.DisplayName = name
	end
end
