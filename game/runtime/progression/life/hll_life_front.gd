class_name HllLifeFront
extends RefCounted
## The game's side of life: life stages and elders, the social systems and the item system,
## joined to what really happens in the game (D220 to D229). HllGrowthFront owns one and calls
## it at fixed points; the classes underneath stay what they were.
##
## Authority (solo or the host of a co-op game):
## - `begin` with the saved sections, then `note_verb`, `note_battle_end`, `note_friendship`
##   and `note_story_choice` as the host accepts things (each is counted once);
## - `note_night_paid` when a night was paid: items drop;
## - `dawn` once a day: characters move up a stage, elders fade, the social systems take their
##   day, and the rules of the new day are worked out;
## - `handle_item` and `handle_social` for a player's request, `assist_battle` for a mentor's
##   help in a fight.
## The three sections of the campaign save are `stages`, `social` and `gear`. The item system's
## section is `gear` because the key `items` has held the household ledger since version 2.

const SECTIONS: Array[String] = ["stages", "social", "gear"]
## The milestones the stage rules count (milestone_* flags, D229). The first win is set by the
## paid night (HllGrowthFront.report_night).
const MILESTONE_FIRST_WIN: StringName = &"milestone_first_win"
const MILESTONE_DOG_FRIEND: StringName = &"milestone_dog_friend"
## The campaign quality that holds the party's youngest stage index, for story to read (D253).
const SCENE_STAGE_QUALITY: StringName = &"scene_stage"
## ... and how many days they have been in it.
const SCENE_STAGE_DAYS_QUALITY: StringName = &"scene_stage_days"
## The household verbs that are a milestone the first time they happen (D229).
const VERB_MILESTONES: Array[StringName] = [
	&"take",
	&"eat",
	&"feed",
	&"feed_dog",
	&"pet_dog",
	&"hug",
	&"nap",
	&"hide",
	&"climb",
	&"distract",
	&"assist",
	&"break_vase",
]
## household verb -> [trust cause, the other party's role]; the other party is the dog.
const DOG_CAUSES: Dictionary = {&"feed_dog": &"shared_snack", &"pet_dog": &"played_together"}

## The texts of the life screens and lines: key -> source text (part of the base catalogue).
const TEXTS: Dictionary = {
	"life.done": "DONE",
	"life.helper": "Helpers cheer, the babies tinker.",
	"life.drop.item": "Found in the wreckage: %s!",
	"life.drop.ingredient": "Scavenged %d x %s.",
	"life.table.title": "THE CRAFT TABLE",
	"life.table.verb": "NEXT VERB",
	"life.table.make": "MAKE IT",
	"life.table.status": "Verb: %s. Picked: %d of 4.",
	"life.table.ingredient": "%s (have %d)",
	"life.table.skill": "Skill slot: %s",
	"life.table.full": "Four things is the limit. Little hands.",
	"life.table.slots": "Only %d skills fit. Take one off first.",
	"life.table.empty": "The table is bare. Win a night to find bits and bobs.",
	"life.table.more": "Pick at least two things to squish together.",
	"life.table.made": "You made %s! Nobody knows how.",
	"life.table.equipped": "%s is ready to go.",
	"life.table.unequipped": "%s goes back in the box.",
	"life.table.discarded": "%s is gone. Half its bits come back.",
	"life.stand.open": "STICKERS",
	"life.stand.title": "THE STICKER STAND",
	"life.stand.balance": "Your stickers: %d",
	"life.stand.row": "%s: %d stickers",
	"life.stand.short": "That costs %d stickers. Keep winning.",
	"life.stand.empty": "Sold out! Come back tomorrow.",
	"life.stand.gone": "That one is not on the stand today.",
	"life.mentor.card": "GROWN-UP",
	"life.mentor.flavor": "Call %s for a helping hand. It costs no turn.",
}

