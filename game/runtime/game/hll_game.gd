class_name HllGame
extends HllGameShell
## The whole session loop: title, Day, Bedtime, Night battle, Morning results and
## back to Day, solo or with friends over the lobby.
##
## Solo runs the same code as the host with Net offline. The authority (solo or
## host) owns the CampaignState, the household (HllHomeFront around an
## HllHouseholdEngine), the story (HllStoryFront around an HllStoryEngine), both
## memories, and writes the morning. In co-op, clients mirror: they show the storylet
## the host announces, send their vote and their house actions as requests, and move to
## the next phase when HllSession says so.

signal phase_entered(phase: Phase.Id)
signal story_shown(storylet: HllStorylet)
signal story_closed
signal battle_started
signal results_shown(summary: Dictionary)
signal story_event
signal lobby_opened(message: String)

const HOUSE_SCENE: PackedScene = preload("res://game/scenes/house/house.tscn")
const BATTLE_SCENE: PackedScene = preload("res://game/scenes/battle/battle.tscn")
const LOBBY_SCENE: PackedScene = preload("res://game/scenes/lobby/lobby.tscn")
const THEME: Theme = preload("res://game/ui/theme/hll_theme.tres")
const DEFAULT_ENEMY: StringName = &"sock_monster"
## One entry per Phase.Id. The result phase reuses the morning card.
const PHASE_CARDS: Array[String] = ["day", "bedtime", "night", "morning", "morning"]
const PHASE_TITLES: Array[String] = ["TROUBLE TIME", "BEDTIME", "NIGHT SHIFT", "MORNING", "RESULTS"]
const END_BANNER_SEC := 1.6
const STORY_CHOICE_KIND: StringName = &"story_choice"
const STORY_SHOW_KIND: StringName = &"story_show"
const STORY_OUTCOME_KIND: StringName = &"story_outcome"
## The baby a solo player plays in the house.
const SOLO_ACTOR: StringName = &"ana"

var campaign: CampaignState = CampaignState.new()
var memory: HllMemory = HllMemory.new()
var habits: HllMemory = HllMemory.new(HllLoopRules.habit_config())
## Who holds what: the household's things and the battle's warm bottles, in the
## household's ledger. Saved with the campaign.
var items: HllItemLedger = HllBattleItems.new_ledger()
## Every storylet, for showing the one the authority announced (every peer has it).
var selector: HllStorySelector
## The authority's story: the engine, the narration and the party's votes.
var story: HllStoryFront = HllStoryFront.new()
## What the nights paid, what the babies remember and how they grow (HllGrowthFront). The
## authority runs it; a client holds only this machine's own files and the replicated copy.
var growth: HllGrowthFront = HllGrowthFront.new()
## What the narrator, the household and the neighbours have already said, so a line is
## not repeated until the pool is used up. Saved in the campaign section `variety`.
var variety: HllVariety = HllVariety.new()
## The progressive world, the shared novelty history, the reputation and the ending (D210).
var world_front: HllWorldFront = HllWorldFront.new()
var fights: HllBattleFront = HllBattleFront.new()  # sequences, bosses, body states (D200)
## The household, on every peer: the authority's household or a client's link to it.
var home: HllHomeFront
var phase: Phase.Id = Phase.Id.DAY
## Skips wipes, typewriters and waits. Tests only.
var instant: bool = false
var household: HllHousehold
var battle: HllBattle
var bubble: HllStoryBubble
var results: HllResultsCard
## The ending, while it is on screen.
var epilogue: HllEpilogueCard
## The growth chores: paying a night, the notices, the workshop.
var desk: HllGrowthDesk = HllGrowthDesk.new(growth, Net, _growth_seat, _save_now)
## The life chores: the crafting table, the sticker stand, a mentor's help in a fight.
var life_desk: HllLifeDesk = HllLifeDesk.new(growth, Net, _growth_seat)
var title: HllTitle
var current_story: HllStorylet
var last_summary: Dictionary = {}
var party: Array = []
var owners: Dictionary = {}
## The campaign seed a new co-op game starts with; below 0 a random one (the autoplay driver
## sets it so a test plays the same nights every run).
var coop_seed: int = -1
## Where the host of a co-op game saves each morning.
var coop_save_path: String = HllSave.COOP_PATH
## This machine's own files of stickers and cosmetics (see HllGrowthFront). A test or a demo
## points them elsewhere so a real player's files are never touched.
var personal_progress_path: String = HllPersonalProgress.PATH
var player_file_path: String = HllPlayerData.PATH
## Why the last "continue" did not load the save as it was ("" when it did), for example
## a damaged file, a recovered backup or a save from a newer version.
var load_notice: String = ""

