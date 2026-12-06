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
##   foe_plan: HllFoeDesk.Plan. The boss of the night (authority only). Without one the
##     fight is against the classic enemy `enemy_id` names.
##   arena: HllBattleSections. What the save has seen of sequences and bosses.
##   home: HllHouseholdEngine (or null). Its powers and needs shape each baby's seat
##     (`battle_participant`), and the host tells it how the night ended.
##   net, owners, cheer: co-op. owners maps a party id to the peer that plays it. cheer is
##     the host's `HllNetBattle.cheer_modifier`.
## Emits finished(won). The engine's outcome is written on the CampaignState as
## night_won / night_lost. Run battle.tscn on its own for a demo against the sock monster.
##
## Solo time is virtual: the engine clock moves by the length of the charts played,
## never by the wall clock, so a night replays from its seed and its accuracies.
##
## Co-op: the host runs one engine through an HllNetBattle on the network clock. Every
## player picks a move for its own baby, plays that move's chart and the enemy's defense
## chart, and sends the hit log; the host computes accuracy and crit from the log and
## resolves the round when every standing baby has acted (or its window ends). Every peer,
## the host included, draws the replicated `battle` view and its newest events. A player
## without a baby cheers: it plays the defense chart and the host adds a small bonus.

signal finished(won: bool)
signal view_changed

const LEAD_IN_BEATS := 4.0
const TAIL_SEC := 0.35
const EVENT_PAUSE := 0.45
const BATTLE_MUSIC := &"battle_01"
const SEQUENCE_RUNNER := "res://game/scenes/battle/sequences/sequence_runner.tscn"
## Co-op: how long the host waits for a round's actions: a move chart and a defense chart
## after the pick, with room for the previous round's animations.
const COOP_ROUND_MSEC := 60000
## Co-op: the host checks for a round that ran out of time this often.
const TICK_SEC := 0.1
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
## The night's enemy: a classic enemy or a boss. A boss fight is driven through it (D201).
var foe: HllFoe
var engine: HllBattleEngine
## Why the battle could not start (an HllBattleEngine ERR_ code), or empty.
var setup_error: StringName = &""
var memory: HllMemory
var items: HllItemLedger
var home: HllHouseholdEngine
## The campaign's equipment: the engine asks it for the functions it adds (shockwave).
var progress: HllCampaignProgress
## Authority: func(move_id: StringName, actor_id: StringName) for each move the
## engine accepted, so the game can turn it into a memory.
var on_move: Callable = Callable()
var net: HllNet
## Co-op: the networked battle on every peer (the host also runs the engine through it).
var net_battle: HllNetBattle
var owners: Dictionary = {}
var coop: bool = false
## What the save has seen of the fight sequences. The caller may pass its own (the campaign
## section sequences) in options["sequence_history"]; a battle without one keeps its own.
var sequence_history: HllSequenceHistory = HllSequenceHistory.new()

var _defs: Dictionary = {}
var _party: Dictionary = {}
var _names: Dictionary = {}
var _seats: Dictionary = {}
var _locale: HllLocale
var _run: HllChartRun
var _in_chart: bool = false
var _started: bool = false
var _ended: bool = false
var _shake: float = 0.0
var _sfx: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _turn_counter: int = 0
var _request_counter: int = 0
var _battle_id: StringName = &""
var _latest: Dictionary = {}
var _view_serial: int = 0
var _events_seen: int = 0
var _tick_clock: float = 0.0
## The round this peer last prepared its turn for, and a counter that changes with it.
var _turn_round: int = 0
var _turn_token: int = 0
var _acted_round: int = 0
var _menu_seat: StringName = &""
var _playing: bool = false
## Host: the helpers' cheer, from `options["cheer"]`.
var _cheer: Callable = Callable()
## The seed fight sequences are planned from, chosen so the save has not seen their patterns.
var _seq_seed: int = 0
## How many lines of the boss this peer has shown.
var _lines_seen: int = 0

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
	if _started and not _ended and _is_authority():
		_record_home_outcome(&"abandoned")


