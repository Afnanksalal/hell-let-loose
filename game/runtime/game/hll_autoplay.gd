class_name HllAutoplay
extends Node
## Drives a real co-op game by code so two Godot processes can play it with nobody at
## the keyboard. It uses the same public entry points a player does (lobby, story
## choices, house interactions, move menu, lane presses) and prints machine-readable
## lines that start with `COOP `.
##
## Arguments (after `--` on the command line):
##   --auto-host            host a game on 127.0.0.1
##   --auto-join=ADDRESS    join a game
##   --port=N               default 24600
##   --peers=N              host starts once N peers (host included) are ready, default 2
##   --days=N               finish when day N begins, default 2
##   --autoplay             play the loop (otherwise only the lobby is automated)
##   --drop-at-night=SEC    client: quit SEC seconds into the battle
##   --quit-at-night=SEC    host: quit SEC seconds into the battle
##   --expect-host-loss     client: quit 2 seconds after being sent back to the lobby
##   --life                 play the life systems too (HllAutoplayLife)
##   --timeout=SEC          give up and exit with code 3, default 900
##   --seed=N               host: the campaign seed (default random), so the nights repeat
##
## The host saves to user://autoplay_coop_save.json, and the players' own files go to
## user://autoplay_progress.json and user://autoplay_player.json, so no real file is touched.

const DEFAULT_PORT := 24600
const STORY_DELAY_MSEC := 400
const DAY_PLAY_SEC := 6.5
const NOTE_JITTER := 0.05
## How fast the driver walks the baby, in pixels a second (a baby walks 150, rushes 270).
const WALK_SPEED := 260.0
## The way out to the kitchen window and the way back to the crib, around the walls.
const OUT_PATH: Array[Vector2] = [Vector2(900, 320), Vector2(1960, 320), Vector2(2587, 150)]
const HOME_PATH: Array[Vector2] = [Vector2(1960, 320), Vector2(900, 320), Vector2(170, 240)]
const RETRY_SEC := 0.5
const MAX_JOIN_TRIES := 40

var game: HllGame
var port: int = DEFAULT_PORT
var address: String = ""
var is_host: bool = false
var wanted_peers: int = 2
var target_day: int = 2
var play: bool = false
var drop_after: float = -1.0
var quit_after: float = -1.0
var expect_host_loss: bool = false
## The life part of the driver, or null without `--life`.
var life: HllAutoplayLife = null

var _rng := RandomNumberGenerator.new()
var _started: bool = false
var _finished: bool = false
var _join_tries: int = 0
var _story_seen: int = -1
var _story_since: int = 0
var _day_since: int = 0
var _results_since: int = 0
var _jitter: Dictionary = {}
var _battle_since: int = -1
## Runner instance id -> the events still to offer.
var _sequence_logs: Dictionary = {}
var _delta: float = 0.0
## The things the baby uses by day, in order, and how far it got.
## No mischief: the day stays calm, so the parent sleeps through the escape.
var _day_plan: Array[StringName] = [&"blanket", &"blanket"]
var _day_step: int = 0
## The days this driver has seen begin (the day number it prints and counts to `--days`).
var _days_begun: int = 0
var _path_step: int = 0


static func wants(args: PackedStringArray) -> bool:
	for arg in args:
		if arg == "--auto-host" or arg.begins_with("--auto-join"):
			return true
	return false


static func _value(args: PackedStringArray, key: String, fallback: String) -> String:
	for arg in args:
		if arg.begins_with(key + "="):
			return arg.trim_prefix(key + "=")
	return fallback


