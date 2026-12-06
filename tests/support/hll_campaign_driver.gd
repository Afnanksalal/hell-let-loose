class_name HllCampaignDriver
extends RefCounted
## A seeded solo campaign played headless, with no scenes, from the first day to the ending and
## into the next generation. It holds the same authoritative layers HllGame holds (the phase
## machine, the household, the story, the battle, the world, the growth, the life systems, the
## reputation and the saves) and calls them at the same points, in the same order, with the
## same arguments: `start_new` and `resume` are HllGame.start_solo, `_enter_phase` and
## `_run_phase` are its namesakes, `_finish_morning` is HllGame._finish_morning, and so on.
## What the scenes would do (walls, sprites, waits) is replaced by code that plays the
## baby (HllCampaignHome) and the battle (HllCampaignNight).
##
## Everything it chooses is a function of the seed, the day and a label, never of a stream, so
## a campaign that is saved and loaded at a morning goes on exactly as one that was not.
##
## The driver only reads the game's layers through their public entry points. It never sets a
## stage, a flag or a quality to get the campaign somewhere.

const SOLO_ACTOR: StringName = &"ana"
const DEFAULT_ENEMY: StringName = &"sock_monster"
## The most days `play_until_ending` plays before it gives up and says why.
const DEFAULT_DAY_LIMIT: int = 400
## The arc stand-in: the days of a stage before the first arc, and between two arcs.
const ARC_FIRST_DAYS: int = 8
const ARC_EVERY_DAYS: int = 8

var seed_value: int = 1
## How well the player plays, 0..1: the share of notes and sequence events it lands.
var skill: float = 0.9
## Complete the stage arcs that no shipped storylet can complete (see `_stand_in_arcs`).
var arc_stand_in: bool = false
var arcs_stood_in: Array[Dictionary] = []
var save_path: String = ""
var personal_path: String = ""
var player_path: String = ""

var campaign: CampaignState = CampaignState.new()
var memory: HllMemory = HllMemory.new()
var habits: HllMemory = HllMemory.new(HllLoopRules.habit_config())
var items: HllItemLedger = HllBattleItems.new_ledger()
var variety: HllVariety = HllVariety.new()
var selector: HllStorySelector
var story: HllStoryFront = HllStoryFront.new()
var growth: HllGrowthFront = HllGrowthFront.new()
var world_front: HllWorldFront = HllWorldFront.new()
var fights: HllBattleFront = HllBattleFront.new()
var home: HllHomeFront
var desk: HllGrowthDesk
var party: Array = []
var actor: StringName = SOLO_ACTOR
var phase: Phase.Id = Phase.Id.DAY
var load_notice: String = ""

## One record per played day: {day, stage, night, enemy, boss, rounds, plan_key, ...}.
var days: Array[Dictionary] = []
## The day each stage was first seen, by stage id, in this generation.
var stage_reached: Dictionary = {}
## What the narrator said, in order: every echo and every story text shown.
var lines: Array[String] = []
## The plan key of every day played (the world makes each one new).
var plan_keys: Array[int] = []
## The ending of the finished generation: {id, title, lines, day, generation}, or empty.
var ending: Dictionary = {}
## True after the generation ended: the epilogue has been told and the save holds the next.
var generation_over: bool = false
## Problems the driver met (a storylet it could not find, a refused vote). Empty is healthy.
var problems: Array[String] = []

var _solo: HllPhaseMachine = HllPhaseMachine.new(false)
var _phase_serial: int = 0
var _before: Dictionary = {}
var _night_result: String = "none"
var _last_enemy: StringName = &""
var _record: Dictionary = {}
var _story_count: int = 0
var _home_play: HllCampaignHome
var _clock: int = 0


func _init(p_seed: int = 1, p_skill: float = 0.9, p_name: String = "campaign") -> void:
	seed_value = p_seed
	skill = clampf(p_skill, 0.0, 1.0)
	var stem := "user://test_%s_%d" % [p_name, p_seed]
	save_path = "%s_save.json" % stem
	personal_path = "%s_progress.json" % stem
	player_path = "%s_player.json" % stem


