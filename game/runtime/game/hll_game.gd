class_name HllGame
extends Node
## The whole session loop: title, Day, Bedtime, Night battle, Morning results and
## back to Day, solo or with friends over the lobby.
##
## Solo runs the same code as the host with Net offline. The authority (solo or
## host) owns the CampaignState, picks every storylet, owns both memories and
## writes the morning. In co-op, clients mirror: they show the storylet the host
## announces, send their choice and their house actions as requests, and move to
## the next phase when HllSession says so.

signal phase_entered(phase: Phase.Id)
signal story_shown(storylet: HllStorylet)
signal story_closed
signal battle_started
signal results_shown(summary: Dictionary)
signal story_event
signal lobby_opened(message: String)
signal pause_changed(paused: bool)

const HOUSE_SCENE: PackedScene = preload("res://game/scenes/house/house.tscn")
const BATTLE_SCENE: PackedScene = preload("res://game/scenes/battle/battle.tscn")
const LOBBY_SCENE: PackedScene = preload("res://game/scenes/lobby/lobby.tscn")
const THEME: Theme = preload("res://game/ui/theme/hll_theme.tres")
const DEFAULT_ENEMY: StringName = &"sock_monster"
## One entry per Phase.Id. The result phase reuses the morning card.
const PHASE_CARDS: Array[String] = ["day", "bedtime", "night", "morning", "morning"]
const PHASE_TITLES: Array[String] = ["TROUBLE TIME", "BEDTIME", "NIGHT SHIFT", "MORNING", "RESULTS"]
const END_BANNER_SEC := 1.6
## Quality changes a client may ask the host to make for it, from its own house.
const RELAYED_KEYS: Array[StringName] = [
	&"suspicion", &"has_flashlight", &"vase_broken", &"dog_friend", &"cookies_eaten"
]
const MAX_SUSPICION_STEP := 40.0
## A client sends its accumulated suspicion decay this often.
const DECAY_FLUSH_SEC := 0.5

var campaign: CampaignState = CampaignState.new()
var memory: HllMemory = HllMemory.new()
var habits: HllMemory = HllMemory.new(HllLoopRules.habit_config())
## Who holds the battle items (warm bottles). Saved with the campaign.
var items: HllItemLedger = HllBattleItems.new_ledger()
var selector: HllStorySelector
var phase: Phase.Id = Phase.Id.DAY
var coop: bool = false
var in_game: bool = false
## Skips wipes, typewriters and waits. Tests only.
var instant: bool = false
var household: HllHousehold
var battle: HllBattle
var bubble: HllStoryBubble
var results: HllResultsCard
var title: HllTitle
var current_story: HllStorylet
var last_summary: Dictionary = {}
var party: Array = []
var owners: Dictionary = {}
var pause_menu: HllPauseMenu
## Where the host of a co-op game saves each morning.
var coop_save_path: String = HllSave.COOP_PATH
## Why the last "continue" did not load the save as it was ("" when it did), for example
## a damaged file, a recovered backup or a save from a newer version.
var load_notice: String = ""

var _world: Node2D
var _ui_root: Control
var _transition: HllPhaseTransition
var _lobby: Control
var _backdrop: Node2D
var _before: Dictionary = {}
var _story_queue: Array[Dictionary] = []
var _story_serial: int = 0
var _last_echo: String = ""
var _night_result: String = "none"
var _scratch: CampaignState
var _bedtime_reports: int = 0
var _bedtime_escaped: bool = false
## Bumped on every reset, so a phase left running from an abandoned game can stop itself.
var _epoch: int = 0
var _decay_pending: float = 0.0
var _decay_clock: float = 0.0
## peer id -> msec of its last accepted decay report (host).
var _decay_at: Dictionary = {}
var _autoplay: HllAutoplay
## Solo only: the authoritative phase. A co-op game uses Session.machine instead.
## The solo campaign keeps its own day counter, so the machine does not count days.
var _solo: HllPhaseMachine = HllPhaseMachine.new(false)
## The serial of the phase now running; `_phase_done` is only valid against it.
var _phase_serial: int = 0