func _is_authority() -> bool:
	return not coop or net.is_host()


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
	home = options.get("home")
	progress = options.get("progress")
	on_move = options.get("on_move", Callable())
	_cheer = options.get("cheer", Callable())
	owners = options.get("owners", {})
	var arena: HllBattleSections = options.get("arena")
	if arena != null:
		sequence_history = arena.sequences
	if options.has("sequence_history"):
		sequence_history = options["sequence_history"]
	net = options.get("net")
	coop = net != null and net.mode != HllNet.Mode.OFFLINE and not owners.is_empty()
	_locale = HllContent.locale()
	var looks := {}
	var seats: Array[HllBattleParticipant] = []
	for member: Dictionary in party:
		var id := StringName(member["id"])
		_party[id] = member
		_names[id] = String(member.get("name", id))
		looks[id] = {"onesie": member.get("onesie", 0), "skin": member.get("skin", 0)}
		if _is_authority():
			var seat := _seat_for(member)
			_seats[id] = seat
			seats.append(seat)
	_seq_seed = _choose_sequence_seed(party)
	_start_music()
	foe = _build_foe(seats, enemy_id, options.get("foe_plan"))
	enemy = foe.enemy
	engine = foe.engine
	_defs = foe.status_defs()
	if enemy == null:
		setup_error = HllBattleEngine.ERR_BAD_ENEMY
	elif foe.error != &"":
		setup_error = foe.error
	if setup_error != &"":
		finished.emit.call_deferred(false)
		return
	if coop:
		_start_coop(looks)
		return
	state = HllBattleView.build(engine)
	_stage.setup(state, enemy, _defs, looks)
	_apply_state(state)
	_run_battle()


## The engine seat for a party entry: its known moves, and the household's powers and
## needs when a household engine is given.
func _seat_for(member: Dictionary) -> HllBattleParticipant:
	var seat := HllBattleParty.participant(member, campaign, memory)
	if home != null:
		seat = home.battle_participant(seat, HllEffectsBattle.shared().moves())
	return seat


## The night's foe. Solo and host build the one engine (a boss fight through the boss layer);
## co-op runs it on the network clock with a longer window. A client has no engine: its foe is a
## stand-in the host's views fill in. The household's lent skills are legal in every fight (D201).
func _build_foe(
	seats: Array[HllBattleParticipant], enemy_id: StringName, plan: HllFoeDesk.Plan
) -> HllFoe:
	if not _is_authority():
		return HllFoe.for_client(enemy_id)
	var seed_value: int = campaign.rng_seed * 31 + campaign.day_index
	var round_msec := COOP_ROUND_MSEC if coop else 0
	var start_msec := int(net.now_msec.call()) if coop else 0
	if plan != null:
		var setup := plan.setup(seed_value, seats)
		setup.start_msec = start_msec
		setup.round_msec = round_msec
		setup.progress = progress
		return HllFoe.start_boss(setup)
	var known := HllBattleData.enemy(enemy_id)
	if known == null:
		return HllFoe.new()
	return HllFoe.start_classic(known, seed_value, seats, progress, round_msec, start_msec)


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
	_tick_coop(delta)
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
	_stage.intent_text = HllBattleView.intent_text(view, enemy, _locale, foe)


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
	await _show_boss_lines()
	while engine.phase == HllBattleEngine.Phase.PLANNING:
		await _play_round()
	await _finish()


func _play_round() -> void:
	_apply_state(HllBattleView.build(engine))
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
	var plan := _sequence_plan(id, move, engine.round_number)
	var result: Dictionary
	if _is_chart(plan):
		result = await _play_chart(move, "PLAY IT!", false, pick["turn_id"])
	else:
		result = await _sequence_result(plan, id)
	var accuracy := HllBattleRules.bounded_accuracy(result["accuracy"])
	return {
		"actor": id,
		"move": move,
		"target": pick["target"],
		"accuracy": accuracy,
		"crit": HllBattleRules.bounded_crit(result["crit"], accuracy),
	}


## The party's defense chart for the enemy's announced action. Returns the
## bounded defense accuracy the engine applies to the enemy's hits this round.
func _defend() -> float:
	var move := foe.defense_move(state["intent"])
	if move == null:
		return 0.0
	var turn_id := _next_turn_id()
	_stage.caption(HllBattleView.intent_text(state, enemy, _locale, foe), 2.0)
	await _wait(0.9)
	var result := await _play_chart(move, "DEFEND!", true, turn_id)
	return HllBattleRules.bounded_accuracy(result["accuracy"])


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
		if receipt.accepted:
			_note_move(move.id, pick["actor"])
		else:
			_stage.popup("Too slow!", _stage.actor_pos(pick["actor"]), Palette.MISS, 24)
	if not foe.tick(latest):
		foe.tick(engine.round_deadline_msec)
	var events := engine.event_log.slice(mark)
	_apply_state(HllBattleView.build(engine))
	await _show_events(events)
	await _show_boss_lines()


