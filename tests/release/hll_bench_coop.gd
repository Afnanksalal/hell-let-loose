class_name HllBenchCoop
extends RefCounted
## A whole co-op night with the target party over real loopback sockets: the lobby, a day
## in the house, sunset, a battle played to its end by every seat, dawn and the result.
## The host and three clients run in this process (HllTestRig), the battle clock is a fake
## clock the run moves, and every byte is counted from the engine's own ENet statistics.
##
## Two things the run cannot be: a real network (loopback has no delay or loss; HllBenchLinks
## replays what the host published over lossy links) and real player pacing (the battle's
## rounds are answered at once, so the busiest one-second window is an upper bound).

const DAY_SECONDS: float = 10.0
const SUNSET_SECONDS: float = 2.0
const DAWN_SECONDS: float = 2.0
const ACT_EVERY_MSEC: int = 400
const FLAG_EVERY_MSEC: int = 1000
const ROUND_TIMEOUT_MSEC: int = 4000
## Pause before each round and between seats. A player takes longer than this to choose a
## move and play its chart, so the busiest second of the run is not made smaller than a
## real one by answering faster than a person can.
const ROUND_GAP_SEC: float = 3.0
const SEAT_GAP_SEC: float = 0.3
const MAX_ROUNDS: int = 40
## The run is paced at 60 frames a second, as a player's game is; frame_ms is the time a frame
## took before that pause.
const FRAME_USEC: int = 16667

## Everything the host published, in order: {t, domain, data}. HllBenchLinks replays it.
var trace: Array[Dictionary] = []

var _tree: SceneTree
var _rig: HllTestRig
var _nets: Array[HllNet] = []
var _fronts: Array[HllHomeFront] = []
var _frame_ms: Array[float] = []
var _sent: Array[int] = []
var _received: Array[int] = []
var _window: Array[int] = []
var _window_start: int = 0
var _peak_window: int = 0
var _revs: Dictionary = {}
var _started_msec: int = 0
var _last_frame_usec: int = 0
var _phase_bytes: Dictionary = {}
var _phase: String = "lobby"


func _init(tree: SceneTree) -> void:
	_tree = tree


## Plays the night. `day_seconds` shortens the day for tests. Returns the report's `coop`
## section, or {"error": ...} when the party could not be set up.
func run(parent: Node, day_seconds: float = DAY_SECONDS, quick: bool = false) -> Dictionary:
	_rig = HllTestRig.new()
	parent.add_child(_rig)
	_rig.build(HllPerfTargets.TARGET_PARTY_SIZE - 1)
	var connected := await _rig.connect_all()
	if not connected:
		_rig.queue_free()
		return {"error": "the party could not connect"}
	_set_up_party()
	var clock := HllFakeClock.new()
	_started_msec = Time.get_ticks_msec()
	_last_frame_usec = Time.get_ticks_usec()
	_window_start = _started_msec
	_rig.host_session.start()
	_enter_phase(Phase.Id.DAY, "day")
	await _play(day_seconds, true)
	_rig.host_session.advance()
	_enter_phase(Phase.Id.SUNSET, "sunset")
	await _play(SUNSET_SECONDS if not quick else 0.3, false)
	_rig.host_session.advance()
	_enter_phase(Phase.Id.NIGHT, "night")
	var battle := await _battle(clock, quick)
	_rig.host_session.advance()
	_enter_phase(Phase.Id.DAWN, "dawn")
	await _play(DAWN_SECONDS if not quick else 0.3, false)
	_rig.host_session.advance()
	_enter_phase(Phase.Id.RESULT, "result")
	await _play(0.5, false)
	var result := _result(battle)
	for net in _nets:
		net.leave()
	_rig.queue_free()
	await _tree.process_frame
	return result


func _set_up_party() -> void:
	_nets.append(_rig.host_net)
	_nets.append_array(_rig.client_nets)
	var owners: Dictionary = {}
	var peers: Dictionary = _rig.host_net.peers
	for net in _nets:
		var baby := StringName("peer_%d" % net.multiplayer.get_unique_id())
		owners[baby] = net.multiplayer.get_unique_id()
	var babies: Array[StringName] = []
	for baby: StringName in owners:
		babies.append(baby)
	for i in _nets.size():
		var net := _nets[i]
		var front := HllHomeFront.new(net)
		front.coop = true
		front.register(net)
		var actor := StringName("peer_%d" % net.multiplayer.get_unique_id())
		var campaign := net.state
		if i == 0:
			campaign.rng_seed = 42
			var problem := front.begin(
				campaign, HllMemory.new(HllLoopRules.habit_config()), babies, actor
			)
			assert(problem.is_empty(), problem)
			front.seat(peers, owners)
		else:
			front.begin_client(campaign, actor)
		net.state_event.connect(
			func(kind: StringName, payload: Dictionary) -> void: front.on_net_event(kind, payload)
		)
		_fronts.append(front)
		_sent.append(0)
		_received.append(0)
		_window.append(0)
	_revs.clear()


func _enter_phase(phase: Phase.Id, label: String) -> void:
	_phase = label
	_fronts[0].enter_phase(phase, 1)