## Removes every file the driver wrote: the save, its backup and archives, the personal files.
func clean_up() -> void:
	for path in [save_path, personal_path, player_path]:
		HllSaveStore.delete(path)
		DirAccess.remove_absolute(path)
	var dir := DirAccess.open("user://")
	if dir == null:
		return
	var stem := save_path.get_file()
	for file in dir.get_files():
		if file.begins_with(stem) or file.begins_with(personal_path.get_file()):
			dir.remove(file)
		elif file.begins_with(player_path.get_file()):
			dir.remove(file)


# --- starting ----------------------------------------------------------------------------------


## A new campaign: HllGame.start_solo(false, seed).
func start_new() -> void:
	_begin({})


## The saved campaign of `save_path`: HllGame.start_solo(true). Returns the load notice ("" when
## the save was read as it was). A missing or damaged save starts a new campaign, as the game does.
func resume() -> String:
	var saved: Dictionary = {}
	load_notice = ""
	var result := HllSave.load_result(save_path)
	if result.ok():
		saved = HllSave.from_payload(result.payload)
		load_notice = result.message
	elif result.status != HllSaveCodec.Status.MISSING:
		load_notice = result.message
	_begin(saved)
	return load_notice


func _begin(saved: Dictionary) -> void:
	_build_layers()
	party = HllLoopRules.party_solo()
	var journal: HllStoryJournal = null
	if saved.is_empty():
		campaign = CampaignState.new()
		campaign.rng_seed = seed_value
		memory = HllMemory.new()
		habits = HllMemory.new(HllLoopRules.habit_config())
		HllLoopRules.learn_party(memory, campaign, party)
		habits.learn(HllLoopRules.HABIT_SNEAK, campaign, HllLoopRules.HABIT_START)
	else:
		campaign = saved["campaign"]
		memory = saved["memory"]
		habits = saved["habits"]
		journal = saved["story"]
		seed_value = campaign.rng_seed
	_begin_world(saved.get("sections", {}))
	var actors := actor_ids()
	growth.begin(campaign, memory, habits, actors, saved)
	home.progress = growth.progress
	home.life = growth.life.effects
	home.arena = fights.begin(saved)
	home.coop = false
	var refused := home.begin(campaign, habits, actors, actor, saved)
	if not refused.is_empty():
		problems.append("the saved household was not used: %s" % refused)
	items = home.host.engine.ledger
	story.begin(campaign, journal)
	story.engine.tokens = growth.life.social.tokens
	story.narration.variety = variety
	world_front.bind(_solo)
	story.set_voters(actors)
	_solo.day = campaign.day_index
	_phase_serial = _solo.start(campaign.day_index).serial
	generation_over = false
	_enter_phase(Phase.Id.DAY)


func _build_layers() -> void:
	selector = HllStorySelector.from_registry(HllContent.shared())
	story = HllStoryFront.new()
	growth = HllGrowthFront.new()
	world_front = HllWorldFront.new()
	fights = HllBattleFront.new()
	variety = HllVariety.new()
	_solo = HllPhaseMachine.new(false)
	growth.personal_path = personal_path
	growth.player_path = player_path
	home = HllHomeFront.new(null)
	desk = HllGrowthDesk.new(growth, null, _growth_seat, _save_now)
	fights.home = home
	home.room_entered.connect(
		func(_baby: StringName, room: StringName) -> void: fights.on_room_entered(room)
	)
	home.verb_accepted.connect(_on_verb_accepted)
	_home_play = HllCampaignHome.new(self)
	_before = {}
	_night_result = "none"
	_clock = 0


## HllGame._begin_world: the world layer on a fresh variety history, shared with the growth and
## the fights.
func _begin_world(saved: Dictionary) -> void:
	variety = HllVariety.new()
	world_front.begin(campaign, variety, saved)
	growth.unlocks = world_front.world.unlocks
	growth.novelty = variety.novelty
	fights.unlocks = world_front.world.unlocks
	fights.novelty = variety.novelty


# --- what the other classes ask of the driver ------------------------------------------------


func actor_ids() -> Array[StringName]:
	var ids: Array[StringName] = [actor]
	return ids


func party_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for member: Dictionary in party:
		ids.append(StringName(member["id"]))
	return ids


## A generator that depends only on the seed, the day and `label`.
func rng_for(label: String) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(
		"%d/%d/%s/%d" % [seed_value, campaign.day_index, label, campaign.journal.size()]
	)
	return rng