func _ready() -> void:
	selector = HllStorySelector.from_registry(HllContent.shared())
	_build_layers()
	if Session.net == null:
		Session.setup(Net)
	Net.state_event.connect(_on_net_event)
	Net.register_handler(&"story_choice", _on_story_choice_request)
	Net.register_handler(&"house_q", _on_house_request)
	Net.register_handler(&"house_habit", _on_habit_request)
	Net.register_handler(&"bedtime_result", _on_bedtime_request)
	Net.register_handler(&"house_decay", _on_decay_request)
	HllSettings.load_settings()
	HllSettings.apply()
	Session.phase_changed.connect(_on_phase_changed)
	Session.returned_to_lobby.connect(_on_returned_to_lobby)
	var args := OS.get_cmdline_user_args()
	if "--smoke-test" in args:
		_smoke_test()
		return
	if HllAutoplay.wants(args):
		_autoplay = HllAutoplay.new()
		add_child(_autoplay)
		_autoplay.run(self, args)
		return
	for arg in args:
		if arg.begins_with("--shots="):
			show_title()
			var tour := HllShotTour.new()
			add_child(tour)
			tour.run(self, arg.trim_prefix("--shots="))
			return
	show_title()


func is_authority() -> bool:
	return not coop or Net.is_host()


func _process(delta: float) -> void:
	_flush_decay(delta)
	_auto_pick_for_gone_owner()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"cancel") and not event.is_echo() and in_game:
		get_viewport().set_input_as_handled()
		toggle_pause()


# --- pause ---------------------------------------------------------------------


func toggle_pause() -> void:
	if pause_menu != null:
		close_pause()
	elif in_game:
		open_pause()


## Solo stops the game. Co-op cannot stop the other players, so it only shows the menu.
func open_pause() -> void:
	if pause_menu != null:
		return
	pause_menu = HllPauseMenu.new()
	pause_menu.coop = coop
	pause_menu.resumed.connect(close_pause)
	pause_menu.title_requested.connect(_on_pause_title)
	_ui_root.add_child(pause_menu)
	get_tree().paused = not coop
	Audio.play_sfx(&"ui_click")
	pause_changed.emit(true)


func close_pause() -> void:
	if pause_menu == null:
		return
	pause_menu.queue_free()
	pause_menu = null
	get_tree().paused = false
	pause_changed.emit(false)


## Solo saves first. Co-op just leaves the game, which the others see as a drop.
func _on_pause_title() -> void:
	if in_game and not coop:
		_save_solo()
	close_pause()
	if coop:
		Net.leave()
	show_title()


func _build_layers() -> void:
	_world = Node2D.new()
	_world.name = "World"
	add_child(_world)
	var ui := CanvasLayer.new()
	ui.layer = 20
	add_child(ui)
	_ui_root = Control.new()
	_ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_root.theme = THEME
	ui.add_child(_ui_root)
	_ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bubble = HllStoryBubble.new()
	bubble.choice_picked.connect(_on_bubble_choice)
	_ui_root.add_child(bubble)
	_transition = HllPhaseTransition.new()
	add_child(_transition)


func _smoke_test() -> void:
	for action in [&"move_left", &"move_right", &"move_up", &"move_down", &"interact", &"confirm"]:
		if InputMap.action_get_events(action).is_empty():
			push_error("Missing input binding: %s" % action)
			get_tree().quit(1)
			return
	if selector.storylets.size() < 10:
		push_error("Story content did not load")
		get_tree().quit(1)
		return
	var problems := HllBattleData.check()
	if not problems.is_empty():
		push_error("Content problems:\n%s" % "\n".join(problems))
		get_tree().quit(1)
		return
	print("Game ready")
	get_tree().quit()


# --- title and lobby ---------------------------------------------------------


func show_title(message: String = "") -> void:
	_reset_world()
	in_game = false
	coop = false
	title = HllTitle.new()
	title.has_save = HllSave.exists()
	title.message = message
	title.continue_pressed.connect(start_solo.bind(true))
	title.solo_pressed.connect(start_solo.bind(false))
	title.coop_pressed.connect(open_lobby)
	title.quit_pressed.connect(get_tree().quit)
	_ui_root.add_child(title)
	_ui_root.move_child(title, 0)
	Audio.play_music(&"day_theme", 0.8)
	Audio.play_sfx(&"baby_giggle")


