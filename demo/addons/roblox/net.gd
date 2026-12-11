extends Node
## LAN networking for a RobloxRuntime child named "Runtime" (set its autostart to false).
## Command line (after "--"):
##   --host[=PORT]          host a game (also plays as player 1)
##   --join=IP[:PORT]       join a host
##   --name=NAME            player name
## Nothing given: offline, exactly as before.
## Reliable messages use channel 0, unreliable (UnreliableRemoteEvent) channel 1.

const DEFAULT_PORT := 24680

var rt: Node
var peer: ENetMultiplayerPeer
var mode := "offline"


func _ready() -> void:
	rt = get_node("Runtime")
	var host_port := -1
	var join_addr := ""
	for a in OS.get_cmdline_user_args():
		if a == "--host":
			host_port = DEFAULT_PORT
		elif a.begins_with("--host="):
			host_port = int(a.substr(7))
		elif a.begins_with("--join="):
			join_addr = a.substr(7)
		elif a.begins_with("--name="):
			rt.net_name = a.substr(7)
	if host_port > 0:
		peer = ENetMultiplayerPeer.new()
		var err := peer.create_server(host_port, 16, 2)
		if err != OK:
			push_error("NET: cannot host on port %d (error %d); playing offline" % [host_port, err])
			peer = null
			rt.start()
			return
		peer.peer_disconnected.connect(func(id: int) -> void: rt.net_deliver(id, "{\"t\":\"leave\"}"))
		mode = "host"
		rt.net_mode = "host"
		rt.net_local_id = 1
		print("NET host listening on port %d" % host_port)
		rt.start()
	elif join_addr != "":
		var ip := join_addr
		var port := DEFAULT_PORT
		if ":" in join_addr:
			ip = join_addr.get_slice(":", 0)
			port = int(join_addr.get_slice(":", 1))
		peer = ENetMultiplayerPeer.new()
		var err := peer.create_client(ip, port, 2)
		if err != OK:
			push_error("NET: cannot connect to %s:%d (error %d)" % [ip, port, err])
			peer = null
			return
		mode = "connecting"
		print("NET connecting to %s:%d" % [ip, port])
	else:
		rt.start()


func _process(_dt: float) -> void:
	if peer == null:
		return
	peer.poll()
	var status := peer.get_connection_status()
	if mode == "connecting":
		if status == MultiplayerPeer.CONNECTION_CONNECTED:
			mode = "client"
			rt.net_mode = "client"
			rt.net_local_id = peer.get_unique_id()
			print("NET joined as player %d" % rt.net_local_id)
			rt.start()
		elif status == MultiplayerPeer.CONNECTION_DISCONNECTED:
			push_error("NET: connection failed")
			peer = null
		return
	if mode == "client" and status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		push_error("NET: lost connection to host")
		peer = null
		return
	while peer.get_available_packet_count() > 0:
		var from := peer.get_packet_peer()
		var pkt := peer.get_packet()
		rt.net_deliver(from, pkt.get_string_from_utf8())
	for item: Array in rt.net_take_outbound():
		var reliable: bool = item[2]
		peer.transfer_channel = 0 if reliable else 1
		peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED
		peer.set_target_peer(item[0])
		peer.put_packet((item[1] as String).to_utf8_buffer())
