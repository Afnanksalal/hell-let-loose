extends SceneTree
## One side of the two-process loopback test (tests/net/test_two_process.gd). Run as
##   godot --headless --path . -s res://tests/net/two_process_peer.gd -- --role=host --port=N
## and the same with --role=client. Each process is a real Godot instance with its own
## ENet socket on the loopback address; the two only talk over the network.
##
## The host runs a battle. The client sends a forged hit log (refused), then an honest one
## (accepted), drops its connection, comes back with its token, and must be the same
## player with the same state. Every observation is printed as an `N2P` line.

const DOMAIN_FLAGS: StringName = &"flags"
const PLAY_DELAY_SEC: float = 4.4

var _role: String = ""
var _port: int = 24800
var _net: HllNet
var _session: HllSession
var _battle: HllNetBattle
var _engine: HllBattleEngine
var _t0: int = 0
var _failed: bool = false
var _client_done: bool = false
var _returned_pid: int = 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--role="):
			_role = arg.trim_prefix("--role=")
		elif arg.begins_with("--port="):
			_port = int(arg.trim_prefix("--port="))
	_t0 = Time.get_ticks_msec()
	var peer := Node.new()
	peer.name = "Peer"
	root.add_child(peer)
	_net = HllNet.new()
	_net.name = "Net"
	peer.add_child(_net)
	_session = HllSession.new()
	_session.name = "Session"
	peer.add_child(_session)
	_session.setup(_net)
	_battle = HllNetBattle.new(_net, _clock)
	_battle.attach()
	# The tree's multiplayer API exists from the first frame on.
	await process_frame
	if _role == "host":
		await _run_host()
	elif _role == "client":
		await _run_client()
	else:
		_fail("unknown role")
	quit(1 if _failed else 0)


func _clock() -> int:
	return Time.get_ticks_msec() - _t0


func _fail(reason: String) -> void:
	_failed = true
	print("N2P FAIL %s %s" % [_role, reason])