func run(p_game: HllGame, args: PackedStringArray) -> void:
	game = p_game
	_rng.randomize()
	is_host = "--auto-host" in args
	address = _value(args, "--auto-join", "127.0.0.1")
	port = int(_value(args, "--port", str(DEFAULT_PORT)))
	wanted_peers = int(_value(args, "--peers", "2"))
	target_day = int(_value(args, "--days", "2"))
	play = "--autoplay" in args
	drop_after = float(_value(args, "--drop-at-night", "-1"))
	quit_after = float(_value(args, "--quit-at-night", "-1"))
	expect_host_loss = "--expect-host-loss" in args
	if "--life" in args:
		life = HllAutoplayLife.new(game, is_host)
	game.coop_seed = int(_value(args, "--seed", "-1"))
	game.coop_save_path = "user://autoplay_coop_save.json"
	game.growth.personal_path = "user://autoplay_progress.json"
	game.growth.player_path = "user://autoplay_player.json"
	get_tree().create_timer(float(_value(args, "--timeout", "900"))).timeout.connect(_on_timeout)
	_hook_logging()
	game.open_lobby()
	Net.local_name = "Host" if is_host else "Guest%d" % (randi() % 90 + 10)
	if is_host:
		Net.bind_address = "127.0.0.1"
		var err := Net.host(port)
		if err != OK:
			_fail("host failed: %s" % error_string(err))
			return
		print("COOP hosting port=%d" % port)
	else:
		_try_join()


func _try_join() -> void:
	_join_tries += 1
	var err := Net.join(address, port)
	if err != OK:
		_fail("join failed: %s" % error_string(err))


func _hook_logging() -> void:
	game.story_shown.connect(func(s: HllStorylet) -> void: print("COOP story id=%s" % s.id))
	game.phase_entered.connect(_on_phase_entered)
	game.results_shown.connect(_on_results)
	game.battle_started.connect(_on_battle_started)
	game.lobby_opened.connect(_on_lobby_opened)
	Net.peer_left.connect(func(id: int) -> void: print("COOP peer_left id=%d" % id))
	Net.connection_failed.connect(_on_connection_failed)
	Net.state_event.connect(
		func(kind: StringName, payload: Dictionary) -> void:
			if kind == &"cheer":
				print("COOP cheer bonus=%.3f" % float(payload.get("bonus", 0.0)))
	)
	Net.state_event.connect(
		func(kind: StringName, payload: Dictionary) -> void:
			if kind == HllNetBattle.KIND or kind == HllNetBattle.SEQUENCE_KIND:
				print(
					(
						"COOP act pid=%d seat=%s acc=%.3f kind=%s"
						% [
							payload["pid"],
							payload["seat"],
							float(payload["accuracy"]),
							payload.get("kind", HllRhythmSequence.KIND),
						]
					)
				)
	)
	Net.action_rejected.connect(
		func(kind: StringName, why: String) -> void:
			print("COOP action_rejected kind=%s reason=%s" % [kind, why])
	)


# --- logging -----------------------------------------------------------------


func _on_phase_entered(next: Phase.Id) -> void:
	if next == Phase.Id.DAY:
		_days_begun += 1
	var day := _days_begun
	print("COOP phase=%s day=%d peers=%d" % [Phase.label(next).to_upper(), day, Net.peers.size()])
	if life != null and next == Phase.Id.DAY:
		life.prepare()
	if next == Phase.Id.DAY and day >= target_day and not _finished:
		_finished = true
		print("COOP done day=%d" % day)
		if life != null:
			get_tree().create_timer(1.0).timeout.connect(life.finish)
		get_tree().create_timer(2.0).timeout.connect(get_tree().quit)
	_day_step = 0
	_path_step = 0
	_day_since = Time.get_ticks_msec()


func _on_results(summary: Dictionary) -> void:
	_results_since = Time.get_ticks_msec()
	if life != null:
		life.drive_morning(summary)
	var plain := {}
	for key: Variant in game.campaign.qualities:
		plain[str(key)] = game.campaign.qualities[key]
	var text := JSON.stringify(plain, "", true)
	print(
		(
			"COOP final day=%d night=%s qhash=%d q=%s"
			% [summary["day"], summary["night"], text.hash(), text]
		)
	)
	# What the night paid, as this peer sees it: the host's own, or the replicated copy.
	var paid := game.desk.progress_view().to_dict()
	var paid_hash := JSON.stringify(paid, "", true).hash()
	print("COOP growth hash=%d balances=%s" % [paid_hash, paid["balances"]])


