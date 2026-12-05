class_name HllNet
extends Node
## Host-authoritative networking over ENet (D015).
##
## Future autoload name: `Net`. Clients send requests, the host validates them
## and broadcasts the result. The host owns the only writable CampaignState and
## replicates quality changes; clients keep a read-only mirror in `state`.
## Peers are keyed by their multiplayer id. The host is always id 1.
## Uses the node's own `multiplayer` API, so it also works on a subtree that
## was given its own SceneMultiplayer with `SceneTree.set_multiplayer`.

signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal peers_changed
signal connected
signal connection_failed
signal host_lost
signal state_event(kind: StringName, payload: Dictionary)
signal action_rejected(kind: StringName, reason: String)
signal snapshot_applied

enum Mode { OFFLINE, HOST, CLIENT }

const DEFAULT_PORT: int = 24565
const HOST_ID: int = 1
const MAX_NAME_LENGTH: int = 16
const MAX_PAYLOAD_KEYS: int = 64
const HELLO_TIMEOUT: float = 5.0

var mode: Mode = Mode.OFFLINE
## peer id -> {"name": String, "color": int (index into Palette.ONESIE), "ready": bool}
var peers: Dictionary = {}
var local_name: String = "Baby"
## "*" listens on every interface. Tests use "127.0.0.1".
var bind_address: String = "*"
## Host: the authoritative state. Client: the read-only mirror. Do not write on clients.
var state: CampaignState = CampaignState.new()

var _handlers: Dictionary = {}
var _api: MultiplayerAPI
var _watched: CampaignState


func _exit_tree() -> void:
	leave()


# ---------------------------------------------------------------- connection


func is_host() -> bool:
	return mode == Mode.HOST


func local_id() -> int:
	return HOST_ID if mode == Mode.HOST else _id_or_zero()


## True when at least one remote peer is connected, so an RPC has somewhere to go.
func has_remote() -> bool:
	if mode == Mode.OFFLINE or multiplayer.multiplayer_peer == null:
		return false
	return not multiplayer.get_peers().is_empty()


## `max_peers` counts the host too.
func host(port: int = DEFAULT_PORT, max_peers: int = 8) -> Error:
	if mode != Mode.OFFLINE:
		return ERR_ALREADY_IN_USE
	if port < 1 or port > 65535 or max_peers < 2:
		return ERR_INVALID_PARAMETER
	var peer := ENetMultiplayerPeer.new()
	if bind_address != "*":
		peer.set_bind_ip(bind_address)
	var err: Error = peer.create_server(port, max_peers - 1)
	if err != OK:
		return err
	_open(peer)
	mode = Mode.HOST
	_watch(state)
	peers.clear()
	_add_peer(HOST_ID, local_name)
	_broadcast_peers()
	return OK


func join(address: String, port: int = DEFAULT_PORT) -> Error:
	if mode != Mode.OFFLINE:
		return ERR_ALREADY_IN_USE
	address = address.strip_edges()
	if address.is_empty() or port < 1 or port > 65535:
		return ERR_INVALID_PARAMETER
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(address, port)
	if err != OK:
		return err
	_open(peer)
	mode = Mode.CLIENT
	return OK


func leave() -> void:
	if mode == Mode.OFFLINE:
		return
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	mode = Mode.OFFLINE
	peers.clear()
	_watch(null)
	peers_changed.emit()


# ---------------------------------------------------------------- authority


## Host only: replace the authoritative state and start replicating its changes.
func set_campaign(campaign: CampaignState) -> void:
	state = campaign
	_watch(campaign if mode == Mode.HOST else null)


## Host handlers are `func(sender: int, payload: Dictionary) -> bool`. Return true to
## accept; the (possibly edited) payload is then broadcast as `state_event`.
func register_handler(kind: StringName, handler: Callable) -> void:
	_handlers[kind] = handler


## Client: ask the host to do something. Host: run the same validation locally.
## Returns false when the request was refused locally. A client cannot know the verdict
## immediately; it sees `state_event` on success or `action_rejected` on refusal.
func request_action(kind: StringName, payload: Dictionary = {}) -> bool:
	match mode:
		Mode.HOST:
			return _process_request(HOST_ID, kind, payload)
		Mode.CLIENT:
			rpc_id(HOST_ID, "_srv_request", kind, payload)
			return true
	return false