var catalogue: HllStageCatalogue = HllStageCatalogue.load_default()
var elder_config: HllElderConfig = HllElderConfig.load_default()
var effects: HllLifeEffects = HllLifeEffects.load_default()
var rules: HllAgeRules = HllAgeRules.load_default()
var stage_book: HllStageBook = HllStageBook.new()
var social: HllSocialState
var social_host: HllSocialHost
var gear: HllItemSection
var item_host: HllItemHost
## The campaign's shared unlock list and novelty history (the world's HllUnlocks and the
## variety's HllNovelty, D231). The items and the social systems read and write them.
var unlocks: HllUnlocks = HllUnlocks.new()
var novelty: HllNovelty = HllNovelty.new()
## What the last dawn did, for the morning card: the lines of the social systems, the elders
## and the stage changes.
var morning: Array[String] = []
## The elders who spoke at the last dawn: [{rig, line}] (HllCast.elder_rig), so the morning
## card can show who said it.
var elder_lines: Array[Dictionary] = []

var _data: HllSocialData = HllSocialData.load_default()
var _campaign: CampaignState
## Which scenes a Make it Happen token may force (D242).
var _picker: HllScenePicker
var _progress: HllCampaignProgress
var _seen_events: Dictionary = {}


## Starts the life of a game. `saved` holds the plain-data sections of a loaded save or a
## checkpoint (any missing one starts fresh). `generation` is the legacy's. `shared_unlocks`
## and `shared_novelty` are the campaign's own; null gives this life lists of its own.
func begin(
	campaign: CampaignState,
	progress: HllCampaignProgress,
	generation: int,
	saved: Dictionary,
	shared_unlocks: HllUnlocks = null,
	shared_novelty: HllNovelty = null
) -> void:
	_campaign = campaign
	_progress = progress
	morning.clear()
	elder_lines.clear()
	_seen_events.clear()
	unlocks = shared_unlocks if shared_unlocks != null else HllUnlocks.new()
	novelty = shared_novelty if shared_novelty != null else HllNovelty.new()
	var raw: Variant = saved.get("stages")
	stage_book = HllStageBook.new()
	if raw is Dictionary and HllStageBook.problem_with(raw as Dictionary).is_empty():
		stage_book = HllStageBook.from_dict(raw as Dictionary)
	raw = saved.get("social")
	social = HllSocialState.new(_data, generation, unlocks, novelty)
	if raw is Dictionary and HllSocialState.problem_with(raw, _data).is_empty():
		social = HllSocialState.from_dict(raw as Dictionary, _data, unlocks, novelty)
	raw = saved.get("gear")
	var catalog := HllItemCatalog.shared()
	gear = HllItemSection.new(catalog.tables)
	gear.generation = generation
	gear.seed_value = absi(campaign.rng_seed) % 2147483647
	if raw is Dictionary and HllItemSection.problem_with(raw as Dictionary, catalog).is_empty():
		gear = HllItemSection.from_dict(raw as Dictionary, catalog.tables)
	var generator := HllItemGenerator.new(catalog, unlocks, novelty)
	item_host = HllItemHost.new(gear, progress, generator)
	social_host = HllSocialHost.new(social)
	_picker = HllScenePicker.new(_campaign_now)


# --- the sections ---------------------------------------------------------------------


## The three sections as plain data: what the host replicates and a save holds.
func state() -> Dictionary:
	if social == null:
		return empty_state()
	return {
		"stages": HllSaveCodec.plain_data(stage_book.to_dict()),
		"social": HllSaveCodec.plain_data(social.to_dict()),
		"gear": HllSaveCodec.plain_data(gear.to_dict()),
	}


static func empty_state() -> Dictionary:
	return {
		"stages": HllStageBook.empty_dict(),
		"social": HllSocialState.empty_dict(),
		"gear": HllItemSection.empty_dict(),
	}


## The fields a replicated or checkpointed life state has (all optional: a checkpoint from
## before they existed has none).
static func state_fields() -> Dictionary:
	return {
		"stages": HllStageBook.schema(),
		"social": HllSocialState.schema(),
		"gear": HllItemSection.schema(),
	}


