class_name HllBattle
extends Node2D
## One rhythm battle. Pick a move, play its chart, see the result. Enemy turns
## are defended with a chart too, so every turn is played.
##
## Usage: add battle.tscn to the tree, then
##   battle.start(campaign_state, party, &"sock_monster")
## party: [{id, name, max_hp, moves: [move ids or HllMove], onesie, skin}]
## Emits finished(won) and writes night_won / night_lost on the CampaignState.
## Run battle.tscn on its own for a demo against the sock monster.

signal finished(won: bool)

const LEAD_IN_BEATS := 4.0
const TAIL_SEC := 0.35
const EVENT_PAUSE := 0.45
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

var _defs: Dictionary = {}
var _party_moves: Dictionary = {}
var _run: HllChartRun
var _in_chart: bool = false
var _started: bool = false
var _shake: float = 0.0
var _last_enemy_move: StringName = &""
var _sfx: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []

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
func start(campaign_state: CampaignState, party: Array, enemy_id: StringName) -> void:
	if not is_node_ready():
		await ready
	_started = true
	campaign = campaign_state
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


# --- flow ------------------------------------------------------------------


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
	await _show_events(upkeep["events"])
	if state["actors"][id]["hp"] <= 0 or state["outcome"] != &"":
		return
	if state["actors"][id]["side"] == &"party":
		await _player_turn(id)
	else:
		await _enemy_turn(id)


func _player_turn(id: StringName) -> void:
	var entries: Array[Dictionary] = []
	var any_usable := false
	for move: HllMove in _party_moves[id]:
		var usable := not HllBattleResolver.is_forgotten(campaign, move.id)
		any_usable = any_usable or usable
		entries.append({"move": move, "usable": usable})
	var who: String = state["actors"][id]["name"]
	if not any_usable:
		_stage.popup("Forgot every move!", _stage.actor_pos(id), Palette.MISS)
		await _wait(1.0)
		return
	_menu.open(entries, who)
	var move: HllMove = await _menu.chosen
	var target := HllBattleResolver.pick_target(state, id, move, rng)
	_stage.caption("%s uses %s!" % [who, move.display_name], 2.0)
	var result := await _play_chart(move, "PLAY IT!", false)
	var out := HllBattleResolver.resolve_move(
		state, id, target, move, result["accuracy"], _defs, {"crit": result["crit"], "rng": rng}
	)
	state = out["state"]
	_stage.state = state
	await _show_events(out["events"])


func _enemy_turn(id: StringName) -> void:
	var move := _pick_enemy_move()
	var target := HllBattleResolver.pick_target(state, id, move, rng)
	var who: String = state["actors"][target]["name"]
	_stage.caption("%s uses %s on %s!" % [enemy.display_name, move.display_name, who], 2.0)
	await _wait(0.9)
	var result := await _play_chart(move, "DEFEND!", true)
	var out := HllBattleResolver.resolve_move(
		state, id, target, move, result["accuracy"], _defs, {"defended": true, "rng": rng}
	)
	state = out["state"]
	_stage.state = state
	await _show_events(out["events"])


func _pick_enemy_move() -> HllMove:
	var pool: Array[HllMove] = []
	for move in enemy.moves:
		if move.id != _last_enemy_move:
			pool.append(move)
	var move: HllMove = pool[rng.randi_range(0, pool.size() - 1)]
	_last_enemy_move = move.id
	return move


func _play_chart(move: HllMove, label: String, defend: bool) -> Dictionary:
	_run = HllChartRun.new(move.chart, HllBattleClock.seconds_per_beat(), LEAD_IN_BEATS)
	_highway.begin(_run, _clock, "%s  %s" % [label, move.display_name], defend)
	_clock.start()
	_in_chart = true
	while not _run.is_finished() or _clock.now() < _run.last_note_time() + TAIL_SEC:
		await get_tree().process_frame
	_in_chart = false
	_clock.stop()
	_highway.finish()
	var result := _run.result()
	var grade_word := (
		"PERFECT RUN!" if result["crit"] else ("FULL COMBO!" if result["full_combo"] else "")
	)
	if grade_word != "" and not defend:
		_stage.popup(grade_word, Vector2(480, 150), Palette.PERFECT, 40)
	await _wait(0.35)
	return result


func _judged(grade: int, lane: int) -> void:
	_highway.on_judged(grade, lane)
	_play(&"miss" if grade == HllRhythmJudge.Grade.MISS else &"hit%d" % grade)
	if grade == HllRhythmJudge.Grade.MISS and _highway.defending:
		_shake = maxf(_shake, 0.25)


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
				_stage.popup("CRIT!", pos + Vector2(0, -50), Palette.PERFECT, 44)
				_play(&"crit")
				await _hit_stop(0.14)
			&"weakness":
				_stage.popup("Weak spot!", pos + Vector2(0, -30), Palette.GOOD, 26)
			&"heal", &"tick_heal":
				if ev["amount"] > 0:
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


func _finish() -> void:
	var won: bool = state["outcome"] == &"won"
	campaign.set_q(&"night_won", won)
	campaign.set_q(&"night_lost", not won)
	campaign.log_event(&"battle", enemy.id, {"won": won})
	_stage.active_id = &""
	_stage.show_banner("VICTORY!" if won else "NAP TIME...")
	_shake = 0.6 if won else 0.2
	await _wait(2.0)
	finished.emit(won)


# --- juice and sound -------------------------------------------------------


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