## Host only: announce an event to every peer, including this one.
func broadcast_event(kind: StringName, payload: Dictionary = {}) -> void:
	if mode != Mode.HOST:
		return
	state_event.emit(kind, payload)
	if has_remote():
		rpc("_cl_event", kind, payload)


func set_ready(is_ready: bool) -> void:
	match mode:
		Mode.HOST:
			_set_ready(HOST_ID, is_ready)
		Mode.CLIENT:
			rpc_id(HOST_ID, "_srv_ready", is_ready)


## Host only: clear every ready flag (the session does this on each phase change).
func clear_ready() -> void:
	if mode != Mode.HOST:
		return
	for id: int in peers:
		peers[id]["ready"] = false
	_broadcast_peers()


func all_ready() -> bool:
	if peers.is_empty():
		return false
	for id: int in peers:
		if not bool(peers[id]["ready"]):
			return false
	return true


# ---------------------------------------------------------------- internals


func _id_or_zero() -> int:
	if multiplayer.multiplayer_peer == null:
		return 0
	return multiplayer.get_unique_id()


func _open(peer: MultiplayerPeer) -> void:
	_api = multiplayer
	var scene_api := _api as SceneMultiplayer
	if scene_api != null:
		scene_api.allow_object_decoding = false
		scene_api.server_relay = false
	_connect_api(_api.peer_connected, _on_peer_connected)
	_connect_api(_api.peer_disconnected, _on_peer_disconnected)
	_connect_api(_api.connected_to_server, _on_connected_to_server)
	_connect_api(_api.connection_failed, _on_connection_failed)
	_connect_api(_api.server_disconnected, _on_server_disconnected)
	_api.multiplayer_peer = peer


func _connect_api(sig: Signal, callable: Callable) -> void:
	if not sig.is_connected(callable):
		sig.connect(callable)


func _watch(campaign: CampaignState) -> void:
	if _watched != null and _watched.quality_changed.is_connected(_on_quality_changed):
		_watched.quality_changed.disconnect(_on_quality_changed)
	_watched = campaign
	if campaign != null:
		campaign.quality_changed.connect(_on_quality_changed)


func _sanitize_name(raw: Variant) -> String:
	var text: String = raw if raw is String else ""
	var clean := ""
	for ch: String in text.strip_edges():
		if ch.unicode_at(0) >= 32:
			clean += ch
	clean = clean.substr(0, MAX_NAME_LENGTH).strip_edges()
	return clean if not clean.is_empty() else "Baby"


func _free_color() -> int:
	var used: Array[int] = []
	for id: int in peers:
		used.append(int(peers[id]["color"]))
	var count: int = Palette.ONESIE.size()
	for i in count:
		if not used.has(i):
			return i
	return peers.size() % count


func _add_peer(id: int, raw_name: Variant) -> void:
	peers[id] = {"name": _sanitize_name(raw_name), "color": _free_color(), "ready": false}
	peer_joined.emit(id)


func _broadcast_peers() -> void:
	peers_changed.emit()
	if has_remote():
		rpc("_cl_peers", peers)


func _set_ready(id: int, is_ready: bool) -> void:
	if not peers.has(id) or bool(peers[id]["ready"]) == is_ready:
		return
	peers[id]["ready"] = is_ready
	_broadcast_peers()


func _process_request(sender: int, kind: StringName, payload: Dictionary) -> bool:
	var reason := ""
	if not _handlers.has(kind):
		reason = "unknown action"
	elif payload.size() > MAX_PAYLOAD_KEYS:
		reason = "payload too large"
	else:
		var handler: Callable = _handlers[kind]
		if not handler.is_valid():
			reason = "handler unavailable"
		elif handler.call(sender, payload) != true:
			reason = "rejected by host"
	if not reason.is_empty():
		_reject(sender, kind, reason)
		return false
	broadcast_event(kind, payload)
	return true