## Runs frames for `seconds`: the host's household advances, clients act, flags change.
func _play(seconds: float, busy: bool) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	var next_act := Time.get_ticks_msec()
	var next_flag := next_act
	var counter := 0
	while Time.get_ticks_msec() < until:
		var now := Time.get_ticks_msec()
		if busy and now >= next_act:
			next_act = now + ACT_EVERY_MSEC
			for i in range(1, _fronts.size()):
				_fronts[i].link.request(&"take", {"kind": "flashlight"}, Vector2(280, 340))
		if busy and now >= next_flag:
			next_flag = now + FLAG_EVERY_MSEC
			counter += 1
			_rig.host_net.state.set_q(&"mem_nap_shield", 0.1 + counter * 0.01)
		await _tree.process_frame
		_after_frame()


func _after_frame() -> void:
	var now_usec := Time.get_ticks_usec()
	var busy_usec := now_usec - _last_frame_usec
	_frame_ms.append(busy_usec / 1000.0)
	if busy_usec < FRAME_USEC:
		OS.delay_usec(FRAME_USEC - busy_usec)
	var after_usec := Time.get_ticks_usec()
	var delta := (after_usec - _last_frame_usec) / 1000000.0
	_last_frame_usec = after_usec
	_fronts[0].advance(delta)
	_sample_wire()
	_capture_trace()


func _sample_wire() -> void:
	var now := Time.get_ticks_msec()
	if now - _window_start >= 1000:
		for count in _window:
			_peak_window = maxi(_peak_window, count)
		_window.fill(0)
		_window_start = now
	for i in _nets.size():
		var peer := _nets[i].multiplayer.multiplayer_peer as ENetMultiplayerPeer
		if peer == null or peer.host == null:
			continue
		var sent := int(peer.host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA))
		var received := int(peer.host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA))
		_sent[i] += sent
		_received[i] += received
		_window[i] += sent + received
		_phase_bytes[_phase] = int(_phase_bytes.get(_phase, 0)) + sent


func _capture_trace() -> void:
	var host := _rig.host_net.replication.host
	if host == null:
		return
	for domain in host.domain_names():
		var rev := host.rev(domain)
		if rev != int(_revs.get(domain, 0)):
			_revs[domain] = rev
			(
				trace
				. append(
					{
						"t": Time.get_ticks_msec() - _started_msec,
						"domain": String(domain),
						"data": host.data_of(domain),
					}
				)
			)


## Plays the battle to its end: every seat answers every round with an honest hit log.
func _battle(clock: HllFakeClock, quick: bool) -> Dictionary:
	var engine := HllBattleFixture.engine(5, _nets.size())
	var now := func() -> int: return clock.now_msec
	var sides: Array[HllNetBattle] = []
	var seats: Dictionary = {}
	for i in _nets.size():
		var side := HllNetBattle.new(_nets[i], now)
		var problem := side.attach()
		assert(problem.is_empty(), problem)
		sides.append(side)
		seats[_nets[i].local_pid if i > 0 else 1] = HllNetFixture.seat(i)
	var started := sides[0].begin(engine, seats, &"bench_night")
	assert(started.is_empty(), started)
	var rounds := 0
	while engine.phase == HllBattleEngine.Phase.PLANNING and rounds < MAX_ROUNDS:
		rounds += 1
		var round_number := engine.round_number
		clock.now_msec = engine.round_started_msec + 5000
		var hits := HllNetFixture.hits_for(HllNetFixture.chart(engine))
		if not quick:
			await _play(ROUND_GAP_SEC, false)
		for side in sides:
			side.request_act(round_number, HllNetFixture.MOVE, HllNetFixture.ENEMY, hits)
			if not quick:
				await _play(SEAT_GAP_SEC, false)
		var deadline := Time.get_ticks_msec() + ROUND_TIMEOUT_MSEC
		while (
			engine.round_number == round_number and engine.phase == HllBattleEngine.Phase.PLANNING
		):
			await _tree.process_frame
			_after_frame()
			sides[0].tick()
			if Time.get_ticks_msec() > deadline:
				clock.now_msec = engine.round_deadline_msec
				sides[0].tick()
				break
	await _play(0.3 if quick else 1.0, false)
	return {
		"rounds": engine.round_number,
		"outcome": String(engine.outcome),
		"digest": str(engine.log_digest()),
		"events": engine.event_log.size(),
		"finished": engine.phase == HllBattleEngine.Phase.FINISHED,
	}


func _result(battle: Dictionary) -> Dictionary:
	var elapsed_sec := maxf((Time.get_ticks_msec() - _started_msec) / 1000.0, 0.001)
	var clients_received := 0
	for i in range(1, _nets.size()):
		clients_received += _received[i]
	var host := _rig.host_net
	for count in _window:
		_peak_window = maxi(_peak_window, count)
	return {
		"players": _nets.size(),
		"seconds": elapsed_sec,
		"frames": _frame_ms.size(),
		"frame_ms": HllBenchReport.summarize(_frame_ms),
		"bytes_host_sent": _sent[0],
		"bytes_host_received": _received[0],
		"bytes_clients_received": clients_received,
		"host_upload_bps": _sent[0] / elapsed_sec,
		"client_download_bps": clients_received / float(_nets.size() - 1) / elapsed_sec,
		"peak_window_bytes": _peak_window,
		"bytes_by_phase": _phase_bytes,
		"requests_accepted": host.requests_accepted,
		"requests_rejected": host.requests_rejected,
		"replica_changes": trace.size(),
		"battle": battle,
	}
