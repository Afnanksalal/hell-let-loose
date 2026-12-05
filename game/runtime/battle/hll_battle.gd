class_name HllBattle
extends Node2D
## One rhythm battle on the round-based HllBattleEngine. Each round the enemy's
## intent is shown, every standing baby picks a move and plays its chart, the
## party plays one defense chart, and the engine resolves the round from the
## bounded accuracies. The scene only presents: rules, order and randomness are
## the engine's.
##
## Usage: add battle.tscn to the tree, then
##   battle.start(campaign_state, party, &"sock_monster", options)
## party: [{id, name, max_hp, moves: [move ids], onesie, skin}]
## options (all optional):
##   memory: HllMemory. Forgotten moves are filtered out; used moves are reinforced.
##   items: HllItemLedger. A baby holding a warm bottle can wake a downed friend.
##   net, session, owners: co-op. owners maps a party id to the peer that plays it.
## Emits finished(won). The engine's outcome is written on the CampaignState as
## night_won / night_lost. Run battle.tscn on its own for a demo against the sock monster.
##
## Solo time is virtual: the engine clock moves by the length of the charts played,
## never by the wall clock, so a night replays from its seed and its accuracies.
##
## Co-op: the host runs the engine. Clients mirror the views it sends. Every peer
## plays every chart at the same time and submits a hit log through HllSession; a
## baby's own player decides its move and its accuracy.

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
const ITEM_LABEL := "Warm bottle"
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
## What the stage draws: an HllBattleView of the engine (or of the host's engine).
var state: Dictionary = {}
var enemy: HllEnemy
var engine: HllBattleEngine
## Why the battle could not start (an HllBattleEngine ERR_ code), or empty.
var setup_error: StringName = &""
var memory: HllMemory
var items: HllItemLedger
var net: HllNet
var session: HllSession
var owners: Dictionary = {}
var coop: bool = false

var _defs: Dictionary = {}
var _party: Dictionary = {}
var _seats: Dictionary = {}
var _locale: HllLocale
var _run: HllChartRun
var _in_chart: bool = false
var _started: bool = false
var _shake: float = 0.0
var _sfx: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _turn_counter: int = 0
var _request_counter: int = 0
var _awaiting: StringName = &""
var _pick: Dictionary = {}
var _inbox: Array[Dictionary] = []
var _scores: Dictionary = {}
var _ask_serial: int = 0
var _ask_token: int = 0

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
	items = options.get("items")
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
	_locale = HllContent.locale()
	var looks := {}
	var seats: Array[HllBattleParticipant] = []
	for member: Dictionary in party:
		var id := StringName(member["id"])
		var seat := HllBattleParty.participant(member, campaign, memory)
		_party[id] = member
		_seats[id] = seat
		seats.append(seat)
		looks[id] = {"onesie": member.get("onesie", 0), "skin": member.get("skin", 0)}
	engine = HllBattleEngine.new()
	setup_error = engine.setup(
		campaign.rng_seed * 31 + campaign.day_index,
		seats,
		enemy,
		HllBattleData.all_moves(),
		_defs,
		HllBattleData.combos()
	)
	if setup_error != &"":
		finished.emit.call_deferred(false)
		return
	state = HllBattleView.build(engine)
	_stage.setup(state, enemy, _defs, looks)
	_apply_state(state)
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


## Shows a view: the stage draws it and the enemy plate reads its intent.
func _apply_state(view: Dictionary) -> void:
	state = view
	_stage.state = view
	_stage.intent_text = HllBattleView.intent_text(view, enemy, _locale)


func _name_of(id: StringName) -> String:
	return String(state["actors"][id]["name"]) if state["actors"].has(id) else String(id)


func _move_name(move: HllMove) -> String:
	return _locale.text(
		HllRegistry.loc_key(HllContent.KIND_MOVE, move.id, "name"), move.display_name
	)


# --- host and solo flow -----------------------------------------------------


func _run_battle() -> void:
	_stage.show_banner("")
	_stage.caption("%s appears!" % enemy.display_name, 2.0)
	await _wait(1.4)
	while engine.phase == HllBattleEngine.Phase.PLANNING:
		await _play_round()
	await _finish()