func open_lobby(message: String = "") -> void:
	_reset_world()
	Net.leave()
	in_game = false
	_lobby = LOBBY_SCENE.instantiate()
	_ui_root.add_child(_lobby)
	_ui_root.move_child(_lobby, 0)
	_lobby.back_pressed.connect(show_title)
	if message != "":
		_lobby.show_message(message)
	lobby_opened.emit(message)


func _on_returned_to_lobby(message: String) -> void:
	if in_game and coop:
		open_lobby(message)


func _on_phase_changed(next: Phase.Id) -> void:
	if _lobby == null and not (in_game and coop):
		return
	if not in_game:
		_begin_coop()
	_enter_phase(next)


## Every peer of a started co-op game calls this once, before its first phase.
func _begin_coop() -> void:
	coop = true
	in_game = true
	if _lobby != null:
		_lobby.queue_free()
		_lobby = null
	campaign = Net.state
	party = HllLoopRules.party_coop(Net.peers)["party"]
	if Net.is_host():
		campaign.rng_seed = randi()
		memory = HllMemory.new()
		habits = HllMemory.new(HllLoopRules.habit_config())
		HllLoopRules.learn_party(memory, campaign, party)
		habits.learn(HllLoopRules.HABIT_SNEAK, campaign, HllLoopRules.HABIT_START)
		items = HllBattleItems.new_ledger()
		Session.score_modifier = _cheer_scores


# --- starting a solo game ------------------------------------------------------


## Starts a new solo campaign, or resumes the saved one.
func start_solo(load_save: bool = false, seed_value: int = -1) -> void:
	_reset_world()
	coop = false
	in_game = true
	var saved: Dictionary = {}
	load_notice = ""
	if load_save:
		var result := HllSave.load_result()
		if result.ok():
			saved = HllSave.from_payload(result.payload)
			load_notice = result.message
		elif result.status != HllSaveCodec.Status.MISSING:
			load_notice = result.message
		if not load_notice.is_empty():
			push_warning("HllGame: %s" % load_notice)
	if saved.is_empty():
		campaign = CampaignState.new()
		campaign.rng_seed = randi() if seed_value < 0 else seed_value
		party = HllLoopRules.party_solo()
		memory = HllMemory.new()
		habits = HllMemory.new(HllLoopRules.habit_config())
		items = HllBattleItems.new_ledger()
		HllLoopRules.learn_party(memory, campaign, party)
		habits.learn(HllLoopRules.HABIT_SNEAK, campaign, HllLoopRules.HABIT_START)
	else:
		campaign = saved["campaign"]
		memory = saved["memory"]
		habits = saved["habits"]
		party = HllLoopRules.party_solo()
		items = _restored_items(saved["items"])
	_phase_serial = _solo.start(campaign.day_index).serial
	_enter_phase(Phase.Id.DAY)


# --- phases ------------------------------------------------------------------


func _enter_phase(next: Phase.Id) -> void:
	phase = next
	var epoch := _epoch
	bubble.hide_bubble()
	bubble.show_waiting(false)
	if next == Phase.Id.NIGHT and campaign.has_flag(&"bedtime_caught"):
		_phase_done()  # nobody got out of bed, so nobody fights
		return
	if next == Phase.Id.DAY and is_authority():
		HllLoopRules.start_new_day(campaign)
		_before = HllLoopRules.snapshot(campaign, memory, habits)
	var text := "DAY %d - %s" % [campaign.day_index + 1, PHASE_TITLES[next]]
	await _transition.play(text, _swap_phase.bind(next, epoch), instant, PHASE_CARDS[next])
	if epoch != _epoch:
		return
	phase_entered.emit(next)
	await _run_phase(next, epoch)


## Runs while the wipe covers the screen: replaces the old scene with the new one.
func _swap_phase(next: Phase.Id, epoch: int) -> void:
	if epoch != _epoch:
		return  # the game was abandoned during the wipe
	_free_scene()
	match next:
		Phase.Id.DAY:
			_build_house()
			household.start_day(_house_state())
			Audio.switch_day_night(false)
		Phase.Id.BEDTIME:
			_bedtime_reports = 0
			_bedtime_escaped = false
			_build_house()
			household.start_bedtime(_house_state())
			Audio.switch_day_night(true)
		Phase.Id.NIGHT:
			_build_backdrop(true)
			Audio.switch_day_night(true)
		Phase.Id.MORNING, Phase.Id.RESULT:
			_build_backdrop(false)
			Audio.switch_day_night(false)
	if household != null:
		household.process_mode = Node.PROCESS_MODE_DISABLED