## Tells the game a move was accepted (see on_move).
func _note_move(move_id: StringName, actor_id: StringName) -> void:
	if on_move.is_valid():
		on_move.call(move_id, actor_id)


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
	await _show_events(events)


## Returns {move, turn_id, target} or {item, target}, from the local menu.
func _choose_move(id: StringName, who: String) -> Dictionary:
	var usable := engine.legal_moves(id)
	var bottle := HllBattleItems.bottle_of(items, id) if items != null else &""
	_menu.open(_entries(id, usable, _bottle_cards(id, bottle)), who)
	var entry: Dictionary = await _menu.picked
	if entry.has("item"):
		return {"item": entry["item"], "target": entry["target"]}
	var chosen: HllMove = entry["move"]
	if memory != null:
		memory.use(chosen.id, campaign)
	return {"move": chosen, "turn_id": _next_turn_id(), "target": _pick_target(id, chosen)}


## Who a move aims at, from the view the stage draws. Heals prefer a downed friend,
## then the hurt one; other ally moves only aim at a standing friend.
func _pick_target(id: StringName, move: HllMove) -> StringName:
	match move.target:
		HllMove.Target.SELF:
			return id
		HllMove.Target.ENEMY:
			return enemy.id
	var best := id
	var best_ratio := 2.0
	for other: StringName in state["order"]:
		var member: Dictionary = state["actors"][other]
		if member["side"] != &"party":
			continue
		if member["hp"] <= 0 and move.kind != HllMove.Kind.HEAL:
			continue
		var ratio := -1.0 if member["downed"] else float(member["hp"]) / float(member["max_hp"])
		if ratio < best_ratio:
			best = other
			best_ratio = ratio
	return best


## The cards a baby's menu shows: every move it knows (forgotten ones greyed out)
## and the item cards. `usable` is what the engine lets the baby use now.
func _entries(id: StringName, usable: Array, bottles: Array) -> Array[Dictionary]:
	var seat: HllBattleParticipant = _seats.get(id)
	if seat == null:
		var legal: Array[StringName] = []
		for move_id: Variant in usable:
			legal.append(StringName(move_id))
		seat = HllBattleParticipant.make(id, _name_of(id), 1, legal)
	var entries: Array[Dictionary] = []
	for move_id in HllBattleParty.card_ids(_party[id], seat):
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
func _bottle_cards(id: StringName, bottle: StringName) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	if bottle == &"" or state["actors"][id]["downed"]:
		return cards
	for other: StringName in state["order"]:
		var member: Dictionary = state["actors"][other]
		if member["side"] == &"party" and member["downed"]:
			cards.append({"item": bottle, "target": other})
	return cards


func _next_turn_id() -> int:
	_turn_counter += 1
	return int(campaign.day_index) * 1000 + _turn_counter


## Solo: writes the engine's outcome on the campaign. Co-op writes it through HllNetBattle.
func _finish() -> void:
	var won := engine.outcome == &"won"
	var outcome := engine.take_outcome_state()
	for key: StringName in outcome:
		campaign.set_q(key, outcome[key])
	_log_result(won)
	await _end_scene(won)


## Authority: the journal entry and the household's record of how the night ended.
func _log_result(won: bool) -> void:
	campaign.log_event(&"battle", enemy.id, {"won": won})
	_record_home_outcome(&"won" if won else &"lost")


func _record_home_outcome(outcome: StringName) -> void:
	_ended = true
	if home == null:
		return
	var problem := home.record_night_outcome(outcome)
	if not problem.is_empty():
		push_warning("HllBattle: night outcome not recorded: %s" % problem)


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
	await _wait(0.35)
	return result


func _judged(grade: int, lane: int) -> void:
	_highway.on_judged(grade, lane)
	_play(&"miss" if grade == HllRhythmJudge.Grade.MISS else StringName("hit%d" % grade))
	if grade == HllRhythmJudge.Grade.MISS and _highway.defending:
		_shake = maxf(_shake, 0.25)


# --- fight sequences ---------------------------------------------------------