## The household clock, in msec, as HllGrowthDesk and the life systems take it.
func clock_msec() -> int:
	return home.household_msec()


func _growth_seat() -> HllGrowthSeat:
	var here := HllGrowthSeat.new()
	here.authority = true
	here.coop = false
	here.phase = phase
	here.me = actor
	here.actors = actor_ids()
	return here


func _save_now() -> void:
	var err := HllSave.write_payload(payload_now(), save_path)
	if err != OK:
		problems.append("the save failed: %s" % error_string(err))


## The campaign as it would be saved now (HllGame.payload_now).
func payload_now(state: CampaignState = null) -> Dictionary:
	return HllGameSaves.build(
		state if state != null else campaign,
		memory,
		habits,
		items,
		home.host.engine,
		story.journal(),
		growth,
		world_front,
		fights
	)


func _on_verb_accepted(verb: StringName, baby: StringName, kind: StringName) -> void:
	growth.note_verb(verb, baby, campaign)
	world_front.note_verb(verb, kind, baby, campaign, home.host.room_of(baby))


## A battle move the engine accepted (HllGame._on_battle_move).
func on_battle_move(move_id: StringName, actor_id: StringName) -> void:
	growth.note_move(move_id, actor_id, campaign)
	world_front.note_move(move_id, actor_id, campaign)
	fights.note_move(actor_id, move_id)


# --- playing -------------------------------------------------------------------------------------


## Plays days until the generation ends (the epilogue is told), or `limit` days have been
## played. Returns true when the ending came.
func play_until_ending(limit: int = DEFAULT_DAY_LIMIT) -> bool:
	var played := 0
	while not generation_over and played < limit:
		play_day()
		played += 1
	return generation_over


## Plays one whole day: the day, bedtime, the night, dawn and the morning, as HllGame runs its
## phases. Returns the day's record. A day that ends the generation has the ending in `ending`.
func play_day() -> Dictionary:
	_record = {
		"day": campaign.day_index,
		"stage": legacy_stage_id(),
		"generation": growth.legacy.generation,
		"night": "none",
		"enemy": "",
		"boss": false,
		"rounds": 0,
		"revives": 0,
		"mentor_helps": 0,
		"accepted": 0,
		"escaped": false,
		"dawn": "",
		"grew": [],
		"plan_key": int(world_front.plan.get("key", -1)),
		"suspicion": float(campaign.get_q(&"suspicion", 0.0)),
	}
	plan_keys.append(int(_record["plan_key"]))
	stage_reached[_record["stage"]] = stage_reached.get(_record["stage"], campaign.day_index)
	while true:
		_run_phase(phase)
		if generation_over:
			break
		var last := phase == Phase.Id.RESULT
		_phase_done()
		if last:
			break
	_record["day_end"] = campaign.day_index
	days.append(_record)
	return _record


func _enter_phase(next: Phase.Id) -> void:
	phase = next
	_household_enters(next)
	if next == Phase.Id.DAY:
		HllLoopRules.start_new_day(campaign)
		var refused := world_front.start_day(campaign, home.host.engine)
		if not refused.is_empty():
			problems.append("no day plan: %s" % refused)
		_before = HllLoopRules.snapshot(campaign, memory, habits)


## The household follows the phase (HllGame._household_enters).
func _household_enters(next: Phase.Id) -> void:
	var moved := home.enter_phase(next, campaign.day_index)
	world_front.deeds.on_household(moved.events, campaign.day_index)
	if not moved.ok():
		home.catch_up(next, campaign.day_index)
		items = home.host.engine.ledger
	if next == Phase.Id.NIGHT:
		for problem in home.host.put_down_for_night():
			problems.append("household items: %s" % problem)


## The running phase is over: the next one begins (HllGame._phase_done).
func _phase_done() -> void:
	var next := Phase.next(phase)
	if phase == Phase.Id.SUNSET and campaign.has_flag(&"bedtime_caught"):
		next = Phase.Id.DAWN
	if next == Phase.Id.DAY:
		_solo.day = campaign.day_index
	var moved := _solo.request(next, _phase_serial)
	if not moved.applied():
		problems.append("the phase machine refused %s: %s" % [Phase.label(next), moved.reason])
		return
	_phase_serial = moved.serial
	_enter_phase(next)