func _play_round() -> void:
	_apply_state(HllBattleView.build(engine))
	_broadcast(&"battle_round", {"state": state})
	var picks: Array[Dictionary] = []
	var acted: Array[StringName] = []
	var next := _next_actor(acted)
	while next != &"":
		_stage.active_id = next
		acted.append(next)
		picks.append(await _take_actions(next))
		next = _next_actor(acted)
	_stage.active_id = &""
	var defense := await _defend()
	await _resolve(picks, defense)


## The next standing baby that has not acted this round, in party order. A baby
## woken by a bottle during the round gets its turn too. Empty when all have acted.
func _next_actor(acted: Array[StringName]) -> StringName:
	for id in engine.expected_ids():
		if not acted.has(id):
			return id
	return &""


## One baby's turn: free item actions, then a move and its chart. Returns
## {actor, move, target, accuracy, crit} with the accuracy bounded for the engine.
func _take_actions(id: StringName) -> Dictionary:
	var who := _name_of(id)
	var pick := await _choose_move(id, who)
	while pick.has("item"):
		await _use_item(id, pick)
		pick = await _choose_move(id, who)
	var move: HllMove = pick["move"]
	_stage.caption("%s uses %s!" % [who, _move_name(move)], 2.0)
	var result := await _play_chart(move, "PLAY IT!", false, pick["turn_id"])
	var accuracy: float = result["accuracy"]
	var crit: bool = result["crit"]
	if coop:
		var scores := await _await_scores(pick["turn_id"])
		accuracy = float(scores.get(owners[id], HllSession.AUTO_SCORE))
		crit = accuracy >= COOP_CRIT_ACCURACY
	accuracy = HllBattleRules.bounded_accuracy(accuracy)
	return {
		"actor": id,
		"move": move,
		"target": pick["target"],
		"accuracy": accuracy,
		"crit": HllBattleRules.bounded_crit(crit, accuracy),
	}


## The party's defense chart for the enemy's announced action. Returns the
## bounded defense accuracy the engine applies to the enemy's hits this round.
func _defend() -> float:
	var move := _defense_move()
	if move == null:
		return 0.0
	var turn_id := _next_turn_id()
	if coop:
		session.begin_turn(turn_id, HllBattleData.chart_for(move, turn_id).size())
		_broadcast(&"battle_enemy", {"move": move.id, "turn_id": turn_id})
	_stage.caption(HllBattleView.intent_text(state, enemy, _locale), 2.0)
	await _wait(0.9)
	var result := await _play_chart(move, "DEFEND!", true, turn_id)
	var accuracy: float = result["accuracy"]
	if coop:
		var scores := await _await_scores(turn_id)
		accuracy = _mean(scores.values())
	return HllBattleRules.bounded_accuracy(accuracy)


## The enemy move whose chart the party defends. A surge uses the enemy's first
## move; an enemy that only buffs itself needs no defense.
func _defense_move() -> HllMove:
	if engine.intent.kind == HllBattleIntent.Kind.SURGE:
		return enemy.moves[0]
	var planned := engine.move_data(engine.intent.move_id)
	if planned.target == HllMove.Target.SELF:
		return null
	return planned


func _resolve(picks: Array[Dictionary], defense: float) -> void:
	var round_number := engine.round_number
	var mark := engine.event_log.size()
	var latest := engine.round_started_msec
	for pick in picks:
		var move: HllMove = pick["move"]
		var accuracy: float = pick["accuracy"]
		var at := engine.round_started_msec
		if accuracy > 0.0:
			at += int(move.length_beats * HllBattleEngine.BEAT_MSEC)
		latest = maxi(latest, at)
		var receipt := engine.submit(
			pick["actor"],
			round_number,
			move.id,
			pick["target"],
			accuracy,
			defense,
			pick["crit"],
			at
		)
		if not receipt.accepted:
			_stage.popup("Too slow!", _stage.actor_pos(pick["actor"]), Palette.MISS, 24)
	if not engine.tick(latest):
		engine.tick(engine.round_deadline_msec)
	var events := engine.event_log.slice(mark)
	_apply_state(HllBattleView.build(engine))
	_broadcast(&"battle_result", {"state": state, "events": events})
	await _show_events(events)


