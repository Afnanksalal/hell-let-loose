class_name HllNet
extends Node
## Host-authoritative networking over ENet (D015, D031).
##
## Future autoload name: `Net`. Clients send requests, the host validates them and
## broadcasts the result. The host owns the only writable CampaignState and replicates it
## (and any other declared domain) to clients, which keep a read-only mirror in `state`.
## Peers are keyed by their multiplayer id; the host is always id 1. A player also has a
## stable session player id (`pid`) that survives a reconnect: the host hands out a
## secret token on the first hello and a client that comes back with it takes its slot.
## Uses the node's own `multiplayer` API, so it also works on a subtree that was given
## its own SceneMultiplayer with `SceneTree.set_multiplayer`.
##
## Trust: every RPC a client sends is rate limited, and every request is checked for
## kind, size, schema, phase, ownership and duplicates before a handler sees it. Every
## RPC the host sends is checked by the client against a schema before it is used.
##
## Helpers: `roster` (players by pid), `router` (the request table), `replication`
## (declared domains and the replica), `rate` (the token buckets).

signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal peers_changed
signal connected
signal connection_failed
signal host_lost
signal state_event(kind: StringName, payload: Dictionary)
signal action_rejected(kind: StringName, reason: String)
signal snapshot_applied
## The host refused this client's hello (version, a game already running, a full lobby).
signal join_refused(reason: String)
## Host: a player came back within the grace period, under a new peer id.
signal player_reconnected(pid: int, peer_id: int)
## Host: a player stayed away past the grace period and lost its slot.
signal player_forfeited(pid: int)
signal lobby_state_changed(new_state: int)
## A replicated domain changed on this client (or was published on the host).
signal replica_changed(domain: StringName)
signal divergence_detected(domain: StringName, kind: String)

enum Mode { OFFLINE, HOST, CLIENT }
enum LobbyState { OPEN, STARTED }

const DEFAULT_PORT: int = 24565
const HOST_ID: int = 1
const PROTOCOL_VERSION: int = 3
const MAX_NAME_LENGTH: int = 16
const MAX_PAYLOAD_KEYS: int = 64
const HELLO_TIMEOUT: float = 5.0
const REFUSAL_LINGER_SEC: float = 0.3
## How long a disconnected player keeps its slot once the game has started.
const RECONNECT_GRACE_MSEC: int = 90000
## Token bucket for every client RPC: a burst of 30, then 15 per second.
const RATE_CAPACITY: float = 30.0
const RATE_REFILL_PER_SEC: float = 15.0
## A peer refused this many times is dropped.
const KICK_AFTER_REFUSALS: int = 120
const MAX_PENDING_REQUESTS: int = 64
## Request ids the host remembers per player, to answer a repeat without running it twice.
const SEEN_LIMIT: int = 128
const POLL_INTERVAL_MSEC: int = 200

var mode: Mode = Mode.OFFLINE
## peer id -> {"name": String, "color": int, "ready": bool, "pid": int, "look": Dictionary}.
## `color` indexes Palette.ONESIE. `look` is the wire form of an HllLook (part ids and
## colour indices) that the host checked against its registry; clients draw it from ids.
var peers: Dictionary = {}
var local_name: String = "Baby"
## The look this player presents in the lobby, in wire form (see HllLook.to_wire). The
## host refuses ids it does not know or parts that do not fit together.
var local_look: Dictionary = HllLook.default_look().to_wire()
## Host: checks the looks players present. Built on first use.
var look_gate: HllLookGate = null
## "*" listens on every interface. Tests use "127.0.0.1".
var bind_address: String = "*"
## Host: the authoritative state. Client: the read-only mirror. Do not write on clients.
var state: CampaignState = CampaignState.new()
var lobby_state: LobbyState = LobbyState.OPEN
## Host: let a player with no slot join after the game started. Off by default.
var allow_late_join: bool = false
## The player id of this peer (1 on the host, assigned by the host on a client; 0 before).
var local_pid: int = 0
## `func() -> int` in msec. Tests replace it with an HllFakeClock.
var now_msec: Callable = Callable()
## `func() -> int`: the session phase, or -1 when no game runs. HllSession sets it.
var phase_provider: Callable = Callable()
## When set, a client writes a checkpoint here as soon as the host is lost.
var checkpoint_path: String = ""
var reconnect_grace_msec: int = RECONNECT_GRACE_MSEC
## The protocol version this peer speaks. Only tests change it.
var protocol_version: int = PROTOCOL_VERSION
var roster: HllRoster = HllRoster.new()
var router: HllActionRouter = HllActionRouter.new()
var replication: HllNetReplication = HllNetReplication.new()
var rate: HllRateLimiter = HllRateLimiter.new(RATE_CAPACITY, RATE_REFILL_PER_SEC)
var requests_accepted: int = 0
var requests_rejected: int = 0
var requests_replayed: int = 0
var epoch: int = 0