func _on_battle_started() -> void:
	_battle_since = Time.get_ticks_msec()
	if life != null and is_host:
		var battle := game.battle
		battle.finished.connect(func(_won: bool) -> void: life.report_battle(battle.engine))
	var foe := game.battle.foe if game.battle != null else null
	if foe != null:
		print("COOP foe id=%s boss=%s" % [foe.enemy.id, foe.is_boss()])
	var delay := quit_after if is_host else drop_after
	if delay >= 0.0:
		get_tree().create_timer(delay).timeout.connect(_leave_now)


func _leave_now() -> void:
	print("COOP leaving the game on purpose")
	get_tree().quit()


func _on_lobby_opened(message: String) -> void:
	if message == "":
		return
	print("COOP lobby message=%s" % message)
	if expect_host_loss:
		get_tree().create_timer(2.0).timeout.connect(get_tree().quit)


func _on_connection_failed() -> void:
	if _join_tries >= MAX_JOIN_TRIES:
		_fail("could not reach the host")
		return
	get_tree().create_timer(RETRY_SEC).timeout.connect(_try_join)


func _on_timeout() -> void:
	print("COOP timeout")
	get_tree().quit(3)


func _fail(reason: String) -> void:
	push_error("COOP failed: %s" % reason)
	print("COOP failed reason=%s" % reason)
	get_tree().quit(1)


# --- driving the game ----------------------------------------------------------


func _process(delta: float) -> void:
	_delta = delta
	if not game.in_game:
		_drive_lobby()
		return
	if not play:
		return
	_drive_story()
	match game.phase:
		Phase.Id.DAY:
			_drive_day()
		Phase.Id.BEDTIME:
			_drive_bedtime()
		Phase.Id.NIGHT:
			_drive_night()
		Phase.Id.MORNING:
			_drive_dawn()
		Phase.Id.RESULT:
			_drive_morning()


func _drive_lobby() -> void:
	if is_host:
		if _started or Net.peers.size() < wanted_peers:
			return
		for id: int in Net.peers:
			if id != HllNet.HOST_ID and not bool(Net.peers[id]["ready"]):
				return
		_started = true
		print("COOP starting peers=%d" % Net.peers.size())
		Session.start(HllAutoplayLife.LATER_DAY if life != null else 0)
		Net.broadcast_event(&"start_game")
	elif Net.mode == HllNet.Mode.CLIENT and Net.peers.has(Net.local_id()) and not _started:
		_started = true
		print("COOP joined id=%d" % Net.local_id())
		Net.replication.client.refused.connect(
			func(why: String) -> void: print("COOP replica_refused reason=%s" % why)
		)
		Net.set_ready(true)


func _drive_story() -> void:
	if game.current_story == null:
		return
	if _story_seen != game._story_serial:
		_story_seen = game._story_serial
		_story_since = Time.get_ticks_msec()
		return
	if Time.get_ticks_msec() - _story_since >= STORY_DELAY_MSEC:
		_story_since = Time.get_ticks_msec()
		# The last choice is the careful one in the shipped stories, so the babies keep
		# suspicion low enough to get out of bed and play the night.
		var shown: Array = game._offer.get("choices", [])
		game.choose(maxi(shown.size() - 1, 0))


func _house_ready(mode: HllHousehold.Mode) -> bool:
	var house := game.household
	return (
		house != null
		and game.current_story == null
		and house.mode == mode
		and house.process_mode != Node.PROCESS_MODE_DISABLED
	)


## Walks the baby toward `target` no faster than a baby runs. Returns true once there.
## Walks the baby along points, from the first one it has not reached yet. Returns true at
## the last one. The progress starts again at each phase.
func _walk_path(points: Array[Vector2]) -> bool:
	while _path_step < points.size() and _walk_to(points[_path_step]):
		_path_step += 1
	return _path_step >= points.size()