## The item free action: a warm bottle wakes a downed friend.
func _use_item(id: StringName, pick: Dictionary) -> void:
	var mark := engine.event_log.size()
	_request_counter += 1
	var request := StringName("revive_%d_%d" % [engine.round_number, _request_counter])
	var failure := HllBattleItems.revive(items, engine, id, pick["target"], request)
	if not failure.is_empty():
		_stage.popup("Nothing happened", _stage.actor_pos(id), Palette.MISS, 24)
		await _wait(EVENT_PAUSE)
		return
	var events := engine.event_log.slice(mark)
	_apply_state(HllBattleView.build(engine))
	_broadcast(&"battle_result", {"state": state, "events": events})
	await _show_events(events)


## Returns {move, turn_id, target} or {item, target}. Solo asks the local menu;
## co-op asks the baby's owner through the host.
func _choose_move(id: StringName, who: String) -> Dictionary:
	var usable := engine.legal_moves(id)
	var bottles := _bottle_cards(id)
	var entries := _entries(id, usable, bottles)
	if not coop:
		_menu.open(entries, who)
		var entry: Dictionary = await _menu.picked
		if entry.has("item"):
			return {"item": entry["item"], "target": entry["target"]}
		var chosen: HllMove = entry["move"]
		if memory != null:
			memory.use(chosen.id, campaign)
		return {"move": chosen, "turn_id": _next_turn_id(), "target": _pick_target(id, chosen)}
	_awaiting = id
	_pick = {}
	_ask_token += 1
	_broadcast(&"battle_ask", {"actor": id, "usable": usable, "items": bottles})
	_ask_owner(id, entries, who)
	get_tree().create_timer(MOVE_TIMEOUT_SEC).timeout.connect(_auto_pick.bind(id, _ask_token))
	await move_ready
	return _pick


## Who a move aims at. Heals prefer a downed friend, then the hurt one.
func _pick_target(id: StringName, move: HllMove) -> StringName:
	var legal := engine.legal_targets(id, move.id)
	if legal.is_empty():
		return engine.enemy_id
	if move.target != HllMove.Target.ALLY:
		return legal[0]
	var best := legal[0]
	var best_ratio := 2.0
	for target in legal:
		var member := engine.fighter(target)
		var ratio := -1.0 if member.downed else float(member.hp) / float(member.max_hp)
		if ratio < best_ratio:
			best = target
			best_ratio = ratio
	return best


## The cards a baby's menu shows: every move it knows (forgotten ones greyed out)
## and the item cards.
func _entries(id: StringName, usable: Array, bottles: Array) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for move_id in HllBattleParty.card_ids(_party[id], _seats[id]):
		entries.append({"move": HllBattleData.move(move_id), "usable": usable.has(move_id)})
	for card: Dictionary in bottles:
		entries.append(_item_entry(StringName(card["item"]), StringName(card["target"])))
	return entries


func _item_entry(item: StringName, target: StringName) -> Dictionary:
	var who := _name_of(target)
	return {
		"item": item,
		"target": target,
		"label": ITEM_LABEL,
		"flavor": "A warm bottle wakes %s. It costs no turn." % who,
		"info": "WAKE %s" % who.to_upper(),
		"usable": true,
	}


## Item cards the baby may play now: its bottle on each downed friend.
func _bottle_cards(id: StringName) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	if items == null:
		return cards
	var bottle := HllBattleItems.bottle_of(items, id)
	if bottle == &"":
		return cards
	for other in engine.party_ids():
		if engine.can_revive_with_item(id, other):
			cards.append({"item": bottle, "target": other})
	return cards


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
	var won := engine.outcome == &"won"
	var outcome := engine.take_outcome_state()
	for key: StringName in outcome:
		campaign.set_q(key, outcome[key])
	campaign.log_event(&"battle", enemy.id, {"won": won})
	_broadcast(&"battle_end", {"won": won, "state": state})
	await _end_scene(won)