func _run_phase(current: Phase.Id) -> void:
	if current == Phase.Id.DAWN:
		_night_result = _night_label()
	if current != Phase.Id.RESULT:
		_run_story(current)
	match current:
		Phase.Id.DAY:
			_craft()
			_record["accepted"] = _home_play.play_day()
		Phase.Id.SUNSET:
			_record["escaped"] = _home_play.play_bedtime()
		Phase.Id.NIGHT:
			_run_night()
		Phase.Id.DAWN:
			_record["dawn"] = _home_play.play_dawn()
		Phase.Id.RESULT:
			_finish_morning()


func _night_label() -> String:
	if campaign.has_flag(&"night_won"):
		return "won"
	return "lost" if campaign.has_flag(&"night_lost") else "none"


# --- story ---------------------------------------------------------------------------------------


## The phase's storylet and everything it leads to: the party votes, the choice settles
## (HllGame._run_story with `_on_story_choice_request` and `_settle_story`).
func _run_story(for_phase: Phase.Id) -> void:
	var offer := story.offer(for_phase)
	while not String(offer.get("id", "")).is_empty():
		var storylet := selector.find(StringName(offer["id"]))
		if storylet == null:
			problems.append("unknown storylet %s" % offer["id"])
			return
		var said := HllStoryText.compose(storylet, offer, campaign, variety)
		_note_lines(said, storylet)
		_story_count += 1
		var index := _pick_choice(offer["choices"], storylet)
		var refused := story.vote(actor, index, int(offer["serial"]))
		if not refused.is_empty():
			problems.append("choice refused: %s" % refused)
			return
		if not story.ready():
			problems.append("the vote did not settle")
			return
		fights.note_story(party_ids(), story.current.storylet.id)
		var outcome := story.settle()
		home.adopt_story()
		offer = outcome.get("next", {})


func _note_lines(said: Dictionary, storylet: HllStorylet) -> void:
	var echo := String(said["echo"])
	if not echo.is_empty():
		lines.append(echo)
	_record["stories"] = int(_record.get("stories", 0)) + 1
	_record["last_story"] = String(storylet.id)


## A careful player half of the time (the last choice keeps suspicion low in the shipped
## stories), the rest at random.
func _pick_choice(choices: Array, _storylet: HllStorylet) -> int:
	var rng := rng_for("story")
	if choices.size() > 1 and rng.randf() < 0.5:
		return int(choices[choices.size() - 1])
	return int(choices[rng.randi_range(0, choices.size() - 1)])


# --- night ---------------------------------------------------------------------------------------


## HllGame._announce_battle and _on_battle_finished.
func _run_night() -> void:
	var enemy := fights.choose_foe(campaign, campaign.get_q(&"night_enemy", DEFAULT_ENEMY))
	var night := HllCampaignNight.new(self)
	var played := night.play(enemy)
	if played.error != &"":
		problems.append("the night did not start: %s" % played.error)
		return
	_last_enemy = played.enemy_id
	_record["enemy"] = String(played.enemy_id)
	_record["boss"] = played.boss
	_record["rounds"] = played.rounds
	_record["revives"] = played.revives
	_record["mentor_helps"] = played.mentor_helps
	desk.pay_night(campaign, played.engine, played.enemy_id, _night_label())
	world_front.note_battle_end(_night_label(), played.engine, actor_ids(), campaign)
	_record["night"] = _night_label()


# --- the morning ---------------------------------------------------------------------------------


## HllGame._finish_morning, solo: the day's end, the growth, the ending when it is due, the save.
func _finish_morning() -> void:
	var notes := HllLoopRules.end_day(campaign, memory, habits)
	_stand_in_arcs()
	growth.dawn(campaign)
	var grew: Array = []
	for step in growth.advanced:
		grew.append({"actor": String(step["actor"]), "stage": String(step["stage"])})
	_record["grew"] = grew
	notes.append_array(desk.notes())
	var actors := actor_ids()
	notes.append_array(world_front.morning(campaign, home.host.engine, actors))
	if (
		world_front.finale_ready(
			campaign, growth.legacy, growth.life.catalogue.final_index(), actors
		)
		and finish_generation().ok()
	):
		return
	home.adopt_campaign()
	_record["summary"] = HllLoopRules.build_summary(
		_before, campaign, memory, habits, _night_result, notes
	)
	campaign.day_index += 1
	_save_now()
	_spend_morning()