var _world: Node2D
var _transition: HllPhaseTransition
var _lobby: Control
var _backdrop: Node2D
var _before: Dictionary = {}
var _story_queue: Array[Dictionary] = []
var _story_serial: int = 0
## The offer on screen: {id, serial, choices, cues}.
var _offer: Dictionary = {}
## Host: the memories of a checkpoint the lobby is hosting, until the game begins.
var _resumed_memories: Dictionary = {}
## Host: the growth sections of that checkpoint (plain data), likewise.
var _resumed_growth: Dictionary = {}
var _resumed_world: Dictionary = {}
var _last_echo: String = ""
var _night_result: String = "none"
## Bumped on every reset, so a phase left running from an abandoned game can stop itself.
var _epoch: int = 0
var _autoplay: HllAutoplay
## Solo only: the authoritative phase. A co-op game uses Session.machine instead.
## The solo campaign keeps its own day counter, so the machine does not count days.
var _solo: HllPhaseMachine = HllPhaseMachine.new(false)
## The serial of the phase now running; `_phase_done` is only valid against it.
var _phase_serial: int = 0


func _ready() -> void:
	selector = HllStorySelector.from_registry(HllContent.shared())
	growth.personal_path = personal_progress_path
	growth.player_path = player_file_path
	home = HllHomeFront.new(Net)
	world_front.begin(campaign, variety)
	_build_layers()
	if Session.net == null:
		Session.setup(Net)
	Net.state_event.connect(_on_net_event)
	Net.peers_changed.connect(_on_peers_changed)
	var problem := Net.register_action(
		STORY_CHOICE_KIND, HllStoryFront.choice_spec(), _on_story_choice_request
	)
	assert(problem.is_empty(), problem)
	home.register(Net)
	problem = HllCheckpoint.declare_memory(Net, _memory_tables)
	assert(problem.is_empty(), problem)
	problem = HllGrowthFront.declare(Net, growth.state)
	assert(problem.is_empty(), problem)
	problem = HllWorldFront.declare(Net, world_front.state)
	assert(problem.is_empty(), problem)
	problem = fights.attach(Net, home)
	assert(problem.is_empty(), problem)
	problem = Net.register_action(
		HllGrowthFront.BUY_KIND, HllGrowthFront.buy_spec(), desk.on_buy_request
	)
	assert(problem.is_empty(), problem)
	problem = life_desk.register(story, _on_story_show, func() -> HllBattle: return battle)
	life_desk.box.offered = func() -> String:
		return String(current_story.id) if current_story else ""
	assert(problem.is_empty(), problem)
	home.verb_accepted.connect(_on_verb_accepted)
	Net.replica_changed.connect(desk.on_replica_changed)
	Net.action_rejected.connect(desk.on_action_rejected)
	HllSettings.load_settings()
	HllSettings.apply()
	Session.phase_changed.connect(_on_phase_changed)
	title_requested.connect(_on_title_requested)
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
	if in_game and not get_tree().paused:
		home.advance(delta)
		_wait_for_votes(delta)


## Host of a co-op game: a choice the party has not settled in time settles with the votes
## it has (see HllStoryFront.VOTE_SECONDS).
func _wait_for_votes(delta: float) -> void:
	if coop and Net.is_host() and story.engine != null and story.wait(delta):
		_settle_story()


## The player chose the title in the pause menu. Solo saves first. Co-op just leaves the
## game, which the others see as a drop.
func _on_title_requested() -> void:
	if in_game and not coop:
		HllGameSaves.solo(self)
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
	var problem := HllGameChecks.smoke_problem(selector)
	if not problem.is_empty():
		push_error(problem)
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
	Audio.play_cue(&"menu", 0.8)
	Audio.play_sfx(&"baby_giggle")


func open_lobby(message: String = "") -> void:
	_reset_world()
	Net.leave()
	in_game = false
	Audio.play_cue(&"lobby", 0.8)
	_lobby = LOBBY_SCENE.instantiate()
	_ui_root.add_child(_lobby)
	_ui_root.move_child(_lobby, 0)
	_lobby.back_pressed.connect(show_title)
	_lobby.resumed.connect(_on_resumed)
	if message != "":
		_lobby.show_message(message)
	lobby_opened.emit(message)