var _api: MultiplayerAPI
var _watched: CampaignState
var _flags_dirty: bool = false
var _last_poll: int = 0
var _book: HllRequestBook = HllRequestBook.new(SEEN_LIMIT)
var _token: String = ""
var _last_address: String = ""
var _last_port: int = DEFAULT_PORT
var _next_request_id: int = 1
## request id -> {"kind": StringName, "payload": Dictionary}
var _pending: Dictionary = {}
var _initial_snapshot_seen: bool = false
## True once the host's welcome arrived on this connection; a second one is ignored.
var _welcomed: bool = false


func _init() -> void:
	now_msec = Callable(self, "_ticks")
	replication.declare(&"lobby", _check_lobby, _lobby_domain)
	replication.declare(&"campaign", _check_campaign_meta, _campaign_domain)
	replication.declare(&"flags", _check_flags, _flags_domain)
	replication.declare(&"journal", HllNetCodec.check_journal_domain, _journal_domain)


func _exit_tree() -> void:
	leave()


func _process(_delta: float) -> void:
	if mode == Mode.HOST:
		_host_tick()
	elif mode == Mode.CLIENT and replication.client != null:
		replication.client.tick()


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
	if port < 1 or port > 65535 or max_peers < 2 or max_peers > HllNetCodec.MAX_PEERS:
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
	roster.reset()
	_book.clear()
	router.clear()
	rate.clear()
	lobby_state = LobbyState.OPEN
	epoch = _random_epoch()
	replication.start_host(epoch, _send_replica, now_msec)
	_last_poll = int(now_msec.call())
	var own := _admit_look(local_look)
	_add_peer(HOST_ID, local_name, own.look if own.ok() else HllLook.default_look(), "", 0)
	_broadcast_peers()
	replication.flush()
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
	_last_address = address
	_last_port = port
	replication.start_client(_send_resync, now_msec)
	replication.client.changed.connect(_on_replica_changed)
	replication.client.diverged.connect(_on_diverged)
	_initial_snapshot_seen = false
	_welcomed = false
	return OK


## Client: connect again to the host it was last on, presenting the same token, so the
## host gives back the same player slot. Requests the host never answered are sent again
## with their original ids; the host runs each id once.
func reconnect() -> Error:
	if _last_address.is_empty():
		return ERR_UNCONFIGURED
	return join(_last_address, _last_port)


## Closes the connection. A user who leaves for good forgets the identity (`forget` true);
## a connection that merely broke keeps it so `reconnect` can take the slot back.
func leave(forget: bool = true) -> void:
	if mode == Mode.OFFLINE:
		return
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	var was_host := mode == Mode.HOST
	mode = Mode.OFFLINE
	peers.clear()
	_watch(null)
	if was_host:
		roster.reset()
		_book.clear()
		replication.stop_host()
	if forget or was_host:
		_token = ""
		local_pid = 0
		_pending.clear()
	peers_changed.emit()


# ---------------------------------------------------------------- authority


## Host only: replace the authoritative state and start replicating its changes.
func set_campaign(campaign: CampaignState) -> void:
	state = campaign
	_watch(campaign if mode == Mode.HOST else null)
	replication.flush()


## Registers a handler for a kind of request with a spec that says what the host checks
## first. Host handlers are `func(sender: int, payload: Dictionary) -> bool`, where
## `sender` is the peer id. Return true to accept; the (possibly edited) payload is then
## broadcast as `state_event`. Return false, or a text giving the reason, to refuse. The
## kind must be lower snake case. Returns "" or why the registration was refused.
func register_action(kind: StringName, spec: HllActionSpec, handler: Callable) -> String:
	return router.register(kind, spec, handler)


## Registers a handler with the default spec: plain data of bounded size.
func register_handler(kind: StringName, handler: Callable) -> void:
	router.register(kind, HllActionSpec.plain(), handler)