func _reject(sender: int, kind: StringName, reason: String) -> void:
	if sender == HOST_ID:
		action_rejected.emit(kind, reason)
	elif has_remote():
		rpc_id(sender, "_cl_rejected", kind, reason)


func _on_quality_changed(key: StringName, _old: Variant, new_value: Variant) -> void:
	if mode == Mode.HOST and has_remote():
		rpc("_cl_quality", key, new_value)


func _on_peer_connected(id: int) -> void:
	if mode != Mode.HOST:
		return
	# A connection that never says hello would hold a slot forever.
	get_tree().create_timer(HELLO_TIMEOUT).timeout.connect(_kick_if_silent.bind(id))


func _kick_if_silent(id: int) -> void:
	if mode == Mode.HOST and not peers.has(id) and multiplayer.get_peers().has(id):
		multiplayer.multiplayer_peer.disconnect_peer(id)


func _on_peer_disconnected(id: int) -> void:
	if mode != Mode.HOST or not peers.has(id):
		return
	peers.erase(id)
	peer_left.emit(id)
	_broadcast_peers()


func _on_connected_to_server() -> void:
	connected.emit()
	rpc_id(HOST_ID, "_srv_hello", local_name)


func _on_connection_failed() -> void:
	_lost.call_deferred(false)


func _on_server_disconnected() -> void:
	_lost.call_deferred(true)


## Closing the peer inside its own signal is unsafe, so this runs one frame later.
func _lost(was_connected: bool) -> void:
	leave()
	if was_connected:
		host_lost.emit()
	else:
		connection_failed.emit()


# ---------------------------------------------------------------- RPCs to the host
# shortcut: no per-peer rate limit on requests, add one before a public build.

@rpc("any_peer", "call_remote", "reliable")
func _srv_hello(raw_name: Variant) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if mode != Mode.HOST or peers.has(sender):
		return
	_add_peer(sender, raw_name)
	rpc_id(sender, "_cl_snapshot", state.to_dict())
	_broadcast_peers()


@rpc("any_peer", "call_remote", "reliable")
func _srv_ready(is_ready: Variant) -> void:
	if mode == Mode.HOST and is_ready is bool:
		_set_ready(multiplayer.get_remote_sender_id(), is_ready)


@rpc("any_peer", "call_remote", "reliable")
func _srv_request(kind: Variant, payload: Variant) -> void:
	if mode != Mode.HOST:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not peers.has(sender):
		return
	if not (kind is StringName or kind is String) or not payload is Dictionary:
		_reject(sender, &"", "malformed request")
		return
	_process_request(sender, StringName(kind), payload)


# ---------------------------------------------------------------- RPCs to clients

@rpc("authority", "call_remote", "reliable")
func _cl_peers(data: Variant) -> void:
	if mode != Mode.CLIENT or not data is Dictionary:
		return
	var old: Dictionary = peers
	peers = data
	for id: int in old:
		if not peers.has(id):
			peer_left.emit(id)
	for id: int in peers:
		if not old.has(id):
			peer_joined.emit(id)
	peers_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _cl_snapshot(data: Variant) -> void:
	if mode != Mode.CLIENT or not data is Dictionary:
		return
	var fresh := CampaignState.from_dict(data)
	state.qualities = fresh.qualities
	state.journal = fresh.journal
	state.rng_seed = fresh.rng_seed
	state.day_index = fresh.day_index
	snapshot_applied.emit()


@rpc("authority", "call_remote", "reliable")
func _cl_quality(key: Variant, value: Variant) -> void:
	if mode == Mode.CLIENT and (key is StringName or key is String):
		state.set_q(StringName(key), value)


@rpc("authority", "call_remote", "reliable")
func _cl_event(kind: Variant, payload: Variant) -> void:
	if mode == Mode.CLIENT and (kind is StringName or kind is String) and payload is Dictionary:
		state_event.emit(StringName(kind), payload)


@rpc("authority", "call_remote", "reliable")
func _cl_rejected(kind: Variant, reason: Variant) -> void:
	if mode == Mode.CLIENT and (kind is StringName or kind is String) and reason is String:
		action_rejected.emit(StringName(kind), reason)