func _until(condition: Callable, timeout_sec: float = 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await create_timer(0.02).timeout
	return condition.call()


func _wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func _digests() -> String:
	var view: HllReplicaClient = _net.replication.client
	var host_side: HllReplicaHost = _net.replication.host
	var battle_digest: String = (
		host_side.digest_of(HllNetBattle.DOMAIN)
		if host_side != null
		else view.digest_of(HllNetBattle.DOMAIN)
	)
	var flags_digest: String = (
		host_side.digest_of(DOMAIN_FLAGS) if host_side != null else view.digest_of(DOMAIN_FLAGS)
	)
	return "battle=%s flags=%s" % [battle_digest, flags_digest]


# ---------------------------------------------------------------- host


func _run_host() -> void:
	_net.bind_address = "127.0.0.1"
	_net.local_name = "Mama"
	_net.state.set_q(&"cookies", 3)
	_net.register_handler(&"client_done", func(_s: int, _p: Dictionary) -> bool: return _set_done())
	_net.player_reconnected.connect(func(pid: int, _peer: int) -> void: _returned_pid = pid)
	if _net.host(_port) != OK:
		_fail("could not host")
		return
	var others_ready := func() -> bool:
		return _net.peers.size() == 2 and _net.can_begin().is_empty()
	if not await _until(others_ready, 30.0):
		_fail("the client never became ready")
		return
	_session.start()
	_session.advance()
	_session.advance()
	var client_pid := 0
	for id: int in _net.peers:
		if id != HllNet.HOST_ID:
			client_pid = _net.pid_of(id)
	print("N2P host started pid_client=%d phase=%d" % [client_pid, _session.phase])
	var party: Array[HllBattleParticipant] = HllBattleFixture.party(2)
	_engine = HllBattleEngine.create_default(5, party, &"sock_monster", _clock())
	var seats := {HllRoster.HOST_PID: &"baby_0", client_pid: &"baby_1"}
	var problem := _battle.begin(_engine, seats, &"night_one")
	if not problem.is_empty():
		_fail("battle refused: %s" % problem)
		return
	await _wait(PLAY_DELAY_SEC)
	var chart := HllBattleData.chart_for(_engine.move_data(&"diaper_bomb"), 1)
	var hits := HllNetFixture.hits_for(chart, 1.0)
	_battle.request_act(1, &"diaper_bomb", &"sock_monster", hits)
	if not await _until(func() -> bool: return _engine.round_number == 2, 30.0):
		_fail("round 1 never resolved")
		return
	var accepted := HllBattleFixture.events(_engine, &"action_accepted").size()
	print("N2P host round2 accepted=%d" % accepted)
	_net.replication.flush()
	print("N2P host digests %s" % _digests())
	if not await _until(func() -> bool: return _returned_pid != 0, 40.0):
		_fail("the client never came back")
		return
	print("N2P host reconnected pid=%d same=%s" % [_returned_pid, str(_returned_pid == client_pid)])
	_net.state.set_q(&"cookies", 9)
	_net.replication.flush()
	await _wait(1.5)
	print("N2P host digests %s" % _digests())
	if not await _until(func() -> bool: return _client_done, 30.0):
		_fail("the client never finished")
		return
	print("N2P host done accepted=%d" % HllBattleFixture.events(_engine, &"action_accepted").size())
	_net.leave()


func _set_done() -> bool:
	_client_done = true
	return true


# ---------------------------------------------------------------- client


func _run_client() -> void:
	_net.local_name = "Junior"
	var refusals: Array[String] = []
	_net.action_rejected.connect(
		func(_k: StringName, reason: String) -> void: refusals.append(reason)
	)
	var steps: Array[Callable] = [_client_join, _client_battle.bind(refusals), _client_reconnect]
	for step in steps:
		if not await step.call():
			return
	_net.request_action(&"client_done", {})
	await _wait(1.0)
	print("N2P client done")
	_net.leave()


func _client_join() -> bool:
	var attempts := 0
	while _net.mode == HllNet.Mode.OFFLINE and attempts < 100:
		attempts += 1
		if _net.join("127.0.0.1", _port) == OK:
			var joined := func() -> bool:
				return _net.local_pid > 0 or _net.mode == HllNet.Mode.OFFLINE
			if not await _until(joined, 3.0):
				_net.leave()
		await _wait(0.2)
	if _net.local_pid == 0:
		_fail("could not join")
		return false
	_net.set_ready(true)
	return true


## Waits for the battle, sends a forged log (refused), then the honest one (accepted).
func _client_battle(refusals: Array[String]) -> bool:
	var battle_active := func() -> bool:
		return bool(_net.replication.client.data(HllNetBattle.DOMAIN).get("active", false))
	if not await _until(battle_active, 40.0):
		_fail("no battle arrived")
		return false
	print("N2P client battle_seen pid=%d" % _net.local_pid)
	await _wait(PLAY_DELAY_SEC)
	var chart := HllBattleData.chart_for(HllBattleData.move(&"diaper_bomb"), 1)
	var weak := HllNetFixture.hits_for(chart, 0.4)
	_net.request_action(HllNetBattle.KIND, _payload(weak, {"accuracy": 1.0}))
	if not await _until(func() -> bool: return not refusals.is_empty(), 10.0):
		_fail("the forged log was not refused")
		return false
	print("N2P client forged_refused reason=%s" % refusals[0])
	_net.request_action(HllNetBattle.KIND, _payload(HllNetFixture.hits_for(chart, 1.0), {}))
	var round_two := func() -> bool:
		return int(_net.replication.client.data(HllNetBattle.DOMAIN).get("round", 0)) == 2
	if not await _until(round_two, 30.0):
		_fail("round 2 never arrived")
		return false
	await _wait(1.2)
	print("N2P client digests %s" % _digests())
	return true


## Drops the connection and comes back with the token: same player, same state.
func _client_reconnect() -> bool:
	var pid: int = _net.local_pid
	_net.leave(false)
	await _wait(0.6)
	if _net.reconnect() != OK:
		_fail("reconnect refused locally")
		return false
	var back := func() -> bool: return _net.local_pid == pid and _net.replication.client.is_synced()
	if not await _until(back, 30.0):
		_fail("the player id changed or the sync never came back")
		return false
	print("N2P client reconnected pid=%d same=%s" % [_net.local_pid, str(_net.local_pid == pid)])
	if not await _until(func() -> bool: return _net.state.get_q(&"cookies") == 9, 30.0):
		_fail("the campaign did not follow after the reconnect")
		return false
	await _wait(1.0)
	print("N2P client digests %s" % _digests())
	return true


func _payload(hits: Array, extra: Dictionary) -> Dictionary:
	var data := {"round": 1, "move": "diaper_bomb", "target": "sock_monster", "hits": hits}
	data.merge(extra, true)
	return data