## Client: ask the host to do something. Host: run the same validation locally.
## Returns false when the request was refused locally. A client cannot know the verdict
## immediately; it sees `state_event` on success or `action_rejected` on refusal.
func request_action(kind: StringName, payload: Dictionary = {}) -> bool:
	if mode == Mode.HOST:
		return bool(_run_request(HOST_ID, kind, payload, 0)["ok"])
	if mode != Mode.CLIENT or not _request_fits(kind, payload):
		return false
	var id := _next_request_id
	_next_request_id += 1
	_pending[id] = {"kind": kind, "payload": payload.duplicate(true)}
	if _connected_to_host():
		rpc_id(HOST_ID, "_srv_request", String(kind), payload, id)
	return true


## Host only: announce an event to every peer, including this one.
func broadcast_event(kind: StringName, payload: Dictionary = {}) -> void:
	if mode != Mode.HOST:
		return
	state_event.emit(kind, payload)
	for id in _remote_peers():
		rpc_id(id, "_cl_event", String(kind), payload)


func set_ready(is_ready: bool) -> void:
	if mode == Mode.HOST:
		_set_ready(HOST_ID, is_ready)
	elif mode == Mode.CLIENT and _connected_to_host():
		rpc_id(HOST_ID, "_srv_ready", is_ready)


## Presents a new look to the lobby. The host checks it like any other client's, and a
## refusal arrives as `action_rejected` with kind `look`. Returns false when there is
## nobody to tell.
func set_look(look: HllLook) -> bool:
	local_look = look.to_wire()
	if mode == Mode.HOST:
		_change_look(HOST_ID, local_look)
		return true
	if mode == Mode.CLIENT and _connected_to_host():
		rpc_id(HOST_ID, "_srv_look", local_look)
		return true
	return false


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


## "" when the host may start the game now, or why it may not. Every other player must
## be ready (the host alone may start), and the game must not have started already.
func can_begin() -> String:
	if mode != Mode.HOST:
		return "Only the host can start the game."
	if lobby_state != LobbyState.OPEN:
		return "The game has already started."
	for id: int in peers:
		if id != HOST_ID and not bool(peers[id]["ready"]):
			return "Everyone must be ready."
	return ""


## Host: the lobby is closed (`started` true; the session does this from `start`) or
## reopened after a game. A started game turns late joiners away and lets a player who
## drops keep its slot for the grace period; reopening forfeits the players who are away.
## Returns "" or why the move is not valid (already in that state, or not the host).
func set_started(started: bool) -> String:
	if mode != Mode.HOST:
		return "Only the host can change the lobby."
	if started == (lobby_state == LobbyState.STARTED):
		return "The lobby is already %s." % ("closed" if started else "open")
	if not started:
		for pid in roster.away_ids():
			_forfeit(pid)
	lobby_state = LobbyState.STARTED if started else LobbyState.OPEN
	lobby_state_changed.emit(int(lobby_state))
	replication.flush()
	if not started:
		clear_ready()
	return ""


## The stable player id of a connected peer, or 0.
func pid_of(peer_id: int) -> int:
	return int((peers.get(peer_id, {}) as Dictionary).get("pid", 0))


## The session phase as a Phase.Id value, or -1 when no game runs.
func current_phase() -> int:
	if phase_provider.is_valid():
		return int(phase_provider.call())
	return -1


## Spends rate limit tokens for a peer. Systems that take client RPCs of their own (the
## session's scores, a battle) call this first. A peer that keeps being refused is dropped.
func admit(peer_id: int, cost: float = 1.0) -> bool:
	if peer_id == HOST_ID or mode != Mode.HOST:
		return true
	if rate.allow(peer_id, int(now_msec.call()), cost):
		return true
	if rate.refused(peer_id) >= KICK_AFTER_REFUSALS and multiplayer.get_peers().has(peer_id):
		multiplayer.multiplayer_peer.disconnect_peer(peer_id)
	return false


# ---------------------------------------------------------------- internals


func _ticks() -> int:
	return Time.get_ticks_msec()


func _id_or_zero() -> int:
	if multiplayer.multiplayer_peer == null:
		return 0
	return multiplayer.get_unique_id()


func _connected_to_host() -> bool:
	if mode != Mode.CLIENT or multiplayer.multiplayer_peer == null:
		return false
	return (
		multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
	)