## Host: the lobby is hosting a saved checkpoint. Its memories carry on in the new game.
func _on_resumed(checkpoint: Dictionary) -> void:
	_resumed_memories = HllCheckpoint.memories_of(checkpoint)
	_resumed_growth = HllCheckpoint.growth_of(checkpoint)
	_resumed_world = HllCheckpoint.world_of(checkpoint)
	fights.resume_from(checkpoint)


## Host: the memory and habit tables, as the replicated memory domain carries them.
func _memory_tables() -> Dictionary:
	return {
		"memory": HllSaveCodec.plain_data(memory.to_dict()),
		"habits": HllSaveCodec.plain_data(habits.to_dict()),
	}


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
	var squad := HllLoopRules.party_coop(Net.peers)
	party = squad["party"]
	owners = squad["owners"]
	var mine: StringName = _baby_of(Net.local_id())
	home.coop = true
	if Net.is_host():
		if _resumed_memories.is_empty():
			campaign.rng_seed = randi() if coop_seed < 0 else coop_seed
			memory = HllMemory.new()
			habits = HllMemory.new(HllLoopRules.habit_config())
		else:
			memory = _resumed_memories["memory"]
			habits = _resumed_memories["habits"]
			_resumed_memories = {}
		HllLoopRules.learn_party(memory, campaign, party)
		if not habits.has_memory(HllLoopRules.HABIT_SNEAK):
			habits.learn(HllLoopRules.HABIT_SNEAK, campaign, HllLoopRules.HABIT_START)
		_begin_world(_resumed_world)
		_resumed_world = {}
		growth.begin(
			campaign,
			memory,
			habits,
			_party_ids(),
			HllGrowthFront.from_state(_resumed_growth, memory, habits)
		)
		_resumed_growth = {}
		home.progress = growth.progress
		home.life = growth.life.effects
		home.arena = fights.begin()
		home.begin(campaign, habits, _party_ids(), mine)
		home.seat(Net.peers, owners)
		items = home.host.engine.ledger
		story.begin(campaign)
		story.engine.tokens = growth.life.social.tokens
		story.narration.variety = variety
		world_front.bind(Session.machine)
		_refresh_voters()
	else:
		growth.begin_client()
		home.begin_client(campaign, mine)


## The playable characters of the authority's game: the party's babies, or the solo baby.
func _actor_ids() -> Array[StringName]:
	if coop:
		return _party_ids()
	var solo: Array[StringName] = [SOLO_ACTOR]
	return solo


## The baby a peer plays, or &"" for a helper.
func _baby_of(peer_id: int) -> StringName:
	for baby: Variant in owners:
		if int(owners[baby]) == peer_id:
			return StringName(baby)
	return &""


func _party_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for member: Dictionary in party:
		ids.append(StringName(member["id"]))
	return ids


## Host: the babies whose players are here vote on story choices. A player who left stops
## holding the choice up, and the story is told they are away.
func _refresh_voters() -> void:
	if not coop or not Net.is_host() or story.engine == null:
		return
	var voters: Array[StringName] = []
	for baby: Variant in owners:
		var here: bool = Net.peers.has(int(owners[baby]))
		if here:
			voters.append(StringName(baby))
		var changed := story.set_away(StringName(baby), not here)
		if not changed.is_empty():
			Net.broadcast_event(STORY_SHOW_KIND, changed)
	story.set_voters(voters)
	if story.ready():
		_settle_story()


