class_name HllGrowthFront
extends RefCounted
## The game's side of growth: what a night pays, what the babies remember, how they age and
## what the household owns for it (D080 to D087). The game calls it at fixed points and the
## classes underneath stay what they were: HllProgressHost pays and sells, HllMemoryBook
## turns real events into memories, HllLifeFront moves a character up a stage at dawn and runs
## the stage rules, the social systems and the items, HllPersonalProgress keeps one player's
## own stickers and cosmetics.
##
## Authority (solo or the host of a co-op game): `begin`, then
## - `note_verb`, `note_move` and `note_battle_end` as the household and the battle accept
##   things (each becomes a memory event once);
## - `report_night` when a night ends: the payout, and a personal notice per player;
## - `dawn` after the morning's memory step: choices, friendships, the book's day end and
##   the aging check;
## - `buy` for a player's request to buy an upgrade.
## The three sections of the campaign save are `progress`, `legacy` and `book`; `state` is
## the same three as plain data, which the host replicates to every peer (`DOMAIN`) so a
## client can show them and write them into a checkpoint.
##
## Client: `apply_notice` puts a notice for this player's baby into the player's own files.

const DOMAIN: StringName = &"growth"
const BUY_KIND: StringName = &"progress_buy"
const NOTICE_KIND: StringName = &"reward_notices"
const MISSION_NIGHT: StringName = &"night_battle"
## The first win and the dog's friendship are the only milestones the game sets so far (the
## stage rules count `milestone_*` flags; more come with more story, D089).
const MILESTONE_FIRST_WIN: StringName = HllLifeFront.MILESTONE_FIRST_WIN
const MILESTONE_DOG_FRIEND: StringName = HllLifeFront.MILESTONE_DOG_FRIEND
const FRIEND_DOG: StringName = &"dog"
## Least time between two buy requests from one player is the host's own limiter; this is
## the shape a request must have.
const BUY_GAP_MSEC: int = 250

var progress: HllCampaignProgress = HllCampaignProgress.new()
var legacy: HllLegacy = HllLegacy.new()
var book: HllMemoryBook
var host: HllProgressHost
## Life stages, elders, the social systems and the items (D220 to D229).
var life: HllLifeFront = HllLifeFront.new()
## The player's own file of stickers and cosmetics on this machine.
var personal: HllPersonalProgress = HllPersonalProgress.new()
var personal_path: String = HllPersonalProgress.PATH
var player_path: String = HllPlayerData.PATH
## The characters that moved up a stage at the last dawn: {actor, stage} (the stage's id).
var advanced: Array[Dictionary] = []
## The last night's payout, for the morning card.
var last_payout: HllProgressResult = null
## The campaign the authority's growth runs on; null on a client.
var campaign_state: CampaignState = null
## The campaign's shared unlock list and novelty history (the world's and the variety's, D231),
## set by the game before `begin`. Null gives the life systems lists of their own.
var unlocks: HllUnlocks = null
var novelty: HllNovelty = null

var _journal_seen: int = 0
var _friends: Dictionary = {}
var _memory: HllMemory
var _actors: Array[StringName] = []
var _habits: HllMemory


## Starts the growth of `actors` (the playable characters) on top of the tables the game
## holds. `saved` is a loaded save ({progression, legacy, chronicle}) or empty for a new
## game; a saved chronicle must already hold these same tables.
func begin(
	campaign: CampaignState,
	memory: HllMemory,
	habits: HllMemory,
	actors: Array[StringName],
	saved: Dictionary = {}
) -> void:
	_memory = memory
	_habits = habits
	progress = saved.get("progression", HllCampaignProgress.new())
	legacy = saved.get("legacy", HllLegacy.new())
	var kept: Variant = saved.get("chronicle")
	if kept is HllMemoryBook:
		book = kept
	else:
		book = HllMemoryBook.new(HllMemoryRules.load_default(), memory, habits, legacy.generation)
	book.generation = legacy.generation
	host = HllProgressHost.new(progress, legacy.generation)
	advanced.clear()
	last_payout = null
	_journal_seen = campaign.journal.size()
	_friends.clear()
	if campaign.has_flag(&"dog_friend"):
		_friends[FRIEND_DOG] = true
	for actor in actors:
		legacy.register_actor(actor, campaign.day_index)
	_actors = actors.duplicate()
	campaign_state = campaign
	life.begin(campaign, progress, legacy.generation, saved, unlocks, novelty)
	life.start_stages(legacy, book, _actors)
	life.refresh_effects(legacy, _actors, campaign.day_index)
	personal = HllPersonalProgress.load_or_default(personal_path)


## A client has no growth of its own: the host's is replicated (`DOMAIN`). It only holds this
## machine's own file of stickers.
func begin_client() -> void:
	campaign_state = null
	personal = HllPersonalProgress.load_or_default(personal_path)


