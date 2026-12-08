extends GdUnitTestSuite
## Starting a network battle, the pure hit-log checks and the replicated view.

var _clock: HllFakeClock
var _rig: HllTestRig
var _engine: HllBattleEngine
var _host: HllNetBattle
var _clients: Array[HllNetBattle] = []


func after_test() -> void:
	for child in get_children():
		if child is HllTestRig:
			child.host_net.leave()
			for net: HllNet in child.client_nets:
				net.leave()


## A started game at NIGHT with `clients` players plus the host, each on its own seat.
func _battle(clients: int, to_night: bool = true) -> void:
	_clock = HllFakeClock.new()
	_rig = auto_free(HllTestRig.new())
	add_child(_rig)
	_rig.build(clients)
	assert_bool(await _rig.connect_all()).is_true()
	var now := func() -> int: return _clock.now_msec
	_host = HllNetBattle.new(_rig.host_net, now)
	assert_str(_host.attach()).is_empty()
	_clients = []
	for net: HllNet in _rig.client_nets:
		var side := HllNetBattle.new(net, now)
		assert_str(side.attach()).is_empty()
		_clients.append(side)
	if to_night:
		HllNetFixture.to_night(_rig)
		await _rig.wait_frames(3)
	_engine = HllBattleFixture.engine(5, clients + 1)
	var seats: Dictionary = {1: HllNetFixture.seat(0)}
	for i in clients:
		seats[_rig.client_nets[i].local_pid] = HllNetFixture.seat(i + 1)
	assert_str(_host.begin(_engine, seats, &"night_one")).is_empty()


# ---------------------------------------------------------------- setup and pure checks


func test_only_the_host_starts_a_battle_and_only_with_valid_seats() -> void:
	await _battle(1)
	assert_str(_clients[0].begin(_engine, {}, &"x")).is_not_empty()
	assert_str(_host.begin(null, {}, &"x")).is_not_empty()
	assert_str(_host.begin(_engine, {1: &"nobody"}, &"x")).is_not_empty()
	(
		assert_str(_host.begin(_engine, {1: HllNetFixture.seat(0), 2: HllNetFixture.seat(0)}, &"x"))
		. is_not_empty()
	)
	assert_str(_host.begin(_engine, {99: HllNetFixture.seat(0)}, &"x")).is_not_empty()
	assert_str(_host.begin(_engine, {1: HllNetFixture.seat(0)}, &"Bad Id")).is_not_empty()


func test_check_hits_is_exact_about_timing() -> void:
	var chart: Array = [{"beat": 0.0, "lane": 0}, {"beat": 2.0, "lane": 1}]
	(
		assert_str(
			HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 1.0, "w": 1.0}], 2.0)
		)
		. is_empty()
	)
	(
		assert_str(
			HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 1.0 - 0.14, "w": 1.0}], 2.0)
		)
		. is_empty()
	)
	(
		assert_str(
			HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 0.8, "w": 1.0}], 2.0)
		)
		. is_not_empty()
	)
	(
		assert_str(
			HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 1.0, "w": 1.0}], 0.5)
		)
		. is_not_empty()
	)
	(
		assert_str(
			HllNetBattle.check_hits(chart, [{"t": 0.0, "w": 1.0}, {"t": 1.0, "w": 1.0}], 0.8)
		)
		. is_empty()
	)
	(
		assert_str(
			HllNetBattle.check_hits(chart, [{"t": 1.0, "w": 1.0}, {"t": 1.0, "w": 1.0}], 2.0)
		)
		. is_not_empty()
	)
	assert_str(HllNetBattle.check_hits(chart, [], 2.0)).is_not_empty()
	assert_str(HllNetBattle.check_hits([], [], 0.0)).is_empty()


func test_the_battle_domain_refuses_a_damaged_view_on_a_client() -> void:
	await _battle(1)
	var net: HllNet = _rig.client_nets[0]
	var view: HllReplicaClient = net.replication.client
	var good: Dictionary = _rig.host_net.replication.host.data_of(HllNetBattle.DOMAIN)
	assert_str(HllSchema.validate(good, HllNetBattle.view_spec())).is_empty()
	for field: String in ["round", "phase", "fighters", "events", "seats"]:
		var bad: Dictionary = good.duplicate(true)
		bad[field] = "damaged"
		assert_str(HllSchema.validate(bad, HllNetBattle.view_spec())).is_not_empty()
	var extra: Dictionary = good.duplicate(true)
	extra["surprise"] = 1
	assert_str(HllSchema.validate(extra, HllNetBattle.view_spec())).is_not_empty()
	assert_bool(view.has_domain(HllNetBattle.DOMAIN)).is_true()
