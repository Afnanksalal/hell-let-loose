class_name HllSocialSamples
extends RefCounted
## Shared set-up for the social tests: the shipped data, a campaign world with a memory book,
## and helpers that make real memories through the book's own events.

const PARTY: Array[StringName] = [&"ana", &"bo"]

static var _data: HllSocialData = null
static var _next_event: int = 0


## One shared, validated copy of the shipped data (data is never changed by a test).
static func data() -> HllSocialData:
	if _data == null:
		_data = HllSocialData.load_default()
	return _data


## A fresh event id that no test used before.
static func event_id() -> String:
	_next_event += 1
	return "t_event_%d" % _next_event


## Everything a test needs around one campaign.
class World:
	extends RefCounted
	var state: CampaignState = CampaignState.new()
	var rules: HllMemoryRules = HllMemoryRules.load_default()
	var memory: HllMemory = HllMemory.new()
	var habits: HllMemory = HllMemory.new(HllLoopRules.habit_config())
	var book: HllMemoryBook
	var social: HllSocialState
	## The campaign's shared unlock list and novelty history (D231).
	var unlocks: HllUnlocks = HllUnlocks.new()
	var novelty: HllNovelty = HllNovelty.new()

	func _init(p_seed: int) -> void:
		state.rng_seed = p_seed
		state.day_index = 1
		book = HllMemoryBook.new(rules, memory, habits)
		social = HllSocialState.new(HllSocialSamples.data(), 1, unlocks, novelty)


static func world(p_seed: int = 7) -> World:
	return World.new(p_seed)


static func story_memory(w: World, storylet: String = "ep1_day_sock_trail") -> StringName:
	var event := HllMemoryEvents.from_journal_entry(
		{"day": w.state.day_index, "kind": "choice", "id": storylet, "data": {"index": 0}},
		w.social.generation
	)
	return w.book.ingest(event, w.state).id


static func foe_memory(w: World, enemy: String = "sock_monster") -> StringName:
	var event := HllMemoryEvents.from_battle_result(
		{"outcome": &"won"}, StringName(enemy), w.state.day_index, w.social.generation
	)
	return w.book.ingest(event, w.state).id


static func friend_memory(w: World, friend: String = "dog") -> StringName:
	var event := HllMemoryEvents.from_friendship(
		StringName(friend), w.state.day_index, w.social.generation
	)
	return w.book.ingest(event, w.state).id


static func habit_memory(w: World) -> StringName:
	var event := HllMemoryEvents.from_household_verb(
		&"hide", &"ana", w.state.day_index, w.social.generation, 1
	)
	return w.book.ingest(event, w.state).id


static func skill_memory(w: World, move: String = "tantrum_wail") -> StringName:
	var event := HllMemoryEvents.from_battle_move(
		StringName(move), &"ana", w.state.day_index, w.social.generation, 1
	)
	return w.book.ingest(event, w.state).id


## Passes `count` days the way the host does: both memory tables, the book, then the social
## end of day.
static func days(w: World, count: int) -> void:
	for i in count:
		w.state.day_index += 1
		w.memory.end_day(w.state)
		w.habits.end_day(w.state)
		w.book.end_day(w.state)
		w.social.end_day(w.state, w.book)


## Passes days until the memory is faded but not forgotten (restorable). False when it was
## forgotten or never got there.
static func fade_until_restorable(w: World, id: StringName) -> bool:
	for i in 400:
		var strength := w.book.strength_of(id)
		if strength > 0.0 and strength < w.rules.recovery_to:
			return true
		if strength <= 0.0:
			return false
		days(w, 1)
	return false


## A world with a story memory (photo), a foe memory (toy), a friend memory, a habit and a
## skill, and the keepsakes they made.
static func rich_world(p_seed: int = 7) -> World:
	var w := world(p_seed)
	story_memory(w)
	foe_memory(w)
	friend_memory(w)
	habit_memory(w)
	skill_memory(w)
	w.social.keepsakes.sync(w.book, w.state.day_index, w.state.rng_seed)
	return w


## The id of the keepsake made from a memory, or "".
static func keepsake_of(w: World, memory_id: StringName) -> StringName:
	for id: String in w.social.keepsakes.items:
		if (w.social.keepsakes.items[id] as Dictionary)["memory"] == String(memory_id):
			return StringName(id)
	return &""