func _remote_peers() -> Array[int]:
	var ids: Array[int] = []
	if mode != Mode.HOST or multiplayer.multiplayer_peer == null:
		return ids
	for id: int in peers:
		if id != HOST_ID and multiplayer.get_peers().has(id):
			ids.append(id)
	return ids


func _request_fits(kind: StringName, payload: Dictionary) -> bool:
	return (
		not HllNetCodec.kind_text(kind).is_empty()
		and payload.size() <= MAX_PAYLOAD_KEYS
		and HllNetCodec.fits(payload)
		and _pending.size() < MAX_PENDING_REQUESTS
	)


func _random_epoch() -> int:
	return 1 + Crypto.new().generate_random_bytes(6).hex_encode().hex_to_int()


func _new_token() -> String:
	return Crypto.new().generate_random_bytes(16).hex_encode()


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


func _admit_look(raw: Variant) -> HllLookGate.Admission:
	if look_gate == null:
		look_gate = HllLookGate.new()
	return look_gate.admit(raw)


## The colour slot a player gets: the onesie it asked for when no connected peer has it,
## otherwise the lowest free slot.
func _free_color(preferred: int) -> int:
	var used: Array[int] = []
	for id: int in peers:
		used.append(int(peers[id]["color"]))
	var count: int = Palette.ONESIE.size()
	if preferred >= 0 and preferred < count and not used.has(preferred):
		return preferred
	for i in count:
		if not used.has(i):
			return i
	return peers.size() % count


## Seats a peer in the lobby: a new player, or the slot of a returning one (`pid` > 0).
func _add_peer(peer_id: int, raw_name: Variant, look: HllLook, token: String, pid: int) -> int:
	if pid == 0:
		pid = roster.add(peer_id, _sanitize_name(raw_name), look, token)
	else:
		roster.rebind(pid, peer_id)
		roster.set_look(pid, look)
	var record := roster.record(pid)
	peers[peer_id] = {
		"name": record["name"],
		"color": _free_color(int(look.colors[HllLookColors.ROLE_CLOTHING])),
		"ready": false,
		"pid": pid,
		"look": record["look"],
	}
	peer_joined.emit(peer_id)
	return pid


func _broadcast_peers() -> void:
	peers_changed.emit()
	var wire := HllNetCodec.peers_to_wire(peers)
	for id in _remote_peers():
		rpc_id(id, "_cl_peers", wire)


## Returns "" when the flag was set (or already was), or why it was refused.
func _set_ready(id: int, is_ready: bool) -> String:
	if not peers.has(id):
		return "not in the lobby"
	if bool(peers[id]["ready"]) == is_ready:
		return ""
	peers[id]["ready"] = is_ready
	_broadcast_peers()
	return ""


func _forfeit(pid: int) -> void:
	if roster.forfeit(pid):
		_book.forget(pid)
		router.forget(pid)
		player_forfeited.emit(pid)


func _host_tick() -> void:
	var now: int = int(now_msec.call())
	for pid in roster.expired(now, reconnect_grace_msec):
		_forfeit(pid)
	if _flags_dirty:
		_flags_dirty = false
		replication.host.refresh([&"flags"])
	if now - _last_poll >= POLL_INTERVAL_MSEC:
		_last_poll = now
		replication.host.refresh()
	replication.host.tick()


# ---------------------------------------------------------------- requests (host)


## Runs the whole check chain for one request. `request_id` is 0 for the host's own.
## Returns {"ok": bool, "reason": String, "kind": String, "duplicate": bool}.
func _run_request(
	sender: int, raw_kind: Variant, raw_payload: Variant, request_id: int
) -> Dictionary:
	var kind_name := HllNetCodec.kind_text(raw_kind)
	var pid := pid_of(sender)
	var cached := _book.recall(pid, request_id)
	if not cached.is_empty():
		requests_replayed += 1
		return cached
	var verdict := {"ok": false, "reason": "", "kind": kind_name, "duplicate": false}
	var kind := StringName(kind_name)
	verdict["reason"] = router.refusal(
		kind, raw_payload, sender, pid, current_phase(), int(now_msec.call())
	)
	if String(verdict["reason"]).is_empty():
		_call_handler(kind, sender, pid, raw_payload, verdict)
	if bool(verdict["ok"]):
		requests_accepted += 1
	else:
		requests_rejected += 1
		if sender == HOST_ID:
			action_rejected.emit(kind, String(verdict["reason"]))
	_book.remember(pid, request_id, verdict)
	return verdict