## What a player does at the morning card: buys an upgrade (the desk saves it, as in the game)
## and a sticker (the player's own file). Crafting is a day thing (_craft). A refusal is a
## normal answer.
func _spend_morning() -> void:
	_buy_upgrade()
	_buy_sticker()


func _buy_upgrade() -> void:
	var stock := growth.progress
	for id in stock.data.upgrade_ids():
		if stock.owns_upgrade(id):
			continue
		desk.buy_upgrade(id)
		if stock.owns_upgrade(id):
			_record["bought"] = String(id)
		return


func _craft() -> void:
	var gear := growth.life.gear
	var recipe := HllLifeFront.starter_recipe(&"gear")
	if recipe == null:
		return
	var inputs: Array[String] = []
	for input: String in recipe.inputs:
		if gear.ingredient_count(StringName(input)) < 1:
			return
		inputs.append(input)
	var request := {
		"request_id": campaign.day_index + 1,
		"kind": HllItemHost.KIND_CRAFT,
		"verb": String(recipe.verb),
		"ingredients": inputs,
	}
	var made := growth.life.handle_item(
		HllGrowthDesk.SOLO_PLAYER_ID,
		request,
		Phase.Id.DAY,
		clock_msec(),
		growth.life.scene_stage(growth.legacy, actor_ids())
	)
	if made.ok():
		_record["crafted"] = String(recipe.result_id)


func _buy_sticker() -> void:
	var offers := HllStickerOffers.today(
		campaign.rng_seed,
		campaign.day_index,
		growth.life.scene_stage(growth.legacy, actor_ids()),
		world_front.world.unlocks,
		func(id: StringName) -> bool: return growth.personal.owns_cosmetic(id)
	)
	for id in offers:
		var bought := growth.buy_cosmetic(
			id, growth.life.scene_stage(growth.legacy, actor_ids()), world_front.world.unlocks
		)
		if bought.ok():
			_record["sticker"] = String(id)
		return


# --- the ending ----------------------------------------------------------------------------------


## HllGameEnding.finish and next_generation, solo: earns the ending, writes the next
## generation's save and starts it. Returns the handoff's result.
func finish_generation() -> HllEndingHandoff.Result:
	campaign.set_q(HllWorldFront.FINALE_FLAG, true)
	var done := world_front.finish_generation(
		save_path,
		payload_now(),
		party,
		campaign,
		growth.legacy.generation,
		growth.ending_transition()
	)
	if not done.ok():
		campaign.set_q(HllWorldFront.FINALE_FLAG, false)
		problems.append("the ending did not start: %s" % done.message)
		return done
	ending = {
		"id": String(world_front.reputation.final["ending"]),
		"title": world_front.epilogue_title,
		"lines": world_front.epilogue_lines.duplicate(),
		"day": campaign.day_index,
		"generation": growth.legacy.generation,
		"novelty": variety.novelty.total(),
	}
	generation_over = true
	return done


## The next generation begins from the save the handoff wrote (HllGameEnding.next_generation).
func next_generation() -> String:
	var notice := resume()
	days.clear()
	stage_reached.clear()
	plan_keys.clear()
	return notice


# --- reading -------------------------------------------------------------------------------------


## The campaign flags a choice of some storylet sets to true, by flag name.
func story_flags() -> Dictionary:
	var flags: Dictionary = {}
	for storylet in selector.storylets:
		for choice in storylet.choices:
			for effect: Dictionary in choice.get("effects", []):
				if effect.get("op", "") == "set" and str(effect.get("value", false)) == "true":
					flags[StringName(effect["quality"])] = String(storylet.id)
	return flags


## The arcs of the actor's stage that no storylet can complete (their `arc_<id>` flag is set
## by nothing the game ships), as ids.
func unsourced_arcs() -> Array[StringName]:
	var flags := story_flags()
	var out: Array[StringName] = []
	for id in growth.life.catalogue.at(growth.legacy.stage_of(actor)).arc_ids():
		if not flags.has(StringName(HllStagePacing.ARC_PREFIX + String(id))):
			out.append(id)
	return out