func _on_peers_changed() -> void:
	if in_game and coop and Net.is_host():
		home.seat(Net.peers, owners)
		_refresh_voters()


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
	party = HllLoopRules.party_solo()
	var journal: HllStoryJournal = null
	if saved.is_empty():
		campaign = CampaignState.new()
		campaign.rng_seed = randi() if seed_value < 0 else seed_value
		memory = HllMemory.new()
		habits = HllMemory.new(HllLoopRules.habit_config())
		HllLoopRules.learn_party(memory, campaign, party)
		habits.learn(HllLoopRules.HABIT_SNEAK, campaign, HllLoopRules.HABIT_START)
	else:
		campaign = saved["campaign"]
		memory = saved["memory"]
		habits = saved["habits"]
		journal = saved["story"]
	_begin_world(saved.get("sections", {}))
	growth.begin(campaign, memory, habits, [SOLO_ACTOR], saved)
	home.progress = growth.progress
	home.life = growth.life.effects
	home.arena = fights.begin(saved)
	home.coop = false
	var refused := home.begin(campaign, habits, [SOLO_ACTOR], SOLO_ACTOR, saved)
	if not refused.is_empty():
		push_warning("HllGame: the saved household was not used: %s" % refused)
	items = home.host.engine.ledger
	story.begin(campaign, journal)
	story.engine.tokens = growth.life.social.tokens
	story.narration.variety = variety
	world_front.bind(_solo)
	story.set_voters([SOLO_ACTOR])
	_solo.day = campaign.day_index
	_phase_serial = _solo.start(campaign.day_index).serial
	_enter_phase(Phase.Id.DAY)


## The authority starts the world layer on a fresh variety history (D210); `saved` holds the
## saved sections of a resumed game. The growth and the fights then share the world's unlock
## list and the variety's novelty history (D231).
func _begin_world(saved: Dictionary) -> void:
	variety = HllVariety.new()
	world_front.begin(campaign, variety, saved)
	growth.unlocks = world_front.world.unlocks
	growth.novelty = variety.novelty
	fights.unlocks = world_front.world.unlocks
	fights.novelty = variety.novelty
	home.visitor = world_front.visitor


# --- phases ------------------------------------------------------------------


func _enter_phase(next: Phase.Id) -> void:
	phase = next
	var epoch := _epoch
	bubble.hide_bubble()
	bubble.show_waiting(false)
	if next == Phase.Id.NIGHT and campaign.has_flag(&"bedtime_caught"):
		_phase_done()  # nobody got out of bed, so nobody fights
		return
	if is_authority():
		_household_enters(next)
	if next == Phase.Id.DAY and is_authority():
		HllLoopRules.start_new_day(campaign)
		var refused := world_front.start_day(campaign, home.host.engine)
		if not refused.is_empty():
			push_warning("HllGame: no day plan: %s" % refused)
		_before = HllLoopRules.snapshot(campaign, memory, habits)
	var text := "DAY %d - %s" % [campaign.day_index + 1, PHASE_TITLES[next]]
	if next == Phase.Id.DAY and not world_front.title().is_empty():
		text += " (%s)" % world_front.title()
	await _transition.play(text, _swap_phase.bind(next, epoch), instant, PHASE_CARDS[next])
	if epoch != _epoch:
		return
	phase_entered.emit(next)
	await _run_phase(next, epoch)


## The household follows the phase. At night the babies leave what they carry at home, so
## the battle bottle is the only thing in their hands.
func _household_enters(next: Phase.Id) -> void:
	var moved := home.enter_phase(next, campaign.day_index)
	world_front.deeds.on_household(moved.events, campaign.day_index)
	if not moved.ok():
		# A game resumed from a checkpoint starts mid-day with a new household.
		home.catch_up(next, campaign.day_index)
		items = home.host.engine.ledger
	if next == Phase.Id.NIGHT:
		for problem in home.host.put_down_for_night():
			push_warning("HllGame: household items: %s" % problem)


## Runs while the wipe covers the screen: replaces the old scene with the new one.
func _swap_phase(next: Phase.Id, epoch: int) -> void:
	if epoch != _epoch:
		return  # the game was abandoned during the wipe
	_free_scene()
	Audio.stage_index = int(campaign.get_q(&"scene_stage", 0)) if campaign != null else 0
	HllPortraits.baby_age = HllRigLibrary.AGES[clampi(
		Audio.stage_index, 0, HllRigLibrary.AGES.size() - 1
	)]
	match next:
		Phase.Id.DAY:
			_build_house()
			household.start_day()
			Audio.switch_day_night(false)
		Phase.Id.BEDTIME:
			_build_house()
			household.start_bedtime()
			Audio.switch_day_night(true, 1.2, &"bedtime")
		Phase.Id.NIGHT:
			_build_backdrop(true)
			Audio.switch_day_night(true)
		Phase.Id.MORNING:
			_build_house()
			household.start_dawn()
			Audio.switch_day_night(false)
		Phase.Id.RESULT:
			_build_backdrop(false)
			Audio.switch_day_night(false, 1.2, &"results")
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
			household.start_day()
		Phase.Id.BEDTIME:
			_resume_house()
			household.start_bedtime()
		Phase.Id.NIGHT:
			if is_authority():
				_announce_battle()
		Phase.Id.MORNING:
			_resume_house()
			household.start_dawn()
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
	if next == Phase.Id.DAY:
		_solo.day = campaign.day_index  # the owner keeps the day (counts_days is off)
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
	desk.drop_workshop()
	life_desk.drop_panels()