func _call_handler(
	kind: StringName, sender: int, pid: int, payload: Dictionary, verdict: Dictionary
) -> void:
	var outcome: Variant = router.handler_of(kind).call(sender, payload)
	if outcome is bool and outcome:
		verdict["ok"] = true
		router.note_accepted(pid, kind, int(now_msec.call()))
		broadcast_event(kind, payload)
	elif outcome is String and not (outcome as String).is_empty():
		verdict["reason"] = (outcome as String).left(HllNetCodec.MAX_REASON_LENGTH)
	else:
		verdict["reason"] = "rejected by host"


func _send_ack(peer_id: int, request_id: int, verdict: Dictionary) -> void:
	if not multiplayer.get_peers().has(peer_id):
		return
	var info := {
		"id": request_id,
		"ok": bool(verdict["ok"]),
		"kind": String(verdict["kind"]),
		"reason": String(verdict["reason"]).left(HllNetCodec.MAX_REASON_LENGTH),
		"duplicate": bool(verdict.get("duplicate", false)),
	}
	rpc_id(peer_id, "_cl_ack", info)


func _reject(peer_id: int, kind_name: String, reason: String) -> void:
	requests_rejected += 1
	if peer_id == HOST_ID:
		action_rejected.emit(StringName(kind_name), reason)
	else:
		_send_ack(peer_id, 0, {"ok": false, "kind": kind_name, "reason": reason})


# ---------------------------------------------------------------- replication wiring


func _send_replica(peer_id: int, message: Dictionary) -> void:
	if peer_id != 0:
		if multiplayer.get_peers().has(peer_id):
			rpc_id(peer_id, "_cl_repl", message)
		return
	for id in _remote_peers():
		rpc_id(id, "_cl_repl", message)


func _send_resync(message: Dictionary) -> void:
	if _connected_to_host():
		rpc_id(HOST_ID, "_srv_repl", message)


func _on_diverged(domain: StringName, kind: String) -> void:
	divergence_detected.emit(domain, kind)


func _on_replica_changed(domain: StringName, was_full: bool) -> void:
	var replica := replication.client
	match domain:
		&"lobby":
			var wanted: int = int(replica.data(&"lobby").get("state", 0))
			if wanted != int(lobby_state):
				lobby_state = wanted as LobbyState
				lobby_state_changed.emit(wanted)
		&"campaign":
			var meta := replica.data(&"campaign")
			state.day_index = int(meta["day_index"])
			state.rng_seed = int(meta["rng_seed"])
			if was_full and not _initial_snapshot_seen:
				_initial_snapshot_seen = true
				snapshot_applied.emit()
		&"flags":
			_mirror_flags(replica.data(&"flags"))
		&"journal":
			state.journal = HllNetCodec.journal_from_domain(replica.data(&"journal"))
	replica_changed.emit(domain)


func _mirror_flags(flags: Dictionary) -> void:
	for key: Variant in state.qualities.keys():
		if not flags.has(String(key)):
			state.qualities.erase(key)
	for key: String in flags:
		state.set_q(StringName(key), flags[key])


func _lobby_domain() -> Dictionary:
	return {"state": int(lobby_state)}


func _campaign_domain() -> Dictionary:
	return {"day_index": state.day_index, "rng_seed": state.rng_seed}


func _flags_domain() -> Dictionary:
	return HllNetCodec.plain(state.qualities)


func _journal_domain() -> Dictionary:
	return HllNetCodec.journal_to_domain(state.journal)


func _check_lobby(data: Dictionary) -> String:
	return HllSchema.validate(data, HllNetCodec.lobby_spec())


func _check_campaign_meta(data: Dictionary) -> String:
	return HllSchema.validate(data, HllNetCodec.campaign_meta_spec())


func _check_flags(data: Dictionary) -> String:
	return HllSchema.validate(data, HllNetCodec.flags_spec())


func _on_quality_changed(_key: StringName, _old: Variant, _new_value: Variant) -> void:
	_flags_dirty = true


# ---------------------------------------------------------------- connection events


func _on_peer_connected(id: int) -> void:
	if mode != Mode.HOST:
		return
	# A connection that never says hello would hold a slot forever.
	get_tree().create_timer(HELLO_TIMEOUT).timeout.connect(_kick_if_silent.bind(id))