func _walk_to(target: Vector2) -> bool:
	var house := game.household
	house.baby.position = house.baby.position.move_toward(target, WALK_SPEED * _delta)
	return house.baby.position.distance_to(target) < 8.0


## Walks to the things of the day plan and uses each, waits long enough for suspicion to
## start fading, then ends the day.
func _drive_day() -> void:
	if not _house_ready(HllHousehold.Mode.DAY):
		return
	var house := game.household
	if _day_step < _day_plan.size():
		var kind := _day_plan[_day_step]
		if _walk_to(house.position_of(kind)):
			house.interact_with(kind)
			_day_step += 1
			if _day_step == _day_plan.size():
				_day_since = Time.get_ticks_msec()
				print("COOP house actions done")
	elif life != null and not life.drive_day(_walk_to):
		_day_since = Time.get_ticks_msec()
	elif life != null and not life.day_may_end(_waited()):
		return
	elif _waited() >= DAY_PLAY_SEC:
		house.time_left = 0.0


func _waited() -> float:
	return float(Time.get_ticks_msec() - _day_since) / 1000.0


## Waits in the crib while the baby climbs out, then walks to the window.
func _drive_bedtime() -> void:
	if not _house_ready(HllHousehold.Mode.BEDTIME):
		return
	var house := game.household
	if not house.escaped.is_connected(_on_escaped):
		house.escaped.connect(_on_escaped)
	if not house.baby.input_enabled:
		return
	_walk_path(OUT_PATH)


func _on_escaped(success: bool) -> void:
	var stage: int = int(game.household.link.view.get("stage", -1))
	print("COOP bedtime escaped=%s stage=%d" % [success, stage])


## Walks back to the crib and climbs in.
func _drive_dawn() -> void:
	if not _house_ready(HllHousehold.Mode.DAWN):
		_drive_morning()
		return
	if _walk_path(HOME_PATH):
		game.household.interact_with(&"crib")


func _drive_night() -> void:
	var battle := game.battle
	if battle == null:
		return
	var menu: HllMoveMenu = battle._menu
	if life != null and life.drive_night(menu):
		return
	if menu.is_open:
		for entry: Dictionary in menu.entries:
			if entry["usable"] and entry.has("move"):
				menu.close()
				menu.picked.emit(entry)
				break
	if battle._in_chart:
		_play_notes(battle)
	_play_sequence(battle)


## Plays a fight sequence the battle opened: builds a very good player's log once, then
## offers each event when the runner's time reaches it.
func _play_sequence(battle: HllBattle) -> void:
	var runner := battle.get_node_or_null("SequenceRunner") as HllSequenceRunner
	if runner == null or not runner.is_playing():
		return
	var key := runner.get_instance_id()
	if not _sequence_logs.has(key):
		_sequence_logs[key] = HllSequenceAutoplayer.perfect_log(runner.sequence)
	var log: Array = _sequence_logs[key]
	while not log.is_empty() and float(log[0]["t"]) <= runner.now():
		runner.offer(log.pop_front())


## Presses each note near its time, a little early or late.
func _play_notes(battle: HllBattle) -> void:
	var run: HllChartRun = battle._run
	var now: float = battle._clock.now()
	for i in run.times.size():
		if run.grades[i] != HllChartRun.PENDING:
			continue
		var key := "%d:%d" % [run.get_instance_id(), i]
		if not _jitter.has(key):
			_jitter[key] = _rng.randf_range(-NOTE_JITTER, NOTE_JITTER)
		if now >= run.times[i] + float(_jitter[key]):
			var press := InputEventAction.new()
			press.action = battle._lane_action(run.lanes[i])
			press.pressed = true
			battle._input(press)


func _drive_morning() -> void:
	if game.results == null or Time.get_ticks_msec() - _results_since < 800:
		return
	if game.results.next_button.visible:
		_results_since = Time.get_ticks_msec() + 5000
		game.results.next_button.pressed.emit()