func _end_scene(won: bool) -> void:
	_stage.active_id = &""
	_stage.intent_text = ""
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
	_highway.begin(_run, _clock, "%s  %s" % [label, _move_name(move)], defend)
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
	var entry: Dictionary = await _menu.picked
	if serial != _ask_serial:
		return
	if entry.has("item"):
		net.request_action(
			&"battle_move", {"actor": id, "item": entry["item"], "target": entry["target"]}
		)
	else:
		net.request_action(&"battle_move", {"actor": id, "move": (entry["move"] as HllMove).id})


## Host handler for a player's move or item request.
func _on_move_request(sender: int, payload: Dictionary) -> bool:
	var raw_actor: Variant = payload.get("actor", "")
	if not (raw_actor is String or raw_actor is StringName):
		return false
	var id := StringName(raw_actor)
	if _awaiting == &"" or id != _awaiting or _owner_of(id) != sender:
		return false
	if payload.has("item"):
		return _accept_item_request(id, payload)
	var raw_move: Variant = payload.get("move", "")
	if not (raw_move is String or raw_move is StringName):
		return false
	var move: HllMove = null
	for legal in engine.legal_moves(id):
		if legal == StringName(raw_move):
			move = HllBattleData.move(legal)
	if move == null:
		return false
	var fresh := _make_pick(id, move)
	payload.clear()
	payload.merge(fresh)
	return true


## An item request names the bottle and the friend. The host holds the ledger, so
## it only checks that the baby holds that bottle and the friend can be woken.
func _accept_item_request(id: StringName, payload: Dictionary) -> bool:
	var raw_item: Variant = payload.get("item", "")
	var raw_target: Variant = payload.get("target", "")
	if items == null or not (raw_item is String or raw_item is StringName):
		return false
	if not (raw_target is String or raw_target is StringName):
		return false
	var bottle := HllBattleItems.bottle_of(items, id)
	if bottle == &"" or bottle != StringName(raw_item):
		return false
	if not engine.can_revive_with_item(id, StringName(raw_target)):
		return false
	_awaiting = &""
	payload.clear()
	payload.merge({"actor": id, "item": bottle, "target": StringName(raw_target)})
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
		"target": _pick_target(id, move),
	}


## A player who never answers gets the first move they can still use.
func _auto_pick(id: StringName, token: int) -> void:
	if _awaiting != id or token != _ask_token:
		return
	var usable := engine.legal_moves(id)
	if usable.is_empty():
		return
	net.broadcast_event(&"battle_move", _make_pick(id, HllBattleData.move(usable[0])))


## Host: when the owner of the baby being waited on has left, pick for them at once.
## `peer_ids` are the peers still connected.
func auto_pick_for_absent_owner(peer_ids: Array) -> void:
	if not coop or not net.is_host() or _awaiting == &"":
		return
	if not peer_ids.has(_owner_of(_awaiting)):
		_auto_pick(_awaiting, _ask_token)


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
			if payload.has("item"):
				_pick = {
					"item": StringName(payload["item"]), "target": StringName(payload["target"])
				}
			else:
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
			&"battle_round":
				_apply_state(payload["state"])
			&"battle_ask":
				_client_ask(payload)
			&"battle_move":
				await _client_move(payload)
			&"battle_enemy":
				var move := HllBattleData.move(StringName(payload["move"]))
				_stage.caption(HllBattleView.intent_text(state, enemy, _locale), 2.0)
				await _wait(0.9)
				await _play_chart(move, "DEFEND!", true, int(payload["turn_id"]))
			&"battle_result":
				_apply_state(payload["state"])
				await _show_events(payload["events"])
			&"battle_end":
				_apply_state(payload["state"])
				await _end_scene(bool(payload["won"]))
				return


func _client_ask(payload: Dictionary) -> void:
	var id := StringName(payload["actor"])
	_ask_serial += 1
	_menu.close()
	_stage.active_id = id
	_ask_owner(id, _entries(id, payload["usable"], payload["items"]), _name_of(id))