func _run_phase(current: Phase.Id, epoch: int) -> void:
	if current == Phase.Id.MORNING:
		_night_result = _night_label()
	if current != Phase.Id.RESULT:
		await _run_story(current, epoch)
	if phase != current or epoch != _epoch:
		return
	match current:
		Phase.Id.DAY:
			_resume_house()
			household.start_day(_house_state())
		Phase.Id.BEDTIME:
			_resume_house()
			household.start_bedtime(_house_state())
		Phase.Id.NIGHT:
			if is_authority():
				_announce_battle()
		Phase.Id.MORNING:
			_phase_done()
		Phase.Id.RESULT:
			_finish_morning()


## The running phase is over. A repeated call for the same phase changes nothing.
func _phase_done() -> void:
	if coop:
		bubble.show_waiting(true)
		Net.set_ready(true)
		return
	var next := Phase.next(phase)
	if phase == Phase.Id.BEDTIME and campaign.has_flag(&"bedtime_caught"):
		next = Phase.Id.MORNING
	var moved := _solo.request(next, _phase_serial)
	if not moved.applied():
		return
	_phase_serial = moved.serial
	_enter_phase(next)


func _night_label() -> String:
	if campaign.has_flag(&"night_won"):
		return "won"
	return "lost" if campaign.has_flag(&"night_lost") else "none"


# --- scenes ------------------------------------------------------------------


func _reset_world() -> void:
	close_pause()
	_epoch += 1
	_solo.interrupt(&"abandoned")
	Session.score_modifier = Callable()
	_free_scene()
	for node: Node in [title, _lobby]:
		if is_instance_valid(node):
			node.queue_free()
	title = null
	_lobby = null
	bubble.hide_bubble()
	bubble.show_waiting(false)
	_story_queue.clear()
	# Wake any phase left waiting on a story, so it sees the new epoch and stops.
	story_event.emit()
	story_closed.emit()


func _free_scene() -> void:
	for node: Node in [household, battle, _backdrop, results]:
		if is_instance_valid(node):
			node.queue_free()
	household = null
	battle = null
	_backdrop = null
	results = null


func _build_house() -> void:
	household = HOUSE_SCENE.instantiate()
	household.auto_start = false
	household.demo_keys = false
	household.sneak_skill = float(campaign.get_q(&"mem_sneak", 1.0))
	household.day_finished.connect(_on_day_finished)
	household.escaped.connect(_on_escaped)
	household.habit_used.connect(_on_habit_used)
	_world.add_child(household)


func _resume_house() -> void:
	household.sneak_skill = float(campaign.get_q(&"mem_sneak", 1.0))
	household.process_mode = Node.PROCESS_MODE_INHERIT


func _build_backdrop(night: bool) -> void:
	_backdrop = Node2D.new()
	var room := Sprite2D.new()
	room.centered = false
	room.texture = load("res://assets/environments/room_%s.svg" % ("night" if night else "day"))
	_backdrop.add_child(room)
	for i in mini(party.size(), 3):
		var baby := HllBabySprite.new()
		var look: Dictionary = party[i]
		baby.dress(int(look.get("onesie", i)), int(look.get("skin", i)))
		baby.position = Vector2(170.0 + 120.0 * i, 380.0 + 26.0 * (i % 2))
		baby.scale = Vector2(0.6, 0.6)
		baby.set_face("sneaky" if night else "happy")
		_backdrop.add_child(baby)
	_world.add_child(_backdrop)


## Solo and host write to the campaign; a client keeps a scratch copy and asks the host.
func _house_state() -> CampaignState:
	if is_authority():
		return campaign
	if _scratch != null and _scratch.quality_changed.is_connected(_on_scratch_changed):
		_scratch.quality_changed.disconnect(_on_scratch_changed)
	_scratch = CampaignState.from_dict(campaign.to_dict())
	_scratch.quality_changed.connect(_on_scratch_changed)
	return _scratch


func _on_day_finished() -> void:
	if phase != Phase.Id.DAY:
		return
	await _pause(END_BANNER_SEC)
	if phase == Phase.Id.DAY:
		_phase_done()