## The three sections of a checkpoint or of a replicated copy, as plain data, as a saved
## `growth` section holds them. A section that fails its check is dropped for a fresh one.
## Returns {progression, legacy, chronicle}: live objects over `memory` and `habits`.
static func from_state(data: Dictionary, memory: HllMemory, habits: HllMemory) -> Dictionary:
	var out: Dictionary = {}
	var raw: Variant = data.get("progression")
	if raw is Dictionary and HllCampaignProgress.problem_with(raw as Dictionary).is_empty():
		out["progression"] = HllCampaignProgress.from_dict(raw as Dictionary)
	raw = data.get("legacy")
	if raw is Dictionary and HllSchema.validate(raw, HllLegacy.schema()).is_empty():
		out["legacy"] = HllLegacy.from_dict(raw as Dictionary)
	raw = data.get("chronicle")
	if raw is Dictionary and HllSchema.validate(raw, HllMemoryBook.schema()).is_empty():
		out["chronicle"] = HllMemoryBook.from_dict(
			raw as Dictionary, HllMemoryRules.load_default(), memory, habits
		)
	out.merge(HllLifeFront.from_state(data))
	return out


## The progression, the legacy and the chronicle as plain data: what the host replicates and
## a checkpoint holds. A game that has not begun has the first generation's.
func state() -> Dictionary:
	if book == null:
		return empty_state()
	var out := {
		"progression": HllSaveCodec.plain_data(progress.to_dict()),
		"legacy": HllSaveCodec.plain_data(legacy.to_dict()),
		"chronicle": HllSaveCodec.plain_data(book.to_dict()),
	}
	out.merge(life.state())
	return out


## The growth's sections of a campaign save: the progression, the legacy, the chronicle and
## the life sections.
func save_sections() -> Dictionary:
	var sections := {
		"progression": progress.to_dict(),
		"legacy": legacy.to_dict(),
		"chronicle": book.to_dict(),
	}
	sections.merge(life.state(), true)
	return sections


## What a replicated or saved `growth` section looks like.
static func state_spec() -> Dictionary:
	var fields := {
		"progression": HllCampaignProgress.schema(),
		"legacy": HllLegacy.schema(),
		"chronicle": HllMemoryBook.schema(),
	}
	fields.merge(HllLifeFront.state_fields())
	return {
		"type": "dict",
		"strict": true,
		"required": ["progression", "legacy", "chronicle"],
		"fields": fields,
	}


static func empty_state() -> Dictionary:
	var out := {
		"progression": HllCampaignProgress.empty_dict(),
		"legacy": HllLegacy.empty_dict(),
		"chronicle": HllMemoryBook.empty_dict(),
	}
	out.merge(HllLifeFront.empty_state())
	return out


## Declares the replicated domain on this peer. The host passes `provider` (a
## `func() -> Dictionary` giving `state()`); a client passes none and accepts what fits.
## Returns "" or the problem.
static func declare(net: HllNet, provider: Callable = Callable()) -> String:
	return net.replication.declare(DOMAIN, _check_state, provider)


static func _check_state(data: Dictionary) -> String:
	return HllSchema.validate(data, state_spec())


# --- memories -----------------------------------------------------------------------------


## A household request the host accepted. Using a verb once a day is one event (a second
## use the same day is the same event), so a habit is reinforced by days, not by clicks.
func note_verb(verb: StringName, actor: StringName, campaign: CampaignState) -> void:
	book.ingest(
		HllMemoryEvents.from_household_verb(verb, actor, campaign.day_index, legacy.generation, 0),
		campaign
	)
	life.note_verb(verb, actor, legacy, book, _actors)


## A move the battle accepted. One event per move, actor and day: the battle already uses the
## move's memory every time it is played, so the chronicle only adds what it has not seen.
func note_move(move: StringName, actor: StringName, campaign: CampaignState) -> void:
	book.ingest(
		HllMemoryEvents.from_battle_move(move, actor, campaign.day_index, legacy.generation, 0),
		campaign
	)


## A finished battle: `result` is `HllBattleEngine.result()`.
func note_battle_end(result: Dictionary, enemy: StringName, campaign: CampaignState) -> void:
	book.ingest(
		HllMemoryEvents.from_battle_result(result, enemy, campaign.day_index, legacy.generation),
		campaign
	)
	life.note_battle_end(StringName(String(result.get("outcome", ""))), enemy, _actors, book)


## The generation handoff the ending runs through (see HllWorldFront.finish_generation): the
## archive, verify and commit step of HllGenerationTransition, with the stage and elder data
## checked first and the next generation's stage book derived before anything is written
## (HllStageHandoff).
func ending_transition() -> HllEndingTransition:
	return HllEndingTransition.from_callable(_hand_over)


