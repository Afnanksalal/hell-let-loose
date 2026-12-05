class_name HllBattle
extends Node2D
## One rhythm battle. Pick a move, play its chart, see the result. Enemy turns
## are defended with a chart too, so every turn is played.
##
## Usage: add battle.tscn to the tree, then
##   battle.start(campaign_state, party, &"sock_monster", options)
## party: [{id, name, max_hp, moves: [move ids or HllMove], onesie, skin}]
## options (all optional):
##   memory: HllMemory, used moves are reinforced with memory.use()
##   net, session, owners: co-op. owners maps a party id to the peer that plays it.
## Emits finished(won) and writes night_won / night_lost on the CampaignState.
## Run battle.tscn on its own for a demo against the sock monster.
##
## Co-op: the host runs the battle and resolves every move. Clients mirror it.
## Every peer plays every chart at the same time and submits a hit log through
## HllSession; a baby's own player decides its move and its accuracy.

signal finished(won: bool)
signal inbox_changed
signal move_ready
signal scores_ready

const LEAD_IN_BEATS := 4.0
const TAIL_SEC := 0.35
const EVENT_PAUSE := 0.45
const BATTLE_MUSIC := &"battle_01"
## Co-op: seconds the host waits for a player to pick a move.
const MOVE_TIMEOUT_SEC := 40.0
## Co-op: seconds after a chart before slow peers are auto-scored.
const SCORE_TIMEOUT_SEC := 6.0
## Co-op: a baby's own accuracy at or above this counts as a crit.
const COOP_CRIT_ACCURACY := 0.92
const DEMO_PARTY: Array[Dictionary] = [
	{
		"id": &"ana",
		"name": "Ana",
		"max_hp": 70,
		"onesie": 0,
		"skin": 1,
		"moves": [&"tantrum_wail", &"diaper_bomb", &"binky_blast", &"nap_shield"],
	},
	{
		"id": &"bo",
		"name": "Bo",
		"max_hp": 64,
		"onesie": 1,
		"skin": 2,
		"moves": [&"teething_chomp", &"rattle_rush", &"spit_up_splash", &"cuddle_heal"],
	},
]

var campaign: CampaignState
var state: Dictionary = {}
var enemy: HllEnemy
var rng := RandomNumberGenerator.new()
var memory: HllMemory
var net: HllNet
var session: HllSession
var owners: Dictionary = {}
var coop: bool = false

var _defs: Dictionary = {}
var _party_moves: Dictionary = {}
var _run: HllChartRun
var _in_chart: bool = false
var _started: bool = false
var _shake: float = 0.0
var _last_enemy_move: StringName = &""
var _sfx: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _turn_counter: int = 0
var _awaiting: StringName = &""
var _pick: Dictionary = {}
var _inbox: Array[Dictionary] = []
var _scores: Dictionary = {}
var _ask_serial: int = 0

@onready var _world: Node2D = $World
@onready var _stage: HllBattleStage = $World/Stage
@onready var _highway: HllNoteHighway = $World/Highway
@onready var _menu: HllMoveMenu = $Menu
@onready var _clock: HllBattleClock = $Clock


func _ready() -> void:
	_build_sfx()
	_menu.visible = false
	_highway.visible = false
	# Standalone demo: if nobody calls start() right away, run the sock monster.
	await get_tree().process_frame
	if not _started:
		_start_demo()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


## Begins the battle. Call after the node is in the tree.
func start(
	campaign_state: CampaignState, party: Array, enemy_id: StringName, options: Dictionary = {}
) -> void:
	if not is_node_ready():
		await ready
	_started = true
	campaign = campaign_state
	memory = options.get("memory")
	owners = options.get("owners", {})
	net = options.get("net")
	session = options.get("session")
	coop = (
		net != null
		and session != null
		and net.mode != HllNet.Mode.OFFLINE
		and not owners.is_empty()
	)
	enemy = HllBattleData.enemy(enemy_id)
	_defs = HllBattleData.statuses()
	rng.randomize()
	var looks := {}
	for member: Dictionary in party:
		var id: StringName = member["id"]
		var moves: Array[HllMove] = []
		for entry: Variant in member.get("moves", []):
			moves.append(entry if entry is HllMove else HllBattleData.move(entry))
		_party_moves[id] = moves
		looks[id] = {"onesie": member.get("onesie", 0), "skin": member.get("skin", 0)}
	state = HllBattleResolver.make_state(party, enemy)
	_stage.setup(state, enemy, _defs, looks)
	_start_music()
	if coop:
		net.state_event.connect(_on_net_event)
		session.turn_resolved.connect(_on_turn_resolved)
		net.register_handler(&"battle_move", _on_move_request)
	if coop and not net.is_host():
		_run_client()
	else:
		_run_battle()


