class_name HllLoopRules
extends RefCounted
## Pure rules of the session loop: who fights, which memories exist, what
## happens at the end of a day and what the morning card reports. No nodes, so
## all of it is unit-testable.

const HABIT_DOG: StringName = &"dog"
const HABIT_SNEAK: StringName = &"sneak"
const HABIT_NAMES: Dictionary = {&"dog": "Biscuit the dog", &"sneak": "Sneaking"}
## A fed dog forgets you below this strength (it needs another cookie).
const DOG_FORGET_BELOW: float = 0.25
const HABIT_START: float = 0.6
const MAX_MEMORY_ROWS: int = 6
## Flags the night writes. They are cleared when the next day starts.
const NIGHT_FLAGS: Array[StringName] = [
	&"night_won",
	&"night_lost",
	&"night_opened",
	&"night_dog_helped",
	&"night_clue_read",
	&"bedtime_caught",
]
## Qualities the morning card compares: [quality, label].
const TRACKED: Array[Array] = [
	[&"suspicion", "Suspicion"],
	[&"clue_count", "Clues"],
	[&"cookies_eaten", "Cookies eaten"],
	[&"haunt_level", "Haunting"],
]
const FLAG_NOTES: Dictionary = {
	&"vase_broken": "The vase is in pieces.",
	&"has_flashlight": "You found the flashlight.",
	&"dog_friend": "Biscuit is your friend.",
}
## Each co-op baby gets one of these move sets, by seat.
const MOVE_SETS: Array[Array] = [
	[&"tantrum_wail", &"diaper_bomb", &"binky_blast", &"nap_shield"],
	[&"teething_chomp", &"rattle_rush", &"spit_up_splash", &"cuddle_heal"],
	[&"binky_blast", &"cuddle_heal", &"rattle_rush", &"tantrum_wail"],
]
const BABY_NAMES: Array[String] = ["Ana", "Bo", "Cy"]
const BABY_HP: Array[int] = [70, 64, 66]
const MAX_PARTY: int = 3
## Co-op helpers (the 4th player onward) cheer: each adds up to CHEER_PER_HELPER to
## every front-line score, scaled by its share of perfect notes, capped at CHEER_CAP.
const CHEER_PER_HELPER: float = 0.04
const CHEER_CAP: float = 0.08
## A client reports its suspicion decay in batches; one batch may remove at most this much.
const MAX_DECAY_STEP: float = 12.0


## Habits fade faster than battle moves, so a neglected dog notices within days.
static func habit_config() -> HllAgingConfig:
	var cfg := HllAgingConfig.new()
	cfg.fade_base = 0.12
	cfg.strength_resist = 0.5
	cfg.age_fade_per_day = 0.0
	return cfg


static func party_solo() -> Array:
	return HllBattle.DEMO_PARTY.duplicate(true)


## Builds the party from the connected peers (the first MAX_PARTY by id).
## Returns {party: Array, owners: {baby id: peer id}}.
static func party_coop(peers: Dictionary) -> Dictionary:
	var ids: Array = peers.keys()
	ids.sort()
	var party: Array = []
	var owners: Dictionary = {}
	for seat in mini(ids.size(), MAX_PARTY):
		var peer_id: int = ids[seat]
		var info: Dictionary = peers[peer_id]
		var baby_id := StringName("peer_%d" % peer_id)
		(
			party
			. append(
				{
					"id": baby_id,
					"name": String(info.get("name", BABY_NAMES[seat])),
					"max_hp": BABY_HP[seat],
					"onesie": int(info.get("color", seat)),
					"skin": int(info.get("color", seat)),
					"moves": MOVE_SETS[seat].duplicate(),
				}
			)
		)
		owners[baby_id] = peer_id
	return {"party": party, "owners": owners}


## Peers beyond the front line, in id order. They cheer instead of fighting.
static func helper_ids(peers: Dictionary) -> Array[int]:
	var ids: Array = peers.keys()
	ids.sort()
	var out: Array[int] = []
	for i in range(MAX_PARTY, ids.size()):
		out.append(int(ids[i]))
	return out


## Score bonus the helpers earn this turn. `perfect` maps peer id to its perfect share.
static func cheer_bonus(perfect: Dictionary, helpers: Array) -> float:
	var total: float = 0.0
	for id: Variant in helpers:
		total += CHEER_PER_HELPER * clampf(float(perfect.get(id, 0.0)), 0.0, 1.0)
	return minf(total, CHEER_CAP)


## Raises every non-helper score by the cheer bonus (max 1.0). Returns the bonus.
static func apply_cheer(scores: Dictionary, perfect: Dictionary, helpers: Array) -> float:
	var bonus := cheer_bonus(perfect, helpers)
	if bonus <= 0.0:
		return 0.0
	for id: Variant in scores:
		if not helpers.has(id):
			scores[id] = minf(float(scores[id]) + bonus, 1.0)
	return bonus