func _hand_over(path: String, payload: Dictionary, ending: StringName) -> Variant:
	var handed := HllStageHandoff.hand_over(
		HllGenerationTransition.new(),
		life.catalogue,
		life.elder_config,
		path,
		payload,
		ending,
		life.stage_book
	)
	if handed.transition != null:
		return handed.transition
	return {"ok": false, "status": HllEndingTransition.BAD_ANSWER, "message": handed.message}


# --- the night ----------------------------------------------------------------------------


## A night ended: `outcome` is &"won", &"lost" or &"abandoned". Pays the mission under its
## reward id (a second report of the same night pays nothing) and remembers the first win.
## The result's `notices` go to the players (`apply_notice`).
func report_night(
	campaign: CampaignState, outcome: StringName, actors: Array[StringName]
) -> HllProgressResult:
	var result := host.report_outcome(MISSION_NIGHT, outcome, campaign.day_index, 1, actors)
	if result.ok():
		last_payout = result
		if outcome == &"won":
			campaign.set_q(MILESTONE_FIRST_WIN, true)
		life.note_night_paid(result, outcome, life.scene_stage(legacy, _actors))
	return result


## Puts a notice for `actor` into this machine's own files: the sticker balance in the
## progress file and the cosmetics it owns in the player's file. Returns true when the notice
## was new and valid.
func apply_notice(notice: Variant, actor: StringName) -> bool:
	if (
		not notice is Dictionary
		or StringName(String((notice as Dictionary).get("actor", ""))) != actor
	):
		return false
	var applied := personal.apply_notice(notice)
	if not applied.ok():
		return false
	personal.save(personal_path)
	_mirror_to_player()
	return true


## Buys a shop cosmetic with this player's own stickers (HllItemShop): the purchase is in the
## player's own files only. `stage` is the youngest stage of the party.
func buy_cosmetic(id: StringName, stage: int, unlocks: HllUnlocks) -> HllItemResult:
	var bought := HllItemShop.buy_cosmetic(personal, id, stage, unlocks)
	if bought.ok():
		personal.save(personal_path)
		_mirror_to_player()
	return bought


func _mirror_to_player() -> void:
	var player := HllPlayerData.load_or_default(player_path)
	if personal.mirror_to(player) > 0:
		player.save(player_path)


## A player's request to buy an upgrade (see HllProgressHost.handle).
func buy(
	player_id: int,
	actor: StringName,
	request: Variant,
	phase: Phase.Id,
	now_msec: int,
	party: Array[StringName]
) -> HllProgressResult:
	return host.handle(player_id, actor, request, phase, now_msec, party)


## What a buy request for `upgrade` looks like on the wire.
static func buy_request(request_id: int, upgrade: StringName) -> Dictionary:
	return {
		"request_id": request_id, "kind": HllProgressHost.KIND_BUY_UPGRADE, "id": String(upgrade)
	}


## The schema of a buy request on the network.
static func buy_spec() -> HllActionSpec:
	var spec := (
		HllActionSpec
		. with_schema(
			{
				"type": "dict",
				"strict": true,
				"required": ["request_id", "kind", "id"],
				"fields":
				{
					"request_id": {"type": "int", "min": 1, "max": HllProgressHost.MAX_REQUEST_ID},
					"kind": {"type": "string", "max": 16},
					"id": {"type": "string", "max": HllProgressHost.MAX_ID_LENGTH},
				},
			}
		)
	)
	spec.require_running = true
	var phases: Array[int] = []
	for phase: Phase.Id in HllProgressHost.BUY_PHASES:
		phases.append(int(phase))
	spec.phases = phases
	spec.min_interval_msec = BUY_GAP_MSEC
	return spec


# --- the morning --------------------------------------------------------------------------


## The day ended, after the memory tables' own day end (HllLoopRules.end_day). Takes in the
## day's story choices and friendships, ends the chronicle's day and moves characters up a
## stage when the rules say so. Returns how many memories the day's events made or
## reinforced.
func dawn(campaign: CampaignState) -> int:
	var taken := 0
	while _journal_seen < campaign.journal.size():
		var event := HllMemoryEvents.from_journal_entry(
			campaign.journal[_journal_seen], legacy.generation
		)
		_journal_seen += 1
		if not event.is_empty() and book.ingest(event, campaign).ok():
			taken += 1
			if event.get("type", "") == "story_choice":
				life.note_story_choice(book)
	if campaign.has_flag(&"dog_friend") and not _friends.has(FRIEND_DOG):
		_friends[FRIEND_DOG] = true
		life.note_friendship(FRIEND_DOG, book)
		if (
			book
			. ingest(
				HllMemoryEvents.from_friendship(FRIEND_DOG, campaign.day_index, legacy.generation),
				campaign
			)
			. ok()
		):
			taken += 1
	book.end_day(campaign)
	advanced = life.dawn(legacy, book, _actors)
	return taken