## The sections of `data` that pass their checks, as plain data. A section that fails is
## dropped and starts fresh.
static func from_state(data: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var raw: Variant = data.get("stages")
	if raw is Dictionary and HllStageBook.problem_with(raw as Dictionary).is_empty():
		out["stages"] = raw
	raw = data.get("social")
	if (
		raw is Dictionary
		and HllSocialState.problem_with(raw, HllSocialData.load_default()).is_empty()
	):
		out["social"] = raw
	raw = data.get("gear")
	if raw is Dictionary and HllItemSection.problem_with(raw as Dictionary).is_empty():
		out["gear"] = raw
	return out


## A recipe a baby with no unlocks can make whose result is of `result_kind` (gear, skill or
## cosmetic), the first in the catalogue's order, or null. The autoplay driver crafts it.
static func starter_recipe(result_kind: StringName) -> HllRecipe:
	var catalog := HllItemCatalog.shared()
	for recipe in catalog.recipes():
		var verb := catalog.tables.verb(recipe.verb)
		if recipe.result_kind != result_kind or not _open_at_start(recipe):
			continue
		if verb.is_empty() or int(verb["min_stage"]) > 0 or String(verb["unlock"]) != "":
			continue
		var result := catalog.item_part(recipe.result_kind, recipe.result_id)
		if result == null or not _open_at_start(result):
			continue
		var inputs_open := true
		for input: String in recipe.inputs:
			var part := catalog.part(HllItemContent.KIND_INGREDIENT, StringName(input))
			inputs_open = inputs_open and part != null and _open_at_start(part)
		if inputs_open:
			return recipe
	return null


static func _open_at_start(part: HllItemPart) -> bool:
	return part.available_at(0) and part.unlock_id == &""


## The problems of the shipped life data: stage ids, rules and triggers, social data, items.
static func data_problems() -> Array[String]:
	var out: Array[String] = []
	var stages := HllStageCatalogue.load_default()
	out.append_array(stages.problems_with(HllAgeRules.load_default()))
	out.append_array(HllLifeEffects.load_default().problems_with(stages))
	out.append_array(HllElderConfig.load_default().problems)
	return out


# --- what the host observes -------------------------------------------------------------


## A household request the host accepted. It counts once a day per verb and character: toward
## the character's stage verbs, toward the day's tally (which starts household rules), as a
## milestone the first time, and as trust with the dog.
func note_verb(
	verb: StringName, actor: StringName, legacy: HllLegacy, book: HllMemoryBook, party: Array
) -> void:
	HllLifeEffects.note_verb(_campaign, verb)
	var stage_verb := effects.stage_verb(verb, catalogue.at(maxi(legacy.stage_of(actor), 0)).id)
	var once := "v_%s_%s_d%d" % [verb, actor, _campaign.day_index]
	if _seen_events.has(once):
		return
	_seen_events[once] = true
	if stage_verb != &"":
		stage_book.note_verb(catalogue, legacy, actor, stage_verb)
	if VERB_MILESTONES.has(verb):
		_milestone(StringName("milestone_first_%s" % verb))
	if DOG_CAUSES.has(verb):
		_trust(actor, &"baby", &"dog", &"dog", DOG_CAUSES[verb] as StringName, once)
	elif verb == &"assist":
		for other: Variant in party:
			if StringName(other) != actor:
				_trust(actor, &"baby", StringName(other), &"baby", &"covered_for", once)
				break
	social.observe(
		{"type": "household_verb", "event_id": once, "verb": String(verb)}, _campaign, book
	)


## A night's battle ended: `outcome` is won or lost, `enemy` the foe. The social systems earn
## story tokens for a first win over a foe, and babies who won together trust each other more.
func note_battle_end(
	outcome: StringName, enemy: StringName, party: Array, book: HllMemoryBook
) -> void:
	_milestone(&"milestone_first_fight")
	var id := "battle_d%d_%s" % [_campaign.day_index, enemy]
	for result in social.observe(
		{"type": "battle_end", "event_id": id, "outcome": String(outcome), "enemy": String(enemy)},
		_campaign,
		book
	):
		_collect(result)
	if outcome == &"won" and party.size() > 1:
		for i in party.size() - 1:
			_trust(
				StringName(party[i]),
				&"baby",
				StringName(party[i + 1]),
				&"baby",
				&"fought_together",
				id
			)


## The dog became a friend.
func note_friendship(friend: StringName, book: HllMemoryBook) -> void:
	_milestone(MILESTONE_DOG_FRIEND)
	var id := "friend_%s" % friend
	for result in social.observe(
		{"type": "friendship", "event_id": id, "friend": String(friend)}, _campaign, book
	):
		_collect(result)


## The party settled a story choice.
func note_story_choice(book: HllMemoryBook) -> void:
	_milestone(&"milestone_first_story_choice")
	var id := "story_d%d_%d" % [_campaign.day_index, _campaign.journal.size()]
	for result in social.observe({"type": "story_choice", "event_id": id}, _campaign, book):
		_collect(result)


## A night was paid: the reward drops ingredients and maybe an item (once per reward id).
## `stage` is the youngest stage of the party. Returns the drop, or null when nothing dropped.
func note_night_paid(paid: HllProgressResult, outcome: StringName, stage: int) -> HllItemResult:
	if paid == null or not paid.ok():
		return null
	var dropped := item_host.report_reward(paid, outcome, stage)
	if not dropped.ok():
		return null
	for entry in dropped.items:
		morning.append(HllContent.ui_text("life.drop.item") % entry.display_name)
	for id: StringName in dropped.ingredients:
		morning.append(
			HllContent.ui_text("life.drop.ingredient") % [int(dropped.ingredients[id]), id]
		)
	return dropped


# --- requests ---------------------------------------------------------------------------


## A player's item request (craft, open a crate, discard, equip). `stage` is the youngest
## stage of the party.
func handle_item(
	player_id: int, request: Variant, phase: Phase.Id, now_msec: int, stage: int
) -> HllItemResult:
	var result := item_host.handle(player_id, request, phase, now_msec, stage)
	if result.ok() and result.outcome == HllItemResult.Outcome.CRAFTED:
		_milestone(&"milestone_first_craft")
	return result


## A player's social request (keepsake, token, mentor).
func handle_social(
	player_id: int,
	actor: StringName,
	request: Variant,
	phase: Phase.Id,
	now_msec: int,
	party: Array[StringName],
	book: HllMemoryBook
) -> HllSocialResult:
	social_host.social.storylet_ok = _picker.allows
	var result := social_host.handle(
		player_id, actor, request, phase, now_msec, party, _campaign, book
	)
	if result.ok():
		_milestone(&"milestone_first_helper")
	return result


## A mentor's help in a fight: asks the social host (which checks the mentor, the phase and the
## rate) and, when it agreed, applies the help to the battle. Returns the social result.
func assist_battle(
	engine: HllBattleEngine,
	player_id: int,
	actor: StringName,
	request: Variant,
	now_msec: int,
	party: Array[StringName],
	book: HllMemoryBook
) -> HllSocialResult:
	var result := handle_social(player_id, actor, request, Phase.Id.NIGHT, now_msec, party, book)
	if (
		result.ok()
		and not result.duplicate
		and result.data.get("kind", "") == HllSocialState.KIND_MENTOR
		and result.data.has("help")
	):
		var helped := engine.mentor_help(
			StringName(String(result.data["help"])),
			int(result.data["amount"]),
			StringName(String(result.data["mentor"]))
		)
		if not helped:
			result.data["applied"] = false
		else:
			result.data["applied"] = true
	return result


## The mentors that can help in a fight now, sorted by id.
func fight_mentors() -> Array[StringName]:
	var out: Array[StringName] = []
	var ids: Array = social.mentors.mentors.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for id: Variant in ids:
		if social.mentors.is_active(StringName(id)):
			out.append(StringName(id))
	return out


# --- the day ----------------------------------------------------------------------------


## Every character the stage book has not seen starts counting their stage from what the
## book has earned so far, so what they live through from then on counts (D151).
func start_stages(legacy: HllLegacy, _book: HllMemoryBook, actors: Array) -> void:
	var now := stage_book.earned
	for actor: Variant in actors:
		var id := StringName(actor)
		if legacy.stages.has(id):
			stage_book.baseline_for(id, legacy.stage_of(id), now)


## The youngest stage index among `actors` (the scene's stage, D157), 0 for nobody.
func scene_stage(legacy: HllLegacy, actors: Array) -> int:
	var youngest := -1
	for actor: Variant in actors:
		var stage := legacy.stage_of(StringName(actor))
		if stage >= 0 and (youngest < 0 or stage < youngest):
			youngest = stage
	return maxi(youngest, 0)


## How many days the party's youngest character has been in their stage on `day`: the least of
## those of the youngest stage, 0 for nobody (D253).
func scene_days(legacy: HllLegacy, actors: Array, day: int) -> int:
	var youngest := scene_stage(legacy, actors)
	var days := -1
	for actor: Variant in actors:
		var id := StringName(actor)
		if legacy.stage_of(id) != youngest:
			continue
		var here := maxi(day - legacy.since_day_of(id), 0)
		days = here if days < 0 else mini(days, here)
	return clampi(days, 0, 9999)


## The help of the elders who are still present, 0..1.
func elder_help() -> float:
	var total := 0.0
	var helps := HllStageParty.elder_help(stage_book, elder_config)
	for id: StringName in helps:
		total += float(helps[id])
	return minf(total, 1.0)


## The day is over (`campaign.day_index` is the day that ended). Characters that are ready
## move up a stage (the one aging path, D221), the day's verbs start household rules, elders
## and mentors fade at the season's end, the social systems take their day, and the rules of
## the next day are worked out. Returns the stage changes as {actor, stage} (the new id).
func dawn(legacy: HllLegacy, book: HllMemoryBook, actors: Array) -> Array[Dictionary]:
	var youngest := scene_stage(legacy, actors)
	effects.end_day(_campaign, catalogue, youngest)
	var advanced: Array[Dictionary] = []
	var names: Array = legacy.stages.keys()
	names.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	HllStageEarning.observe(stage_book, _campaign, book, youngest)
	var now := stage_book.earned
	for actor: StringName in names:
		var step := HllStageTransition.try_advance(
			catalogue, rules, legacy, stage_book, actor, _campaign, now, Phase.Id.DAWN
		)
		if step.advanced():
			advanced.append({"actor": actor, "stage": catalogue.at(step.to_stage).id})
	var season := stage_book.last_season
	stage_book.end_day(_campaign, elder_config)
	if stage_book.last_season != season:
		for result in social.end_season(_campaign):
			_collect(result)
	for result in social.end_day(_campaign, book):
		_collect(result)
	_elder_lines()
	refresh_effects(legacy, actors, _campaign.day_index + 1)
	return advanced


## Works out the rules in force for `day` (the day being played, or the next one).
func refresh_effects(legacy: HllLegacy, actors: Array, day: int) -> void:
	var stage := scene_stage(legacy, actors)
	_campaign.set_q(SCENE_STAGE_QUALITY, stage)
	_campaign.set_q(SCENE_STAGE_DAYS_QUALITY, scene_days(legacy, actors, day))
	effects.refresh(_campaign, catalogue, stage, elder_help(), day)


# --- helpers ----------------------------------------------------------------------------


func _milestone(flag: StringName) -> void:
	if not _campaign.has_flag(flag):
		_campaign.set_q(flag, true)


func _trust(
	a: StringName,
	role_a: StringName,
	b: StringName,
	role_b: StringName,
	cause: StringName,
	id: String
) -> void:
	var event_id := "%s_%s_%s" % [cause, b, id]
	event_id = event_id.substr(0, 90).to_lower()
	var result := social.apply_trust(a, role_a, b, role_b, cause, event_id, _campaign)
	if result.ok():
		_collect(result)


func _collect(result: HllSocialResult) -> void:
	if result.ok() and not result.line.is_empty():
		morning.append(result.line)
	if result.ok() and result.data.has("notes"):
		for note: Variant in result.data["notes"] as Array:
			morning.append(String(note))
	if result.ok() and result.data.get("opened") is Array:
		for gate: Variant in result.data["opened"] as Array:
			_milestone(StringName("milestone_trust_%s" % gate))


func _elder_lines() -> void:
	var locale := HllContent.locale()
	for elder in stage_book.active_elders(elder_config):
		for line in HllElderVoice.lines_for_day(
			elder,
			stage_book,
			elder_config,
			catalogue,
			_campaign.rng_seed,
			_campaign.day_index,
			locale
		):
			morning.append(line)
			elder_lines.append({"rig": String(HllCast.elder_rig(elder)), "line": line})


## A method, not a lambda: a lambda would hold this front and the picker would keep it alive.
func _campaign_now() -> CampaignState:
	return _campaign