func _on_escaped(success: bool) -> void:
	if phase != Phase.Id.BEDTIME:
		return
	if coop:
		Net.request_action(&"bedtime_result", {"escaped": success})
	elif not success:
		campaign.set_q(&"bedtime_caught", true)
	await _pause(END_BANNER_SEC)
	if phase == Phase.Id.BEDTIME:
		_phase_done()


func _on_habit_used(habit: StringName) -> void:
	if is_authority():
		HllLoopRules.practise(habits, campaign, habit)
	else:
		Net.request_action(&"house_habit", {"habit": habit})


func _pause(seconds: float) -> void:
	if instant:
		await get_tree().process_frame
	else:
		await get_tree().create_timer(seconds).timeout


# --- story ---------------------------------------------------------------------


## Authority picks and announces a storylet; everyone waits until its chain ends.
func _run_story(for_phase: Phase.Id, epoch: int) -> void:
	if is_authority():
		var picked := selector.begin(campaign, for_phase)
		var payload := {"id": String(picked.id) if picked != null else ""}
		if coop:
			Net.broadcast_event(&"story_show", payload)
		else:
			_queue_story(payload)
	while _story_queue.is_empty():
		await story_event
		if epoch != _epoch:
			return
	var next: Dictionary = _story_queue.pop_front()
	if String(next["id"]) == "":
		return
	var storylet := selector.find(StringName(next["id"]))
	if storylet == null:
		push_warning("HllGame: unknown storylet %s" % next["id"])
		return
	_show_story(storylet)
	await story_closed


func _queue_story(payload: Dictionary) -> void:
	_story_queue.append(payload)
	story_event.emit()


func _show_story(storylet: HllStorylet) -> void:
	current_story = storylet
	_story_serial += 1
	var text := storylet.render_text(campaign)
	_last_echo = HllNarrator.narrate(campaign, storylet.phase)
	if _last_echo != "":
		text += "\n\n[i]%s[/i]" % _last_echo
	var labels: Array[String] = []
	for choice: Dictionary in storylet.choices:
		labels.append(String(choice.get("label", "...")))
	bubble.instant = instant
	var night: bool = storylet.phase in [Phase.Id.BEDTIME, Phase.Id.NIGHT]
	bubble.show_story(text, labels, night, _speaker_for(storylet))
	Audio.play_sfx(&"ui_confirm")
	story_shown.emit(storylet)


## Who the portrait in the bubble shows: the narrator bear, unless the story names someone.
func _speaker_for(storylet: HllStorylet) -> StringName:
	var id := String(storylet.id)
	for pair: Array in [
		["parent", &"parent"],
		["dog", &"dog"],
		["lost", &"baby_scared"],
		["won", &"baby_happy"],
		["breakout", &"baby_sneaky"],
		["heist", &"baby_sneaky"],
		["night_open", &"baby_determined"],
	]:
		if id.contains(pair[0]):
			return pair[1]
	return &"narrator"


## A click on the bubble. Solo applies it, co-op asks the host.
func _on_bubble_choice(index: int) -> void:
	Audio.play_sfx(&"ui_click")
	var payload := {"index": index, "serial": _story_serial}
	if coop:
		Net.request_action(&"story_choice", payload)
	elif _on_story_choice_request(HllNet.HOST_ID, payload):
		_apply_choice_event(payload)


## Public so tests and the shot tour can click like a player.
func choose(index: int) -> void:
	_on_bubble_choice(index)


## Host (and solo) side of a choice: check it, apply it, name the follow-up.
func _on_story_choice_request(_sender: int, payload: Dictionary) -> bool:
	var index: Variant = payload.get("index")
	if current_story == null or not index is int or payload.get("serial") != _story_serial:
		return false
	var choices := current_story.choices
	var follow_up: StringName = &""
	if not choices.is_empty():
		if index < 0 or index >= choices.size():
			return false
		follow_up = selector.apply_choice(campaign, current_story, index)
	var next := selector.find(follow_up) if follow_up != &"" else null
	if next != null:
		selector.fire(campaign, next)
	payload["follow_up"] = String(follow_up) if next != null else ""
	return true


## Every peer, host included, reacts to an accepted choice.
func _apply_choice_event(payload: Dictionary) -> void:
	var follow_up := StringName(payload.get("follow_up", ""))
	var next := selector.find(follow_up) if follow_up != &"" else null
	if next != null:
		_show_story(next)
		return
	current_story = null
	bubble.hide_bubble()
	story_closed.emit()