func _start_demo() -> void:
	var demo := CampaignState.new()
	demo.set_q(&"mem_nap_shield", 0.1)  # shows a forgotten card
	finished.connect(_demo_replay)
	start(demo, DEMO_PARTY, &"sock_monster")


func _demo_replay(_won: bool) -> void:
	_stage.caption("Press Space to fight again", 99.0)
	while not Input.is_action_just_pressed(&"confirm"):
		await get_tree().process_frame
	get_tree().reload_current_scene()


func _process(delta: float) -> void:
	_shake = maxf(0.0, _shake - delta * 2.5)
	var amount := _shake * _shake * 22.0
	_world.position = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * amount
	if _in_chart:
		for index in _run.update(_clock.now()):
			_judged(HllRhythmJudge.Grade.MISS, _run.lanes[index])


func _input(event: InputEvent) -> void:
	if not _in_chart or event.is_echo():
		return
	for lane in 4:
		if event.is_action_pressed(_lane_action(lane)):
			_highway.flash_lane(lane)
			var hit := _run.press(lane, _clock.now())
			if not hit.is_empty():
				_judged(hit["grade"], lane)


func _lane_action(lane: int) -> StringName:
	return [&"lane_left", &"lane_down", &"lane_up", &"lane_right"][lane]


func _start_music() -> void:
	var audio := get_node_or_null("/root/Audio") as HllAudio
	if audio != null:
		audio.play_music(BATTLE_MUSIC, 0.5)


# --- host and solo flow -----------------------------------------------------


func _run_battle() -> void:
	_stage.show_banner("")
	_stage.caption("%s appears!" % enemy.display_name, 2.0)
	await _wait(1.4)
	while state["outcome"] == &"":
		var step := HllBattleResolver.advance(state)
		state = step["state"]
		_stage.state = state
		var id: StringName = step["actor_id"]
		if id == &"":
			break
		await _take_turn(id)
	await _finish()


func _take_turn(id: StringName) -> void:
	_stage.active_id = id
	var upkeep := HllBattleResolver.begin_turn(state, id, _defs)
	state = upkeep["state"]
	_stage.state = state
	_broadcast(&"battle_upkeep", {"actor": id, "state": state, "events": upkeep["events"]})
	await _show_events(upkeep["events"])
	if state["actors"][id]["hp"] <= 0 or state["outcome"] != &"":
		return
	if state["actors"][id]["side"] == &"party":
		await _player_turn(id)
	else:
		await _enemy_turn(id)


func _player_turn(id: StringName) -> void:
	var entries := _entries_for(id)
	var who: String = state["actors"][id]["name"]
	if not _any_usable(entries):
		_stage.popup("Forgot every move!", _stage.actor_pos(id), Palette.MISS)
		await _wait(1.0)
		return
	var pick: Dictionary = await _choose_move(id, entries, who)
	var move: HllMove = pick["move"]
	_stage.caption("%s uses %s!" % [who, move.display_name], 2.0)
	var result := await _play_chart(move, "PLAY IT!", false, pick["turn_id"])
	var accuracy: float = result["accuracy"]
	var crit: bool = result["crit"]
	if coop:
		var scores := await _await_scores(pick["turn_id"])
		accuracy = float(scores.get(owners[id], HllSession.AUTO_SCORE))
		crit = accuracy >= COOP_CRIT_ACCURACY
	_stage.set_pose(id, &"attack", 0.9)
	var out := HllBattleResolver.resolve_move(
		state, id, pick["target"], move, accuracy, _defs, {"crit": crit, "rng": rng}
	)
	state = out["state"]
	_stage.state = state
	_broadcast(&"battle_result", {"state": state, "events": out["events"]})
	await _show_events(out["events"])