func _kick_if_silent(id: int) -> void:
	if mode == Mode.HOST and not peers.has(id) and multiplayer.get_peers().has(id):
		multiplayer.multiplayer_peer.disconnect_peer(id)


func _on_peer_disconnected(id: int) -> void:
	if mode != Mode.HOST:
		return
	rate.forget(id)
	if not peers.has(id):
		return
	var pid := pid_of(id)
	peers.erase(id)
	if lobby_state == LobbyState.STARTED and roster.has(pid):
		roster.detach(pid, int(now_msec.call()))
	else:
		_forfeit(pid)
	peer_left.emit(id)
	_broadcast_peers()


func _on_connected_to_server() -> void:
	connected.emit()
	rpc_id(HOST_ID, "_srv_hello", local_name, local_look, _token, protocol_version)


func _on_connection_failed() -> void:
	_lost.call_deferred(false)


func _on_server_disconnected() -> void:
	_lost.call_deferred(true)


## Closing the peer inside its own signal is unsafe, so this runs one frame later.
## The identity is kept, so `reconnect` can take the slot back.
func _lost(was_connected: bool) -> void:
	if mode == Mode.OFFLINE:
		return
	if was_connected and not checkpoint_path.is_empty():
		HllCheckpoint.save(HllCheckpoint.capture(self), checkpoint_path)
	leave(false)
	if was_connected:
		host_lost.emit()
	else:
		connection_failed.emit()


# ---------------------------------------------------------------- RPCs to the host
# Every one of these starts with `admit`, so no client can flood the host.

@rpc("any_peer", "call_remote", "reliable")
func _srv_hello(
	raw_name: Variant, raw_look: Variant, raw_token: Variant, raw_version: Variant
) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if mode != Mode.HOST or peers.has(sender) or not admit(sender, 5.0):
		return
	if not HllNetCodec.is_whole(raw_version) or int(raw_version) != PROTOCOL_VERSION:
		_refuse_join(sender, "This game is a different version.")
		return
	var token := ""
	var token_spec := {"type": "string", "pattern": HllNetCodec.TOKEN_PATTERN}
	if raw_token is String and HllSchema.validate(raw_token, token_spec).is_empty():
		token = raw_token
	var admission := _admit_look(raw_look)
	if not admission.ok():
		_refuse_join(sender, admission.reason)
		return
	var resumed_pid := roster.pid_for_token(token)
	if resumed_pid == 0:
		var refusal := _newcomer_refusal()
		if not refusal.is_empty():
			_refuse_join(sender, refusal)
			return
		token = _new_token()
	var pid := _add_peer(sender, raw_name, admission.look, token, resumed_pid)
	_send_welcome(sender, pid, token, resumed_pid != 0)
	replication.host.sync_peer(sender)
	_broadcast_peers()
	if resumed_pid != 0:
		player_reconnected.emit(pid, sender)


func _newcomer_refusal() -> String:
	if lobby_state == LobbyState.STARTED and not allow_late_join:
		return "The game has already started."
	if peers.size() >= HllNetCodec.MAX_PEERS:
		return "The lobby is full."
	return ""


@rpc("any_peer", "call_remote", "reliable")
func _srv_look(raw_look: Variant) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if mode != Mode.HOST or not peers.has(sender) or not admit(sender):
		return
	_change_look(sender, raw_look)


## Host: checks `raw_look` for the peer and, when it is allowed, keeps it and tells everyone.
## Looks change only while the lobby is open, so a game in progress never changes faces.
func _change_look(id: int, raw_look: Variant) -> void:
	if lobby_state != LobbyState.OPEN:
		_reject(id, "look", "The game has already started.")
		return
	var admission := _admit_look(raw_look)
	if not admission.ok():
		_reject(id, "look", admission.reason)
		return
	var pid := pid_of(id)
	roster.set_look(pid, admission.look)
	peers[id]["look"] = roster.record(pid)["look"]
	_broadcast_peers()


@rpc("any_peer", "call_remote", "reliable")
func _srv_ready(is_ready: Variant) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if mode != Mode.HOST or not peers.has(sender) or not admit(sender):
		return
	if not is_ready is bool:
		_reject(sender, "ready", "malformed request")
		return
	var reason := _set_ready(sender, is_ready)
	if not reason.is_empty():
		_reject(sender, "ready", reason)