## A battle seed for the fight sequences whose first rounds the save has not played.
func _choose_sequence_seed(party: Array) -> int:
	var ids: Array[StringName] = []
	for member: Dictionary in party:
		ids.append(StringName(member["id"]))
	var base := (campaign.rng_seed * 31 + campaign.day_index) & 0x7FFFFFFF
	var picked := HllSequenceDirector.fresh_battle_seed(base, sequence_history, ids)
	return int(picked["seed"]) & 0x7FFFFFFF


## The seed in force on this peer: a client takes the host's from the view.
func _sequence_seed() -> int:
	if coop and not net.is_host():
		return int(_latest.get("seq_seed", _seq_seed))
	return _seq_seed


## The plan of a seat's move: the director's, with the kind a boss asked for this round (D200).
func _sequence_plan(seat: StringName, move: HllMove, round_no: int) -> Dictionary:
	var plan := HllSequenceDirector.plan_for_seat(_sequence_seed(), round_no, seat, int(move.kind))
	return foe.shape_plan(plan, round_no)


## True for the plan that plays the move's own rhythm chart (the legacy path).
func _is_chart(plan: Dictionary) -> bool:
	return StringName(plan["kind"]) == HllRhythmSequence.KIND


func _is_battle_request(kind: StringName) -> bool:
	return (
		kind == HllNetBattle.KIND
		or kind == HllNetBattle.SEQUENCE_KIND
		or kind == HllNetBattle.BOTTLE_KIND
	)


## Plays the sequence of `plan` for `seat` and returns `HllFightSequence.finish`'s result.
## A plan that cannot be built is a zero score.
func _play_sequence(plan: Dictionary, seat: StringName) -> Dictionary:
	var sequence := HllSequenceDirector.build(plan, HllSequenceDirector.party_for(seat))
	if sequence == null:
		return {"score": 0.0, "events": []}
	var runner := (load(SEQUENCE_RUNNER) as PackedScene).instantiate() as HllSequenceRunner
	runner.name = "SequenceRunner"
	add_child(runner)
	var result: Dictionary = await runner.play(sequence, 0)
	runner.queue_free()
	return result


## A sequence in a solo battle, as the numbers `_take_actions` hands the local engine.
func _sequence_result(plan: Dictionary, seat: StringName) -> Dictionary:
	var result := await _play_sequence(plan, seat)
	var score := float(result["score"])
	var key := HllSequenceDirector.key_of(plan, 1)
	if key >= 0:
		HllSequenceDirector.record(sequence_history, StringName(plan["kind"]), key)
	return {"accuracy": score, "crit": HllSequenceReplay.is_crit(score), "events": result["events"]}


# --- co-op ------------------------------------------------------------------


func _start_coop(looks: Dictionary) -> void:
	_battle_id = StringName("night_%d" % campaign.day_index)
	net_battle = HllNetBattle.new(net, net.now_msec)
	var problem := net_battle.attach()
	if problem.is_empty() and net.is_host():
		problem = _begin_net_battle()
	if not problem.is_empty():
		push_warning("HllBattle: co-op battle not started: %s" % problem)
		setup_error = &"net_battle"
		finished.emit.call_deferred(false)
		return
	_menu.picked.connect(_on_coop_pick)
	net.replica_changed.connect(_on_replica_changed)
	net.state_event.connect(_on_net_event)
	net.action_rejected.connect(_on_action_rejected)
	if not net.is_host():
		_receive_view(net.replication.data(HllNetBattle.DOMAIN))
	_run_coop(looks)


## Host: seats every owner's player on its baby and starts the networked battle.
func _begin_net_battle() -> String:
	net_battle.items = items
	net_battle.cheer_modifier = _cheer
	net_battle.sequence_seed = _seq_seed
	net_battle.sequence_history = sequence_history
	net_battle.foe = foe
	net_battle.act_accepted.connect(_on_act_accepted)
	net_battle.round_resolved.connect(_publish_view.unbind(1))
	net_battle.finished.connect(_on_net_finished)
	var seats: Dictionary = {}
	for baby: StringName in owners:
		seats[net.pid_of(int(owners[baby]))] = baby
	var problem := net_battle.begin(engine, seats, _battle_id)
	if problem.is_empty():
		_publish_view()
	return problem


func _publish_view() -> void:
	_receive_view(net_battle.view())