## Returns {move, turn_id, target}. Solo asks the local menu; co-op asks the
## baby's owner through the host.
func _choose_move(id: StringName, entries: Array[Dictionary], who: String) -> Dictionary:
	if not coop:
		_menu.open(entries, who)
		var chosen: HllMove = await _menu.chosen
		if memory != null:
			memory.use(chosen.id, campaign)
		return {
			"move": chosen,
			"turn_id": _next_turn_id(),
			"target": HllBattleResolver.pick_target(state, id, chosen, rng),
		}
	_awaiting = id
	_pick = {}
	_ask_owner(id, entries, who)
	get_tree().create_timer(MOVE_TIMEOUT_SEC).timeout.connect(_auto_pick.bind(id, entries))
	await move_ready
	return _pick


func _enemy_turn(id: StringName) -> void:
	var move := _pick_enemy_move()
	var target := HllBattleResolver.pick_target(state, id, move, rng)
	var turn_id := _next_turn_id()
	var who: String = state["actors"][target]["name"]
	if coop:
		session.begin_turn(turn_id, HllBattleData.chart_for(move, turn_id).size())
		_broadcast(
			&"battle_enemy", {"actor": id, "move": move.id, "target": target, "turn_id": turn_id}
		)
	_stage.caption("%s uses %s on %s!" % [enemy.display_name, move.display_name, who], 2.0)
	await _wait(0.9)
	var result := await _play_chart(move, "DEFEND!", true, turn_id)
	var accuracy: float = result["accuracy"]
	if coop:
		var scores := await _await_scores(turn_id)
		accuracy = _mean(scores.values())
	_stage.set_pose(id, &"attack", 0.9)
	var out := HllBattleResolver.resolve_move(
		state, id, target, move, accuracy, _defs, {"defended": true, "rng": rng}
	)
	state = out["state"]
	_stage.state = state
	_broadcast(&"battle_result", {"state": state, "events": out["events"]})
	await _show_events(out["events"])


func _pick_enemy_move() -> HllMove:
	var pool: Array[HllMove] = []
	for move in enemy.moves:
		if move.id != _last_enemy_move:
			pool.append(move)
	var move: HllMove = pool[rng.randi_range(0, pool.size() - 1)]
	_last_enemy_move = move.id
	return move


func _entries_for(id: StringName) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for move: HllMove in _party_moves[id]:
		entries.append(
			{"move": move, "usable": not HllBattleResolver.is_forgotten(campaign, move.id)}
		)
	return entries


func _any_usable(entries: Array[Dictionary]) -> bool:
	for entry in entries:
		if entry["usable"]:
			return true
	return false


func _next_turn_id() -> int:
	_turn_counter += 1
	return int(campaign.day_index) * 1000 + _turn_counter


func _mean(values: Array) -> float:
	if values.is_empty():
		return HllSession.AUTO_SCORE
	var total := 0.0
	for v: Variant in values:
		total += float(v)
	return total / values.size()


func _finish() -> void:
	var won: bool = state["outcome"] == &"won"
	campaign.set_q(&"night_won", won)
	campaign.set_q(&"night_lost", not won)
	campaign.log_event(&"battle", enemy.id, {"won": won})
	_broadcast(&"battle_end", {"won": won, "state": state})
	await _end_scene(won)


func _end_scene(won: bool) -> void:
	_stage.active_id = &""
	_stage.finale = &"won" if won else &"lost"
	_stage.show_banner("VICTORY!" if won else "NAP TIME...")
	_shake = 0.6 if won else 0.2
	await _wait(2.0)
	finished.emit(won)


# --- charts -----------------------------------------------------------------


## Plays one chart. Returns the run result plus {hit_log}.
func _play_chart(move: HllMove, label: String, defend: bool, turn_id: int) -> Dictionary:
	_run = HllChartRun.new(
		HllBattleData.chart_for(move, turn_id), HllBattleClock.seconds_per_beat(), LEAD_IN_BEATS
	)
	_highway.begin(_run, _clock, "%s  %s" % [label, move.display_name], defend)
	_clock.start()
	_in_chart = true
	while not _run.is_finished() or _clock.now() < _run.last_note_time() + TAIL_SEC:
		await get_tree().process_frame
	_in_chart = false
	_clock.stop()
	_highway.finish()
	var result := _run.result()
	result["hit_log"] = _run.hit_log()
	var grade_word := (
		"PERFECT RUN!" if result["crit"] else ("FULL COMBO!" if result["full_combo"] else "")
	)
	if grade_word != "" and not defend:
		_stage.popup(grade_word, Vector2(480, 150), Palette.PERFECT, 40)
	if coop:
		session.submit_score(turn_id, result["accuracy"], result["hit_log"])
	await _wait(0.35)
	return result