func _build_house() -> void:
	household = HOUSE_SCENE.instantiate()
	household.auto_start = false
	household.demo_keys = false
	household.sneak_skill = float(campaign.get_q(&"mem_sneak", 1.0))
	household.link = home.link
	household.day_finished.connect(_on_day_finished)
	household.escaped.connect(_on_escaped)
	household.dawn_finished.connect(_on_dawn_finished)
	household.panel_requested.connect(life_desk.on_panel.bind(_ui_root))
	_world.add_child(household)


func _resume_house() -> void:
	household.sneak_skill = float(campaign.get_q(&"mem_sneak", 1.0))
	household.process_mode = Node.PROCESS_MODE_INHERIT


func _build_backdrop(night: bool) -> void:
	_backdrop = HllBackdrop.build(night, party)
	_world.add_child(_backdrop)


func _on_day_finished() -> void:
	if phase != Phase.Id.DAY:
		return
	await _pause(END_BANNER_SEC)
	if phase == Phase.Id.DAY:
		_phase_done()


func _on_escaped(success: bool) -> void:
	if phase != Phase.Id.BEDTIME:
		return
	home.report_bedtime(success, household.baby.position)
	await _pause(END_BANNER_SEC)
	if phase == Phase.Id.BEDTIME:
		_phase_done()


## The household decided how this baby's walk home went.
func _on_dawn_finished(_result: String) -> void:
	if phase != Phase.Id.MORNING:
		return
	await _pause(END_BANNER_SEC)
	if phase == Phase.Id.MORNING:
		_phase_done()


func _pause(seconds: float) -> void:
	if instant:
		await get_tree().process_frame
	else:
		await get_tree().create_timer(seconds).timeout


# --- story ---------------------------------------------------------------------


## Authority offers the phase's storylet; everyone waits until its chain ends.
func _run_story(for_phase: Phase.Id, epoch: int) -> void:
	if is_authority():
		var offer := story.offer(for_phase)
		if coop:
			Net.broadcast_event(STORY_SHOW_KIND, offer)
		else:
			_queue_story(offer)
	while _story_queue.is_empty():
		await story_event
		if epoch != _epoch:
			return
	var next: Dictionary = _story_queue.pop_front()
	if not _show_offer(next):
		return
	await story_closed


func _queue_story(payload: Dictionary) -> void:
	_story_queue.append(payload)
	story_event.emit()


## Shows an offer. Returns false when it names no storylet this game knows.
func _show_offer(offer: Dictionary) -> bool:
	var storylet := selector.find(StringName(offer.get("id", "")))
	if storylet == null:
		if String(offer.get("id", "")) != "":
			push_warning("HllGame: unknown storylet %s" % offer["id"])
		return false
	current_story = storylet
	_offer = offer
	_story_serial = int(offer.get("serial", 0))
	var said := HllStoryText.compose(storylet, offer, campaign, variety)
	_last_echo = said["echo"]
	bubble.instant = instant
	var night: bool = storylet.phase in [Phase.Id.BEDTIME, Phase.Id.NIGHT]
	bubble.show_story(said["text"], said["labels"], night, said["portrait"])
	Audio.play_sfx(&"ui_confirm")
	var voice := HllVoice.get_voice()
	if voice != null and not instant:
		voice.speak_plan(said["voice"])
	story_shown.emit(storylet)
	return true


## A click on the bubble's `button`. It is a vote for the choice that button shows: solo
## settles it at once, co-op sends it to the host.
func _on_bubble_choice(button: int) -> void:
	Audio.play_sfx(&"ui_click")
	var voice := HllVoice.get_voice()
	if voice != null:
		voice.stop()
	var shown: Array = _offer.get("choices", [])
	if button < 0 or button >= shown.size():
		return
	var payload := {"index": int(shown[button]), "serial": _story_serial}
	if coop:
		Net.request_action(STORY_CHOICE_KIND, payload)
		bubble.show_waiting(true)
		return
	var refused: Variant = _on_story_choice_request(HllNet.HOST_ID, payload)
	if refused is String:
		push_warning("HllGame: choice refused: %s" % refused)


