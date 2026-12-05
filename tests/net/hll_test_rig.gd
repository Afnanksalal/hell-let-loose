class_name HllTestRig
extends Node
## One host and N clients in a single process on 127.0.0.1. Each side is its own subtree
## with its own SceneMultiplayer, so the same relative paths ("Net", "Session") line up.

const FIRST_PORT: int = 24600

static var _next_port: int = FIRST_PORT + randi() % 2000

var host_net: HllNet
var host_session: HllSession
var client_nets: Array[HllNet] = []
var client_sessions: Array[HllSession] = []
var port: int = 0


func build(client_count: int) -> void:
	_next_port += 1
	port = _next_port
	var side := _make_side("Host")
	host_net = side.get_node("Net")
	host_session = side.get_node("Session")
	host_net.bind_address = "127.0.0.1"
	host_net.local_name = "Hosty"
	for i in client_count:
		add_client("Client%d" % i)


func add_client(side_name: String) -> HllNet:
	var side := _make_side(side_name)
	var net: HllNet = side.get_node("Net")
	net.local_name = side_name
	client_nets.append(net)
	client_sessions.append(side.get_node("Session"))
	return net


func start_host() -> Error:
	return host_net.host(port)


func join_client(index: int) -> Error:
	return client_nets[index].join("127.0.0.1", port)


## Host plus every client joined and their peer lists in sync.
func connect_all() -> bool:
	if start_host() != OK:
		return false
	for i in client_nets.size():
		if join_client(i) != OK:
			return false
	return await wait_until(_all_synced)


func wait_until(condition: Callable, timeout: float = 4.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


func wait_frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


func _all_synced() -> bool:
	var expected: int = client_nets.size() + 1
	if host_net.peers.size() != expected:
		return false
	for net in client_nets:
		if net.mode != HllNet.Mode.CLIENT or net.peers.size() != expected:
			return false
	return true


func _make_side(side_name: String) -> Node:
	var side := Node.new()
	side.name = side_name
	var net := HllNet.new()
	net.name = "Net"
	var session := HllSession.new()
	session.name = "Session"
	side.add_child(net)
	side.add_child(session)
	add_child(side)
	session.setup(net)
	get_tree().set_multiplayer(SceneMultiplayer.new(), side.get_path())
	return side