func _client_move(payload: Dictionary) -> void:
	_ask_serial += 1
	_menu.close()
	var who := _name_of(StringName(payload["actor"]))
	if payload.has("item"):
		_stage.caption("%s uses a warm bottle!" % who, 2.0)
		return
	var move := HllBattleData.move(StringName(payload["move"]))
	_stage.caption("%s uses %s!" % [who, _move_name(move)], 2.0)
	await _play_chart(move, "PLAY IT!", false, int(payload["turn_id"]))


# --- juice and sound -------------------------------------------------------


func _show_events(events: Array) -> void:
	for ev: Dictionary in events:
		var target: StringName = ev["target"]
		var pos := _stage.actor_pos(target)
		match ev["type"]:
			&"move_used":
				var actor: StringName = ev["actor"]
				var used := HllBattleData.move(ev["ref"])
				_stage.set_pose(actor, &"attack", 0.9)
				_stage.caption("%s uses %s!" % [_name_of(actor), _move_name(used)], 1.6)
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
			&"guarded":
				_stage.popup("Guarded", pos + Vector2(0, -10), Palette.INK_SOFT, 22)
			&"guard_broken":
				_stage.popup("GUARD BROKEN!", pos + Vector2(0, -70), Palette.PERFECT, 34)
				_shake = maxf(_shake, 0.8)
			&"guard_restored":
				_stage.popup("Guard is back", pos + Vector2(0, -70), Palette.MISS, 22)
			&"combo":
				await _combo_fx(ev)
			&"surge":
				_stage.popup("SURGE!", pos + Vector2(0, -40), Palette.MISS, 46)
				_shake = 1.0
				_play(&"damage")
			&"surge_staggered", &"enemy_staggered":
				_stage.popup("STAGGERED!", pos + Vector2(0, -60), Palette.GOOD, 36)
			&"heal", &"tick_heal":
				if ev["amount"] > 0:
					_stage.heal_fx(target)
					_stage.popup("+%d" % ev["amount"], pos, Palette.GOOD, 34)
					_play(&"heal")
			&"revived":
				_stage.heal_fx(target)
				_stage.popup("BACK UP! +%d" % ev["amount"], pos, Palette.GOOD, 36)
				_play(&"heal")
			&"calmed":
				_stage.heal_fx(target)
				_stage.popup("Calmed down", pos, Palette.OK, 26)
			&"status_applied":
				_stage.popup(
					_defs[ev["ref"]].display_name + "!",
					pos + Vector2(0, -20),
					HllBattleStage.STATUS_COLORS[ev["ref"]],
					28
				)
			&"status_resisted":
				_stage.popup("Resisted", pos + Vector2(0, -20), Palette.OK, 22)
			&"status_expired":
				_stage.popup(_defs[ev["ref"]].display_name + " wore off", pos, Palette.OK, 20)
			&"downed":
				_stage.popup("Down!", pos, Palette.MISS, 36)
			&"away":
				_stage.popup("Away", pos, Palette.INK_SOFT, 22)
			&"returned":
				_stage.popup("Back!", pos, Palette.GOOD, 22)
			_:
				continue
		await _wait(EVENT_PAUSE)
	await _wait(0.3)


## Two babies landed a pair: burst on both, name the combo.
func _combo_fx(ev: Dictionary) -> void:
	var combo := HllContent.shared().get_resource(HllContent.KIND_COMBO, ev["ref"]) as HllCombo
	var label := (
		_locale.text(
			HllRegistry.loc_key(HllContent.KIND_COMBO, combo.id, "name"), combo.display_name
		)
		if combo != null
		else String(ev["ref"])
	)
	for id: StringName in [ev["actor"], ev["target"]]:
		_stage.crit_fx(id)
	_stage.popup("TEAM COMBO!", Vector2(480, 120), Palette.PERFECT, 44)
	_stage.popup(label, Vector2(480, 170), Palette.UI_HIGHLIGHT, 30)
	_play(&"crit")
	await _hit_stop(0.14)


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