func _on_act_accepted(_pid: int, seat: StringName, move_id: StringName) -> void:
	if memory != null:
		memory.use(move_id, campaign)
	_note_move(move_id, seat)


func _on_net_finished(outcome: StringName) -> void:
	_publish_view()
	_log_result(outcome == &"won")


## A view of this battle, from the host's engine or from the replica. Foreign views
## (another night's) are ignored.
func _receive_view(view: Dictionary) -> void:
	if not bool(view.get("active", false)) or StringName(view["id"]) != _battle_id:
		return
	_latest = view
	if not net.is_host() and foe.is_boss() and view.has("foe") and foe.apply_view(view["foe"]):
		_defs.merge(foe.statuses, true)
	_view_serial += 1
	view_changed.emit()


func _on_replica_changed(domain: StringName) -> void:
	if domain == HllNetBattle.DOMAIN and not net.is_host():
		_receive_view(net.replication.data(HllNetBattle.DOMAIN))


func _on_net_event(kind: StringName, _payload: Dictionary) -> void:
	if net.is_host() and _is_battle_request(kind):
		_publish_view()


## A request of mine was refused: let the player try again this round.
func _on_action_rejected(kind: StringName, _reason: String) -> void:
	if kind == HllNetBattle.KIND or kind == HllNetBattle.SEQUENCE_KIND:
		_acted_round = 0
		_stage.popup("Too slow!", Vector2(480, 150), Palette.MISS, 24)
		_retake_turn()


## Host: resolves rounds whose window ran out and marks the seats of absent players.
func _tick_coop(delta: float) -> void:
	if not coop or net_battle == null or not net.is_host() or net_battle.is_done():
		return
	_tick_clock += delta
	if _tick_clock >= TICK_SEC:
		_tick_clock = 0.0
		net_battle.tick()


## Every peer's loop: draw each new view, then take this player's turn for the round.
func _run_coop(looks: Dictionary) -> void:
	_stage.show_banner("")
	_stage.caption("%s appears!" % enemy.display_name, 2.0)
	var handled := 0
	var first := true
	while true:
		while handled == _view_serial:
			await view_changed
		var view := _latest
		handled = _view_serial
		if first:
			first = false
			state = _state_of(view)
			_stage.setup(state, enemy, _defs, looks)
			_events_seen = int(view["log_len"])
			_show_boss_lines()
		else:
			await _show_new_events(view)
			if handled != _view_serial:
				continue
		_apply_state(_state_of(view))
		if int(view["phase"]) == HllBattleEngine.Phase.FINISHED:
			_menu.close()
			await _end_scene(StringName(view["outcome"]) == &"won")
			return
		_coop_turn(view)


func _state_of(view: Dictionary) -> Dictionary:
	return HllBattleView.from_replica(view, _names, enemy)


## Shows the events a view holds that this peer has not shown yet.
func _show_new_events(view: Dictionary) -> void:
	var fresh := int(view["log_len"]) - _events_seen
	_events_seen = int(view["log_len"])
	if fresh <= 0:
		return
	var tail: Array = view["events"]
	var events: Array[Dictionary] = []
	for raw: Dictionary in tail.slice(maxi(0, tail.size() - fresh)):
		(
			events
			. append(
				{
					"type": StringName(raw["type"]),
					"actor": StringName(raw["actor"]),
					"target": StringName(raw["target"]),
					"amount": int(raw["amount"]),
					"ref": StringName(raw["ref"]),
				}
			)
		)
	_apply_state(_state_of(view))
	await _show_events(events)
	await _show_boss_lines()


## This player's seat in the battle, or empty (a helper, or a baby that fell).
func _my_seat(view: Dictionary) -> StringName:
	return StringName((view["seats"] as Dictionary).get(str(net.local_pid), ""))


func _has_id(ids: Array, id: StringName) -> bool:
	for other: Variant in ids:
		if StringName(other) == id:
			return true
	return false


func _retake_turn() -> void:
	if not _latest.is_empty():
		_coop_turn(_latest)