func _judged(grade: int, lane: int) -> void:
	_highway.on_judged(grade, lane)
	_play(&"miss" if grade == HllRhythmJudge.Grade.MISS else StringName("hit%d" % grade))
	if grade == HllRhythmJudge.Grade.MISS and _highway.defending:
		_shake = maxf(_shake, 0.25)


# --- co-op: host side --------------------------------------------------------


func _broadcast(kind: StringName, payload: Dictionary) -> void:
	if coop and net.is_host():
		net.broadcast_event(kind, payload)


func _owner_of(id: StringName) -> int:
	return int(owners.get(id, -1))


## Opens the move menu for the local owner, or tells everyone else who is choosing.
func _ask_owner(id: StringName, entries: Array[Dictionary], who: String) -> void:
	if _owner_of(id) != net.local_id():
		_stage.caption("%s is choosing a move..." % who, MOVE_TIMEOUT_SEC)
		return
	_ask_serial += 1
	var serial := _ask_serial
	_menu.open(entries, who)
	var chosen: HllMove = await _menu.chosen
	if serial != _ask_serial:
		return
	net.request_action(&"battle_move", {"actor": id, "move": chosen.id})


## Host handler for a player's move request.
func _on_move_request(sender: int, payload: Dictionary) -> bool:
	var id := StringName(payload.get("actor", ""))
	if _awaiting == &"" or id != _awaiting or _owner_of(id) != sender:
		return false
	var move: HllMove = null
	for candidate: HllMove in _party_moves.get(id, []):
		if candidate.id == StringName(payload.get("move", "")):
			move = candidate
	if move == null or HllBattleResolver.is_forgotten(campaign, move.id):
		return false
	var fresh := _make_pick(id, move)
	payload.clear()
	payload.merge(fresh)
	return true


## Opens the scoring turn and builds the event payload for a chosen move.
func _make_pick(id: StringName, move: HllMove) -> Dictionary:
	_awaiting = &""
	if memory != null:
		memory.use(move.id, campaign)
	var turn_id := _next_turn_id()
	session.begin_turn(turn_id, HllBattleData.chart_for(move, turn_id).size())
	return {
		"actor": id,
		"move": move.id,
		"turn_id": turn_id,
		"target": HllBattleResolver.pick_target(state, id, move, rng),
	}


## A player who never answers gets the first move they can still use.
func _auto_pick(id: StringName, entries: Array[Dictionary]) -> void:
	if _awaiting != id:
		return
	for entry in entries:
		if entry["usable"]:
			net.broadcast_event(&"battle_move", _make_pick(id, entry["move"]))
			return


func _await_scores(turn_id: int) -> Dictionary:
	get_tree().create_timer(SCORE_TIMEOUT_SEC).timeout.connect(session.end_turn.bind(turn_id))
	while not _scores.has(turn_id):
		await scores_ready
	return _scores[turn_id]


func _on_turn_resolved(turn_id: int, scores: Dictionary) -> void:
	_scores[turn_id] = scores
	scores_ready.emit()


# --- co-op: events on every peer ----------------------------------------------


func _on_net_event(kind: StringName, payload: Dictionary) -> void:
	if not String(kind).begins_with("battle_"):
		return
	if net.is_host():
		# The host drives; it only needs to hear the move it asked its players for.
		if kind == &"battle_move":
			var move := HllBattleData.move(StringName(payload["move"]))
			_pick = {"move": move, "turn_id": payload["turn_id"], "target": payload["target"]}
			_ask_serial += 1
			_menu.close()
			move_ready.emit()
		return
	_inbox.append({"kind": kind, "payload": payload})
	inbox_changed.emit()


func _next_event() -> Dictionary:
	while _inbox.is_empty():
		await inbox_changed
	return _inbox.pop_front()