## Public so tests and the shot tour can click like a player. `button` counts the choices
## on screen.
func choose(button: int) -> void:
	_on_bubble_choice(button)


## Authority side of a vote. The voter is the sender's baby (a helper has none). Returns true
## when the vote counts, or why it does not; the choice settles once everyone has voted.
func _on_story_choice_request(sender: int, payload: Dictionary) -> Variant:
	var voter: StringName = SOLO_ACTOR if not coop else _baby_of(sender)
	if voter == &"":
		return "Helpers cheer, the babies choose."
	var problem := story.vote(voter, int(payload["index"]), int(payload["serial"]))
	if not problem.is_empty():
		return problem
	if story.ready():
		# Co-op settles after the vote's own broadcast, so every peer sees them in order.
		if coop:
			_settle_story.call_deferred()
		else:
			_settle_story()
	return true


## Authority: the party's choice is settled. The household takes in what it changed.
func _settle_story() -> void:
	if story.current == null:
		return
	fights.note_story(_party_ids(), story.current.storylet.id)
	var outcome := story.settle()
	home.adopt_story()
	if coop:
		Net.broadcast_event(STORY_OUTCOME_KIND, outcome)
	else:
		_apply_outcome(outcome)


## Every peer, host included, shows what the settled choice led to.
func _apply_outcome(outcome: Dictionary) -> void:
	if int(outcome.get("serial", -1)) != _story_serial:
		return
	bubble.show_waiting(false)
	var next: Dictionary = outcome.get("next", {})
	if not next.is_empty() and _show_offer(next):
		return
	current_story = null
	_offer = {}
	bubble.hide_bubble()
	story_closed.emit()


# --- night ---------------------------------------------------------------------


func _announce_battle() -> void:
	var enemy := fights.choose_foe(campaign, campaign.get_q(&"night_enemy", DEFAULT_ENEMY))
	if coop:
		Net.broadcast_event(&"battle_begin", {"enemy": enemy})
	else:
		_start_battle(enemy)


func _start_battle(enemy: StringName) -> void:
	_free_scene()
	var options := {"memory": memory if is_authority() else null}
	if coop:
		var squad := HllLoopRules.party_coop(Net.peers)
		party = squad["party"]
		owners = squad["owners"]
		var cheer := HllCheerNote.scorer(Net, world_front.deeds.cheer_hook(campaign, _party_ids()))
		options.merge({"net": Net, "owners": owners, "cheer": cheer})
	if is_authority():
		var ids: Array[StringName] = []
		for member: Dictionary in party:
			ids.append(StringName(member["id"]))
		for problem in HllBattleItems.restock(items, ids, campaign.day_index):
			push_warning("HllGame: battle items: %s" % problem)
		items.release_absent(HllBattleItems.SPOT)
		options["items"] = items
		options["home"] = home.host.engine
		options["progress"] = growth.progress
		options["life"] = growth.life.effects
		options["on_move"] = _on_battle_move
		options.merge(fights.battle_options())
	options["mentor_cards"] = life_desk.mentor_cards
	options["call_mentor"] = life_desk.call_mentor
	var age: StringName = HllRigLibrary.AGES[clampi(
		life_desk.scene_stage(), 0, HllRigLibrary.AGES.size() - 1
	)]
	for member: Dictionary in party:
		member["age"] = age
	battle = BATTLE_SCENE.instantiate()
	_world.add_child(battle)
	battle.finished.connect(_on_battle_finished)
	battle.start(campaign, party, enemy, options)
	battle_started.emit()


func _on_battle_finished(_won: bool) -> void:
	if phase == Phase.Id.NIGHT:
		if is_authority():
			var fought := battle.engine if battle != null else null
			var enemy: StringName = battle.enemy.id if battle != null else DEFAULT_ENEMY
			desk.pay_night(campaign, fought, enemy, _night_label())
			world_front.note_battle_end(_night_label(), fought, _actor_ids(), campaign)
		_phase_done()


func _on_verb_accepted(verb: StringName, baby: StringName, kind: StringName) -> void:
	if is_authority() and HllVisitor.GESTURES.has(verb):
		world_front.visits.note(verb, baby, home.host.engine.second, campaign)
	elif is_authority():
		growth.note_verb(verb, baby, campaign)
		world_front.note_verb(verb, kind, baby, campaign, home.host.room_of(baby))