## Stands in for the story a stage's arcs are missing. Once the character has lived
## `ARC_FIRST_DAYS` of the stage, one arc without a source is completed every `ARC_EVERY_DAYS`
## days, by the campaign flag the stage rules read. Off unless `arc_stand_in` is set. Every
## use is in `arcs_stood_in`, so a report can say how the campaign got through.
func _stand_in_arcs() -> void:
	if not arc_stand_in:
		return
	var in_stage := campaign.day_index - growth.legacy.since_day_of(actor)
	if in_stage < ARC_FIRST_DAYS or (in_stage - ARC_FIRST_DAYS) % ARC_EVERY_DAYS != 0:
		return
	for id in unsourced_arcs():
		var flag := StringName(HllStagePacing.ARC_PREFIX + String(id))
		if not campaign.has_flag(flag):
			campaign.set_q(flag, true)
			arcs_stood_in.append({"arc": String(id), "day": campaign.day_index})
			return


## What the stage rules say about the actor right now (the check HllStageTransition makes at
## dawn): {check, progress, need, days, arcs_done, gained}. Read only.
func stage_check() -> Dictionary:
	var legacy := growth.legacy
	var catalogue := growth.life.catalogue
	var stage := legacy.stage_of(actor)
	var profile := catalogue.at(stage)
	var now := HllStageSignals.from_campaign(campaign, growth.book)
	var gained := now.gained_since(growth.life.stage_book.baseline_for(actor, stage, now))
	var found := HllStagePacing.evaluate(
		profile,
		stage >= catalogue.final_index(),
		gained,
		HllStagePacing.arcs_done_in(profile, campaign),
		campaign.day_index - legacy.since_day_of(actor)
	)
	return {
		"check": found.check,
		"progress": found.progress,
		"need": found.need,
		"days": found.days,
		"arcs_done": found.arcs_done,
		"gained": gained.to_dict(),
	}


func legacy_stage_id() -> String:
	var index := growth.legacy.stage_of(actor)
	return String(growth.life.catalogue.at(maxi(index, 0)).id)


## The day each stage was reached (the day it was first the actor's stage), by stage id.
func stage_days() -> Dictionary:
	var out: Dictionary = {}
	for record in days:
		var grew: Array = record["grew"]
		for step: Dictionary in grew:
			out[step["stage"]] = int(record["day"])
	return out


## A fingerprint of the layers that decide the rest of a campaign, as the save file would hold
## them (through the codec, so number forms match a read). Two campaigns with the same
## fingerprint at a morning play the same days from there.
func state_digest() -> String:
	return HllGenerationTransition.new().digest_of(payload_now())


## The fingerprint of each saved section, by name, to show where two campaigns differ. With
## `without_strengths`, memory strengths (and their `mem_*` copies in the campaign) are left out:
## see docs/progression/campaign-driver.md for why a reload moves them a little.
func section_digests(without_strengths: bool = false) -> Dictionary:
	var transition := HllGenerationTransition.new()
	var encoded := transition.store.codec.encode(HllSaveCodec.KIND_CAMPAIGN, payload_now())
	var loaded := transition.store.codec.decode(
		encoded.text.to_utf8_buffer(), HllSaveCodec.KIND_CAMPAIGN
	)
	var out: Dictionary = {}
	for key: Variant in loaded.payload:
		var plain: Variant = _rounded(HllSaveCodec.plain_data(loaded.payload[key]))
		if without_strengths:
			plain = _without_strengths(plain)
		out[key] = JSON.stringify(plain, "", true).md5_text()
	return out


static func _without_strengths(value: Variant) -> Variant:
	if value is Dictionary:
		var out: Dictionary = {}
		for key: Variant in value:
			var name := String(key)
			if name == "strength" or name.begins_with("mem_"):
				continue
			out[key] = _without_strengths((value as Dictionary)[key])
		return out
	if value is Array:
		var out: Array = []
		for entry: Variant in value:
			out.append(_without_strengths(entry))
		return out
	return value


## `value` with every float rounded to 9 decimals: a save keeps about 14 digits, so a memory
## that faded from a loaded value can differ from one that did not in the last of them.
static func _rounded(value: Variant) -> Variant:
	if value is float:
		return snappedf(value as float, 0.000000001)
	if value is Dictionary:
		var out: Dictionary = {}
		for key: Variant in value:
			out[key] = _rounded((value as Dictionary)[key])
		return out
	if value is Array:
		var out: Array = []
		for entry: Variant in value:
			out.append(_rounded(entry))
		return out
	return value