## Prepares this player's part of the round the view shows: a fighter gets its move menu,
## a helper starts the cheer chart, anyone else watches.
func _coop_turn(view: Dictionary) -> void:
	var round_no := int(view["round"])
	if round_no != _turn_round:
		_turn_round = round_no
		_turn_token += 1
		_menu.close()
		_menu_seat = &""
		_stage.caption(HllBattleView.intent_text(state, enemy, _locale, foe), 2.0)
		if _my_seat(view) == &"" and not (view["seats"] as Dictionary).is_empty():
			_coop_cheer(round_no)
	var seat := _my_seat(view)
	if seat == &"" or _playing or _acted_round == round_no:
		return
	if _has_id(view["submitted"], seat) or state["actors"][seat]["downed"]:
		_menu.close()
		return
	var legal: Array = (view["legal"] as Dictionary).get(String(seat), [])
	var bottle := StringName((view["bottles"] as Dictionary).get(String(seat), ""))
	var entries := _entries(seat, legal, _bottle_cards(seat, bottle))
	if _menu.is_open and _menu_seat == seat and entries == _menu.entries:
		return
	_menu_seat = seat
	_stage.active_id = seat
	_menu.open(entries, _name_of(seat))


## The menu picked a card: a bottle is asked for at once (the menu reopens with what the
## host answers), a move starts its charts.
func _on_coop_pick(entry: Dictionary) -> void:
	if _menu_seat == &"":
		return
	var seat := _menu_seat
	var round_no := _turn_round
	_menu_seat = &""
	if entry.has("item"):
		net_battle.request_bottle(round_no, StringName(entry["target"]))
		_retake_turn()
		return
	_coop_play(seat, entry["move"], round_no)


## One fighter's turn: the move's chart, then the enemy's defense chart, then the hit logs.
func _coop_play(seat: StringName, move: HllMove, round_no: int) -> void:
	_playing = true
	var token := _turn_token
	var target := _pick_target(seat, move)
	_stage.caption("%s uses %s!" % [_name_of(seat), _move_name(move)], 2.0)
	var plan := _sequence_plan(seat, move, round_no)
	var chart_play := _is_chart(plan)
	var result: Dictionary
	if chart_play:
		result = await _play_chart(move, "PLAY IT!", false, round_no)
	else:
		result = await _play_sequence(plan, seat)
	var defense_log: Array = []
	var defend := foe.defense_move(state["intent"])
	if defend != null and token == _turn_token:
		_stage.caption(HllBattleView.intent_text(state, enemy, _locale, foe), 2.0)
		await _wait(0.9)
		var defended := await _play_chart(defend, "DEFEND!", true, round_no)
		defense_log = defended["hit_log"]
	_playing = false
	if token != _turn_token:
		_retake_turn()  # the round moved on without this player
		return
	_acted_round = round_no
	if chart_play:
		net_battle.request_act(round_no, move.id, target, result["hit_log"], defense_log)
	else:
		net_battle.request_sequence(
			round_no, move.id, target, StringName(plan["kind"]), result["events"], defense_log
		)


## A helper plays the defense chart for the fighters and sends it as a cheer.
func _coop_cheer(round_no: int) -> void:
	var defend := foe.defense_move(state["intent"])
	if defend == null or _playing:
		return
	_playing = true
	var token := _turn_token
	var result := await _play_chart(defend, "CHEER!", true, round_no)
	_playing = false
	if token == _turn_token:
		net_battle.request_cheer(round_no, result["hit_log"])
	else:
		_retake_turn()


# --- the boss talks --------------------------------------------------------


## Shows what the boss said since the last call: barks, the phase it entered, its quirk.
func _show_boss_lines() -> void:
	if not foe.is_boss():
		return
	var said := foe.lines_since(_lines_seen)
	_lines_seen = int(said["total"])
	for text: String in (said["lines"] as Array).slice(-2):
		_stage.caption(text, 2.4)
		await _wait(1.1)


# --- juice and sound -------------------------------------------------------


func _show_events(events: Array) -> void:
	for ev: Dictionary in events:
		var target: StringName = ev["target"]
		var pos := _stage.actor_pos(target)
		match ev["type"]:
			&"move_used":
				var actor: StringName = ev["actor"]
				var used := foe.move(ev["ref"])
				_stage.set_pose(actor, &"attack", 0.9)
				var used_name := _move_name(used) if used != null else String(ev["ref"])
				_stage.caption("%s uses %s!" % [_name_of(actor), used_name], 1.6)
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
			&"surge_staggered", &"enemy_staggered", &"shockwave":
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
					HllBattleStage.STATUS_COLORS.get(ev["ref"], Palette.UI_HIGHLIGHT),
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