func _on_battle_move(move_id: StringName, actor_id: StringName) -> void:
	growth.note_move(move_id, actor_id, campaign)
	world_front.note_move(move_id, actor_id, campaign)
	fights.note_move(actor_id, move_id)


# --- morning ---------------------------------------------------------------------


func _finish_morning() -> void:
	if not is_authority():
		return  # the host announces the results
	var notes := HllLoopRules.end_day(campaign, memory, habits)
	growth.dawn(campaign)
	notes.append_array(desk.notes())
	var actors := _actor_ids()
	notes.append_array(world_front.morning(campaign, home.host.engine, actors))
	if (
		world_front.finale_ready(
			campaign, growth.legacy, growth.life.catalogue.final_index(), actors
		)
		and finish_generation().ok()
	):
		return
	home.adopt_campaign()
	var summary := HllLoopRules.build_summary(
		_before, campaign, memory, habits, _night_result, notes
	)
	if not growth.life.elder_lines.is_empty():
		summary["elder"] = growth.life.elder_lines[0]
	if coop:
		HllGameSaves.coop(self)
		# The clients get the day's last changes before the card that sums them up.
		Net.replication.flush()
		Net.broadcast_event(&"morning_results", {"summary": summary})
		return
	campaign.day_index += 1
	HllGameSaves.solo(self)
	_show_results(summary)


## Who this peer is, for the growth desk.
func _growth_seat() -> HllGrowthSeat:
	var here := HllGrowthSeat.new()
	here.authority = is_authority()
	here.coop = coop
	here.phase = phase
	here.me = _baby_of(Net.local_id()) if coop else SOLO_ACTOR
	here.actors = _actor_ids()
	here.owners = owners
	return here


## The authority's save, written now.
func _save_now() -> void:
	if coop:
		HllGameSaves.coop(self)
	else:
		HllGameSaves.solo(self)


## Authority: ends this generation with the ending the party earned (see HllGameEnding).
func finish_generation() -> HllEndingHandoff.Result:
	return HllGameEnding.finish(self)


## The campaign as it would be saved now, with every section (see HllSave.payload_of).
func payload_now() -> Dictionary:
	return HllGameSaves.payload(self, campaign)


func _show_results(summary: Dictionary) -> void:
	last_summary = summary
	var lines := _last_echo.split("\n", false)
	results = HllResultsCard.new()
	_ui_root.add_child(results)
	results.show_summary(summary, "\n".join(lines.slice(0, 2)))
	results.next_day_pressed.connect(_on_next_day)
	results.workshop_pressed.connect(desk.open_workshop.bind(results))
	results.stand_pressed.connect(life_desk.open_stand.bind(results))
	Audio.play_sfx(&"victory_sting" if summary["night"] == "won" else &"ui_confirm")
	results_shown.emit(summary)


func _on_next_day() -> void:
	desk.drop_workshop()
	life_desk.drop_panels()
	if results != null:
		results.queue_free()
		results = null
	_phase_done()


# --- network events ------------------------------------------------------------


func _on_net_event(kind: StringName, payload: Dictionary) -> void:
	match kind:
		STORY_SHOW_KIND:
			_on_story_show(payload)
		STORY_OUTCOME_KIND:
			_apply_outcome(payload)
		&"battle_begin":
			_start_battle(StringName(payload.get("enemy", DEFAULT_ENEMY)))
		&"morning_results":
			_show_results(payload["summary"])
		HllGameEnding.EPILOGUE_KIND:
			if not Net.is_host():
				HllGameEnding.show(self, payload)
		HllGrowthFront.NOTICE_KIND:
			desk.on_reward_notices(payload)
		HllLifeDesk.RESULT_KIND:
			life_desk.on_result(payload)
		&"cheer":
			HllUi.cheer_note(_ui_root, float(payload.get("bonus", 0.0)))
		_:
			home.on_net_event(kind, payload)


## A storylet the host announced. One that replaces the storylet on screen (a player left
## and a stand-in plays) is shown at once; otherwise it waits for its phase.
func _on_story_show(payload: Dictionary) -> void:
	if current_story != null and int(payload.get("serial", 0)) > _story_serial:
		if not _show_offer(payload):
			_apply_outcome({"serial": _story_serial, "next": {}})
		return
	_queue_story(payload)