# --- night ---------------------------------------------------------------------


func _announce_battle() -> void:
	var enemy: StringName = StringName(campaign.get_q(&"night_enemy", DEFAULT_ENEMY))
	if coop:
		Net.broadcast_event(&"battle_begin", {"enemy": enemy})
	else:
		_start_battle(enemy)


## A ledger holding the saved items. A saved set the ledger refuses is reported and
## replaced by a fresh ledger, so a damaged item list never blocks the campaign.
func _restored_items(saved: Dictionary) -> HllItemLedger:
	var ledger := HllBattleItems.new_ledger()
	var problem := ledger.restore(saved)
	if not problem.is_empty():
		push_warning("HllGame: saved items were not used: %s" % problem)
		return HllBattleItems.new_ledger()
	return ledger


func _start_battle(enemy: StringName) -> void:
	_free_scene()
	var options := {"memory": memory if is_authority() else null}
	if coop:
		var squad := HllLoopRules.party_coop(Net.peers)
		party = squad["party"]
		owners = squad["owners"]
		options.merge({"net": Net, "session": Session, "owners": owners})
	if is_authority():
		var ids: Array[StringName] = []
		for member: Dictionary in party:
			ids.append(StringName(member["id"]))
		for problem in HllBattleItems.restock(items, ids, campaign.day_index):
			push_warning("HllGame: battle items: %s" % problem)
		items.release_absent(HllBattleItems.SPOT)
		options["items"] = items
	battle = BATTLE_SCENE.instantiate()
	_world.add_child(battle)
	battle.finished.connect(_on_battle_finished)
	battle.start(campaign, party, enemy, options)
	battle_started.emit()


func _on_battle_finished(_won: bool) -> void:
	if phase == Phase.Id.NIGHT:
		_phase_done()


# --- morning ---------------------------------------------------------------------


func _finish_morning() -> void:
	if not is_authority():
		return  # the host announces the results
	var notes := HllLoopRules.end_day(campaign, memory, habits)
	var summary := HllLoopRules.build_summary(
		_before, campaign, memory, habits, _night_result, notes
	)
	if coop:
		_save_coop()
		Net.broadcast_event(&"morning_results", {"summary": summary})
		return
	campaign.day_index += 1
	_save_solo()
	_show_results(summary)


## A solo save that fails (a save from a newer version is never replaced) is reported and
## the game carries on.
func _save_solo() -> void:
	var err := HllSave.save_game(campaign, memory, habits, HllSave.PATH, items)
	if err != OK:
		push_warning("HllGame: solo save failed: %s" % error_string(err))


## The host keeps the co-op campaign. The day counter only rises when the next DAY
## starts, so the file is written from a copy that already points at that day.
func _save_coop() -> void:
	var copy := CampaignState.from_dict(campaign.to_dict())
	copy.day_index = campaign.day_index + 1
	var err := HllSave.save_game(copy, memory, habits, coop_save_path, items)
	if err != OK:
		push_warning("HllGame: co-op save failed: %s" % error_string(err))


func _show_results(summary: Dictionary) -> void:
	last_summary = summary
	var lines := _last_echo.split("\n", false)
	results = HllResultsCard.new()
	_ui_root.add_child(results)
	results.show_summary(summary, "\n".join(lines.slice(0, 2)))
	results.next_day_pressed.connect(_on_next_day)
	Audio.play_sfx(&"victory_sting" if summary["night"] == "won" else &"ui_confirm")
	results_shown.emit(summary)


func _on_next_day() -> void:
	if results != null:
		results.queue_free()
		results = null
	_phase_done()


# --- network events ------------------------------------------------------------


func _on_net_event(kind: StringName, payload: Dictionary) -> void:
	match kind:
		&"story_show":
			_queue_story(payload)
		&"story_choice":
			_apply_choice_event(payload)
		&"battle_begin":
			_start_battle(StringName(payload.get("enemy", DEFAULT_ENEMY)))
		&"morning_results":
			_show_results(payload["summary"])
		&"cheer":
			_show_cheer(float(payload.get("bonus", 0.0)))