## A client's reported suspicion decay, limited to what the household can decay in
## `elapsed_sec` (plus a little slack). Anything that is not a number is 0.
static func clean_decay(amount: Variant, elapsed_sec: float) -> float:
	if not (amount is float or amount is int) or not is_finite(float(amount)):
		return 0.0
	var allowed := HllHouseholdRules.DECAY_PER_SECOND * (maxf(elapsed_sec, 0.0) + 0.1) * 1.25
	return clampf(float(amount), 0.0, minf(allowed, MAX_DECAY_STEP))


## Teaches every baby its moves (new memories start at the default strength).
static func learn_party(memory: HllMemory, campaign: CampaignState, party: Array) -> void:
	for member: Dictionary in party:
		for move_id: StringName in member.get("moves", []):
			if not memory.has_memory(move_id):
				memory.learn(move_id, campaign)


## A habit was practised: reinforce it, or learn it on first use.
static func practise(habits: HllMemory, campaign: CampaignState, habit: StringName) -> void:
	if habits.has_memory(habit):
		habits.use(habit, campaign)
	else:
		habits.learn(habit, campaign, HABIT_START)


static func start_new_day(campaign: CampaignState) -> void:
	for key in NIGHT_FLAGS:
		if campaign.qualities.has(key):
			campaign.set_q(key, false)


## Fades every unused memory, ages the baby one day and checks the habits.
## Returns the notes the morning card should show.
static func end_day(campaign: CampaignState, memory: HllMemory, habits: HllMemory) -> Array[String]:
	var notes: Array[String] = []
	if campaign.has_flag(&"dog_friend") and not habits.has_memory(HABIT_DOG):
		habits.learn(HABIT_DOG, campaign, HABIT_START)
	var forgotten_before := memory.ids_forgotten()
	var age := float(campaign.get_q(HllMemory.AGE_QUALITY, 0.0))
	memory.end_day(campaign)
	habits.end_day(campaign)
	# Both memories age the same baby, so the day counts once.
	campaign.set_q(HllMemory.AGE_QUALITY, age + 1.0)
	for id in memory.ids_forgotten():
		if not forgotten_before.has(id):
			notes.append("%s has slipped out of mind." % pretty(id))
	if campaign.has_flag(&"dog_friend") and habits.strength_of(HABIT_DOG) < DOG_FORGET_BELOW:
		campaign.set_q(&"dog_friend", false)
		notes.append("Biscuit forgot who you are. Feed him a cookie again!")
	return notes


static func strengths(memory: HllMemory, habits: HllMemory) -> Dictionary:
	var out: Dictionary = {}
	for id: StringName in memory.entries:
		out[id] = memory.strength_of(id)
	for id: StringName in habits.entries:
		out[id] = habits.strength_of(id)
	return out


static func snapshot(campaign: CampaignState, memory: HllMemory, habits: HllMemory) -> Dictionary:
	return {"q": campaign.qualities.duplicate(true), "mem": strengths(memory, habits)}


static func pretty(id: StringName) -> String:
	if HABIT_NAMES.has(id):
		return HABIT_NAMES[id]
	return String(id).replace("_", " ").capitalize()


## What changed today. `night` is "won", "lost" or "none". Plain data only, so it
## can be sent to the other players as is.
static func build_summary(
	before: Dictionary,
	campaign: CampaignState,
	memory: HllMemory,
	habits: HllMemory,
	night: String,
	notes: Array[String]
) -> Dictionary:
	var rows: Array[Dictionary] = []
	var old_q: Dictionary = before.get("q", {})
	for pair: Array in TRACKED:
		var key: StringName = pair[0]
		var from := float(old_q.get(key, 0.0))
		var to := float(campaign.get_q(key, 0.0))
		if key == &"suspicion" or from != to:
			rows.append({"label": pair[1], "from": from, "to": to})
	var facts: Array[String] = []
	for key: StringName in FLAG_NOTES:
		if campaign.has_flag(key) and not bool(old_q.get(key, false)):
			facts.append(FLAG_NOTES[key])
	facts.append_array(notes)
	return {
		"day": campaign.day_index + 1,
		"night": night,
		"rows": rows,
		"facts": facts,
		"memory": _memory_rows(before.get("mem", {}), strengths(memory, habits)),
	}


static func _memory_rows(old: Dictionary, now: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id: StringName in now:
		var after: float = now[id]
		var start: float = float(old.get(id, after))
		var state := "steady"
		if after <= 0.0 and start > 0.0:
			state = "forgotten"
		elif after > start + 0.001:
			state = "gained"
		elif after < start - 0.001:
			state = "fading"
		if state != "steady":
			rows.append({"label": pretty(id), "before": start, "after": after, "state": state})
	var order := {"forgotten": 0, "gained": 1, "fading": 2}
	rows.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			if a["state"] != b["state"]:
				return order[a["state"]] < order[b["state"]]
			return absf(a["after"] - a["before"]) > absf(b["after"] - b["before"])
	)
	return rows.slice(0, MAX_MEMORY_ROWS)