## Client loop: show what the host resolved, play along with every chart.
func _run_client() -> void:
	_stage.show_banner("")
	_stage.caption("%s appears!" % enemy.display_name, 2.0)
	while true:
		var ev := await _next_event()
		var payload: Dictionary = ev["payload"]
		match ev["kind"]:
			&"battle_upkeep":
				await _client_upkeep(payload)
			&"battle_move":
				var move := HllBattleData.move(StringName(payload["move"]))
				_ask_serial += 1
				_menu.close()
				var who: String = state["actors"][payload["actor"]]["name"]
				_stage.caption("%s uses %s!" % [who, move.display_name], 2.0)
				await _play_chart(move, "PLAY IT!", false, int(payload["turn_id"]))
			&"battle_enemy":
				var move := HllBattleData.move(StringName(payload["move"]))
				var who: String = state["actors"][payload["target"]]["name"]
				_stage.caption(
					"%s uses %s on %s!" % [enemy.display_name, move.display_name, who], 2.0
				)
				await _wait(0.9)
				await _play_chart(move, "DEFEND!", true, int(payload["turn_id"]))
			&"battle_result":
				state = payload["state"]
				_stage.state = state
				await _show_events(payload["events"])
			&"battle_end":
				state = payload["state"]
				_stage.state = state
				await _end_scene(bool(payload["won"]))
				return


func _client_upkeep(payload: Dictionary) -> void:
	var id: StringName = payload["actor"]
	state = payload["state"]
	_stage.state = state
	_stage.active_id = id
	await _show_events(payload["events"])
	if state["actors"][id]["side"] != &"party" or state["actors"][id]["hp"] <= 0:
		return
	var entries := _entries_for(id)
	if _any_usable(entries):
		_ask_owner(id, entries, state["actors"][id]["name"])


# --- juice and sound -------------------------------------------------------


func _show_events(events: Array) -> void:
	for ev: Dictionary in events:
		var target: StringName = ev["target"]
		var pos := _stage.actor_pos(target)
		match ev["type"]:
			&"damage", &"tick_damage":
				var big: float = clampf(float(ev["amount"]) / 30.0, 0.15, 1.0)
				_stage.hit_actor(target)
				_stage.popup("-%d" % ev["amount"], pos, Palette.DAY_ACCENT, int(26 + 24 * big))
				_shake = maxf(_shake, 0.3 + 0.6 * big)
				_play(&"damage")
			&"crit":
				_stage.crit_fx(target)
				_stage.popup("CRIT!", pos + Vector2(0, -50), Palette.PERFECT, 44)
				_play(&"crit")
				await _hit_stop(0.14)
			&"weakness":
				_stage.popup("Weak spot!", pos + Vector2(0, -30), Palette.GOOD, 26)
			&"heal", &"tick_heal":
				if ev["amount"] > 0:
					_stage.heal_fx(target)
					_stage.popup("+%d" % ev["amount"], pos, Palette.GOOD, 34)
					_play(&"heal")
			&"status_applied":
				_stage.popup(
					_defs[ev["ref"]].display_name + "!",
					pos + Vector2(0, -20),
					HllBattleStage.STATUS_COLORS[ev["ref"]],
					28
				)
			&"status_expired":
				_stage.popup(_defs[ev["ref"]].display_name + " wore off", pos, Palette.OK, 20)
			&"downed":
				_stage.popup("Down!", pos, Palette.MISS, 36)
			_:
				continue
		await _wait(EVENT_PAUSE)
	await _wait(0.3)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _hit_stop(seconds: float) -> void:
	Engine.time_scale = 0.05
	_shake = 1.0
	await get_tree().create_timer(seconds, true, false, true).timeout
	Engine.time_scale = 1.0


func _build_sfx() -> void:
	_sfx = {
		&"hit3": HllSynth.tone(1046.0, 0.14, 0.5, 5.0, 0.0, 0.5),
		&"hit2": HllSynth.tone(784.0, 0.12, 0.45, 6.0),
		&"hit1": HllSynth.tone(523.0, 0.1, 0.4, 7.0),
		&"miss": HllSynth.tone(140.0, 0.16, 0.5, 7.0, 0.35, -0.4),
		&"damage": HllSynth.tone(110.0, 0.22, 0.7, 6.0, 0.3, -0.5),
		&"heal": HllSynth.tone(660.0, 0.35, 0.4, 3.0, 0.0, 0.8),
		&"crit": HllSynth.tone(220.0, 0.4, 0.7, 3.5, 0.2, 1.5),
	}
	for i in 6:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_players.append(player)


func _play(id: StringName) -> void:
	for player in _players:
		if not player.playing:
			player.stream = _sfx[id]
			player.play()
			return