func _on_scratch_changed(key: StringName, old_value: Variant, new_value: Variant) -> void:
	if not RELAYED_KEYS.has(key):
		return
	var old_number := float(old_value) if old_value != null else 0.0
	if key == &"suspicion" and float(new_value) <= old_number:
		_decay_pending += old_number - float(new_value)  # sent in batches by _flush_decay
		return
	Net.request_action(&"house_q", {"key": key, "old": old_number, "value": new_value})


## Host: a client's house changed one quality.
func _on_house_request(_sender: int, payload: Dictionary) -> bool:
	var key := StringName(payload.get("key", ""))
	var value: Variant = payload.get("value")
	if not Net.is_host() or not RELAYED_KEYS.has(key):
		return false
	if key == &"suspicion" or key == &"cookies_eaten":
		if not (value is float or value is int) or not payload.get("old") is float:
			return false
		var step := clampf(float(value) - float(payload["old"]), 0.0, MAX_SUSPICION_STEP)
		if key == &"suspicion":
			HllHouseholdRules.add_suspicion(campaign, step)
		else:
			campaign.add_q(key, minf(step, 3.0))
		return true
	if value != true:
		return false
	campaign.set_q(key, true)
	return true


func _on_habit_request(_sender: int, payload: Dictionary) -> bool:
	var habit := StringName(payload.get("habit", ""))
	if not Net.is_host() or not [HllLoopRules.HABIT_DOG, HllLoopRules.HABIT_SNEAK].has(habit):
		return false
	HllLoopRules.practise(habits, campaign, habit)
	return true


## Host: every baby reports whether it got out of its room.
func _on_bedtime_request(_sender: int, payload: Dictionary) -> bool:
	if not Net.is_host() or not payload.get("escaped") is bool:
		return false
	_bedtime_reports += 1
	_bedtime_escaped = _bedtime_escaped or payload["escaped"]
	if _bedtime_reports >= Net.peers.size():
		campaign.set_q(&"bedtime_caught", not _bedtime_escaped)
	return true


## Client: send the suspicion the local house decayed, a few times a second.
func _flush_decay(delta: float) -> void:
	if _decay_pending <= 0.0 or not coop or Net.is_host():
		_decay_pending = 0.0
		return
	_decay_clock += delta
	if _decay_clock < DECAY_FLUSH_SEC:
		return
	_decay_clock = 0.0
	Net.request_action(&"house_decay", {"amount": _decay_pending})
	_decay_pending = 0.0


## Host: a client's house let suspicion fade. Accepted only at the household's own rate.
func _on_decay_request(sender: int, payload: Dictionary) -> bool:
	if not Net.is_host():
		return false
	var now := Time.get_ticks_msec()
	var elapsed := float(now - int(_decay_at.get(sender, now - 1000))) / 1000.0
	var amount := HllLoopRules.clean_decay(payload.get("amount"), elapsed)
	if amount <= 0.0:
		return false
	_decay_at[sender] = now
	var current := float(campaign.get_q(&"suspicion", 0.0))
	campaign.set_q(&"suspicion", maxf(current - amount, 0.0))
	payload["amount"] = amount
	return true


# --- co-op helpers and dropped players ------------------------------------------


## Host: helpers (peers without a baby) lift every front-line score a little.
func _cheer_scores(scores: Dictionary, perfect: Dictionary) -> void:
	var helpers: Array = []
	for id: Variant in scores:
		if not owners.values().has(id):
			helpers.append(id)
	var bonus := HllLoopRules.apply_cheer(scores, perfect, helpers)
	if bonus > 0.0:
		Net.broadcast_event(&"cheer", {"bonus": bonus})


func _show_cheer(bonus: float) -> void:
	var note := HllUi.label("CHEER! +%d%%" % roundi(bonus * 100.0), 36, Palette.PERFECT, 10)
	note.position = Vector2(380, 70)
	_ui_root.add_child(note)
	HllUi.pop_in(note)
	var tween := note.create_tween()
	tween.tween_interval(0.9)
	tween.tween_property(note, "modulate:a", 0.0, 0.4)
	tween.tween_callback(note.queue_free)


## Host: the battle waits 40 seconds for a baby's owner. When that player has left,
## pick for them at once (the battle's own auto-pick, called early).
func _auto_pick_for_gone_owner() -> void:
	if battle == null or not coop or not Net.is_host() or not battle.coop:
		return
	battle.auto_pick_for_absent_owner(Net.peers.keys())