@rpc("any_peer", "call_remote", "reliable")
func _srv_request(kind: Variant, payload: Variant, request_id: Variant) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if mode != Mode.HOST or not peers.has(sender):
		return
	var id: int = int(request_id) if HllNetCodec.is_whole(request_id) else 0
	var kind_name := HllNetCodec.kind_text(kind)
	if not admit(sender):
		if rate.refused(sender) < KICK_AFTER_REFUSALS:
			_send_ack(sender, id, {"ok": false, "kind": kind_name, "reason": "rate limited"})
	elif id <= 0:
		_reject(sender, kind_name, "malformed request")
	else:
		_send_ack(sender, id, _run_request(sender, kind, payload, id))


@rpc("any_peer", "call_remote", "reliable")
func _srv_repl(message: Variant) -> void:
	var sender: int = multiplayer.get_remote_sender_id()
	if mode != Mode.HOST or not peers.has(sender) or not admit(sender, 2.0):
		return
	replication.host.handle(sender, message)


func _send_welcome(peer_id: int, pid: int, token: String, resumed: bool) -> void:
	var info := {
		"ok": true,
		"reason": "",
		"pid": pid,
		"token": token,
		"epoch": epoch,
		"resumed": resumed,
		"version": PROTOCOL_VERSION,
	}
	rpc_id(peer_id, "_cl_welcome", info)


func _refuse_join(peer_id: int, reason: String) -> void:
	rpc_id(peer_id, "_cl_welcome", {"ok": false, "reason": reason})
	# The refusal must reach the client before the connection closes.
	get_tree().create_timer(REFUSAL_LINGER_SEC).timeout.connect(_kick_if_silent.bind(peer_id))


# ---------------------------------------------------------------- RPCs to clients

@rpc("authority", "call_remote", "reliable")
func _cl_welcome(info: Variant) -> void:
	if mode != Mode.CLIENT or _welcomed:
		return
	var problem := HllSchema.validate(info, HllNetCodec.welcome_spec())
	if not problem.is_empty():
		join_refused.emit("The host sent an unreadable welcome.")
		_lost.call_deferred(false)
		return
	var data: Dictionary = info
	if not bool(data["ok"]):
		join_refused.emit(String(data["reason"]))
		_lost.call_deferred(false)
		return
	_welcomed = true
	local_pid = int(data["pid"])
	_token = String(data["token"])
	epoch = int(data["epoch"])
	if not bool(data["resumed"]):
		_pending.clear()
		return
	for id: int in _pending.keys():
		var entry: Dictionary = _pending[id]
		rpc_id(HOST_ID, "_srv_request", String(entry["kind"]), entry["payload"], id)


@rpc("authority", "call_remote", "reliable")
func _cl_peers(data: Variant) -> void:
	if mode != Mode.CLIENT:
		return
	var parsed := HllNetCodec.peers_from_wire(data)
	if not String(parsed["error"]).is_empty():
		return
	var old: Dictionary = peers
	peers = parsed["peers"]
	for id: int in old:
		if not peers.has(id):
			peer_left.emit(id)
	for id: int in peers:
		if not old.has(id):
			peer_joined.emit(id)
	peers_changed.emit()


@rpc("authority", "call_remote", "reliable")
func _cl_repl(message: Variant) -> void:
	if mode == Mode.CLIENT and replication.client != null:
		replication.client.receive(message)


@rpc("authority", "call_remote", "reliable")
func _cl_event(kind: Variant, payload: Variant) -> void:
	if mode != Mode.CLIENT:
		return
	var kind_name := HllNetCodec.kind_text(kind)
	if kind_name.is_empty() or not payload is Dictionary:
		return
	if not HllNetCodec.check_event(payload).is_empty():
		return
	state_event.emit(StringName(kind_name), payload)


@rpc("authority", "call_remote", "reliable")
func _cl_ack(info: Variant) -> void:
	if mode != Mode.CLIENT:
		return
	if not HllSchema.validate(info, HllNetCodec.ack_spec()).is_empty():
		return
	var data: Dictionary = info
	var id: int = data["id"]
	var kind_name := String(data["kind"])
	if _pending.has(id):
		if kind_name.is_empty():
			kind_name = String((_pending[id] as Dictionary)["kind"])
		_pending.erase(id)
	if not bool(data["ok"]):
		action_rejected.emit(StringName(kind_name), String(data["reason"]))
