class_name HllHouseholdTuning
extends Resource
## Every household number and every player-facing reason text. The code holds the
## mechanics; the values live in game/data/household/household_tuning.tres so they can
## be changed without touching a rule (D054). All values are prototype tuning, not
## accepted balance.

const DEFAULT_PATH: String = "res://game/data/household/household_tuning.tres"
const NEED_HUNGER: StringName = &"hunger"
const NEED_REST: StringName = &"rest"
const NEED_COMFORT: StringName = &"comfort"
const NEEDS: Array[StringName] = [NEED_HUNGER, NEED_REST, NEED_COMFORT]
## The house's rooms. New rooms join at the end, so a saved room index keeps its meaning.
const ROOMS: Array[StringName] = [
	&"nursery", &"hall", &"kitchen", &"bedroom", &"closet", &"bathroom"
]

@export_group("Phases")
@export var day_seconds: int = 90
@export var sunset_seconds: int = 60
@export var dawn_seconds: int = 60
## Longest span one `advance` call may cover, so a bad clock cannot stall the host.
@export var max_advance_seconds: int = 300

@export_group("Suspicion")
@export var suspicion_max: float = 100.0
## Suspicion at which each supervision tier starts, ascending. Tier 0 starts at 0.
@export var tier_floors: Array[float] = []
## One entry per tier: label, summary, sunset_room, check_interval_sec (0 = no checks),
## monitor, parent_speed, view_mult.
@export var supervision: Array[Dictionary] = []
@export var decay_per_second: float = 0.0
@export var calm_before_decay_seconds: int = 0
## Extra share of decay while the babies are comforted (0.5 = half again as fast).
@export var comforted_decay_bonus: float = 0.0
## Share of suspicion kept when a new day starts.
@export var carry_fraction: float = 0.0
## Cause id -> change in suspicion. Negative values are relief.
@export var cause_deltas: Dictionary[StringName, float] = {}
## Cause id -> the sentence shown to the player. `{delta}` is the signed change.
@export var cause_reasons: Dictionary[StringName, String] = {}

@export_group("Needs")
## Need id -> level at the start of an ordinary day, 0 (empty) to 1 (content).
@export var need_start: Dictionary[StringName, float] = {}
@export var need_decay_per_minute: Dictionary[StringName, float] = {}
## At or below this a need is an adverse state.
@export var need_low_below: float = 0.3
@export var need_good_from: float = 0.6
## At or above this the baby needs nothing, so an action is refused (no spam chores).
@export var need_full_from: float = 0.9
## Action id (bottle, cookie, nap, blanket, dog_pet, parent_soothe) -> level it restores.
@export var need_restore: Dictionary[StringName, float] = {}
@export var action_cooldown_seconds: int = 0
@export var nap_seconds: int = 0
## Need id -> {low_label, good_label, low_effect, good_effect, hint}, all text.
@export var need_text: Dictionary[StringName, Dictionary] = {}
@export var cry_chance_per_second: float = 0.0
@export var cry_cooldown_seconds: int = 0
@export var cries_per_day_max: int = 0
@export var cry_loudness: float = 0.0
## Cry chance multiplier while the baby is comforted.
@export var comforted_cry_mult: float = 1.0
## Battle preparation from needs.
@export var fed_hp_bonus: int = 0
@export var hungry_hp_penalty: int = 0
## Noise radius multipliers at night for a rested and a tired baby.
@export var rested_noise_mult: float = 1.0
@export var tired_noise_mult: float = 1.0

@export_group("Parent")
## Daytime routine: {id, label, room, from, to} in seconds, repeating every cycle.
@export var routine_day: Array[Dictionary] = []
@export var routine_cycle_seconds: int = 90
## Where the parent is when the day routine has a gap.
@export var sunset_parent_room: StringName = &"hall"
@export var investigate_seconds: int = 0
## How many rooms away a quiet and a loud noise is still heard.
@export var hearing_hops_quiet: int = 0
@export var hearing_hops_loud: int = 0
@export var loud_from: float = 0.7

@export_group("Escape")
@export var climb_steps: int = 3
@export var assist_steps: int = 1
@export var assist_cooldown_seconds: int = 0
@export var climb_loudness: float = 0.0
@export var first_check_seconds: int = 0
@export var wake_seconds: int = 0
@export var alarm_wake_penalty_seconds: int = 0
## Longest distance from the crib at which a baby counts as back in it.
@export var crib_reach: float = 80.0
@export var assist_reach: float = 120.0
@export var chest_reach: float = 70.0
@export var dog_reach: float = 80.0
## How loud a thrown toy is, which draws the parent to that room.
@export var toy_loudness: float = 0.0

@export_group("Next day")
## Next-day headline by kind (detected, clean, stayed), shown while it applies.
@export var next_day_text: Dictionary[StringName, String] = {}
@export var detected_tier_bonus: int = 0
@export var detected_watch_seconds: int = 0
@export var detected_jar_lock_seconds: int = 0
@export var detected_rest_start: float = 0.0
@export var clean_rest_start: float = 0.0

@export_group("Powers")
@export var power_slots: int = 2
@export var powers: Array[HllPowerDef] = []


## Household values are kept to six decimals so a save (which writes numbers as text)
## brings back exactly what was written, and a restored household continues identically.
static func quantize(value: float) -> float:
	return snappedf(value, 0.000001)


static func load_default() -> HllHouseholdTuning:
	return load(DEFAULT_PATH) as HllHouseholdTuning


func power(id: StringName) -> HllPowerDef:
	for def in powers:
		if def.id == id:
			return def
	return null


func power_for_behavior(behavior: StringName) -> Array[HllPowerDef]:
	var out: Array[HllPowerDef] = []
	for def in powers:
		if def.behavior == behavior:
			out.append(def)
	return out


func tier_count() -> int:
	return tier_floors.size() + 1


## Supervision tier for a suspicion value.
func tier_of(value: float) -> int:
	var tier := 0
	for floor_value in tier_floors:
		if value >= floor_value:
			tier += 1
	return tier


func tier_info(tier: int) -> Dictionary:
	return supervision[clampi(tier, 0, supervision.size() - 1)]


func room_index(room: StringName) -> int:
	return ROOMS.find(room)


## Problems with the values, sorted. Empty when the tuning can run.
func validate() -> Array[String]:
	var problems: Array[String] = []
	if day_seconds < 10 or sunset_seconds < 10 or dawn_seconds < 10:
		problems.append("phase lengths must be at least 10 seconds")
	if max_advance_seconds < 1:
		problems.append("max_advance_seconds must be positive")
	if suspicion_max <= 0.0:
		problems.append("suspicion_max must be positive")
	_check_tiers(problems)
	for need in NEEDS:
		for table_name: String in ["need_start", "need_decay_per_minute"]:
			var table: Dictionary = get(table_name)
			if not table.has(need):
				problems.append("%s lacks %s" % [table_name, need])
		if not need_text.has(need):
			problems.append("need_text lacks %s" % need)
	for need: StringName in need_start:
		if need_start[need] < 0.0 or need_start[need] > 1.0:
			problems.append("need_start %s must be 0..1" % need)
	if not (
		0.0 < need_low_below and need_low_below < need_good_from and need_good_from < need_full_from
	):
		problems.append("need thresholds must rise: low < good < full")
	for action: StringName in need_restore:
		if need_restore[action] <= 0.0 or need_restore[action] > 1.0:
			problems.append("need_restore %s must be above 0 and at most 1" % action)
	for action: StringName in [
		&"bottle", &"cookie", &"nap", &"blanket", &"dog_pet", &"parent_soothe"
	]:
		if not need_restore.has(action):
			problems.append("need_restore lacks %s" % action)
	if nap_seconds < 1 or action_cooldown_seconds < 0:
		problems.append("nap and cooldown seconds must be set")
	if cries_per_day_max < 0 or cry_cooldown_seconds < 1:
		problems.append("cry limits must be set")
	for kind: StringName in [&"detected", &"clean", &"stayed"]:
		if not next_day_text.has(kind):
			problems.append("next_day_text lacks %s" % kind)
	_check_routine(problems)
	for cause: StringName in cause_deltas:
		if not cause_reasons.has(cause):
			problems.append("cause %s has no reason text" % cause)
	for cause: StringName in HllSuspicion.CAUSES:
		if not cause_deltas.has(cause):
			problems.append("cause_deltas lacks %s" % cause)
	_check_powers(problems)
	problems.sort()
	return problems


func _check_tiers(problems: Array[String]) -> void:
	if supervision.size() != tier_floors.size() + 1:
		problems.append("supervision needs one entry per tier")
	var last := 0.0
	for floor_value in tier_floors:
		if floor_value <= last or floor_value >= suspicion_max:
			problems.append("tier_floors must rise and stay below suspicion_max")
		last = floor_value
	for entry in supervision:
		for key: String in [
			"label",
			"summary",
			"sunset_room",
			"check_interval_sec",
			"monitor",
			"parent_speed",
			"view_mult"
		]:
			if not entry.has(key):
				problems.append("a supervision entry lacks %s" % key)


func _check_routine(problems: Array[String]) -> void:
	if routine_day.is_empty() or routine_cycle_seconds < 1:
		problems.append("the day routine is empty")
	for step in routine_day:
		for key: String in ["id", "label", "room", "from", "to"]:
			if not step.has(key):
				problems.append("a routine step lacks %s" % key)
		if step.has("room") and not ROOMS.has(StringName(step["room"])):
			problems.append("routine step %s uses an unknown room" % step.get("id", "?"))
		if step.has("from") and step.has("to"):
			if int(step["from"]) < 0 or int(step["to"]) <= int(step["from"]):
				problems.append("routine step %s has a bad time span" % step.get("id", "?"))
			if int(step["to"]) > routine_cycle_seconds:
				problems.append("routine step %s ends after the cycle" % step.get("id", "?"))
	if not ROOMS.has(sunset_parent_room):
		problems.append("sunset_parent_room is not a room")


func _check_powers(problems: Array[String]) -> void:
	if power_slots < 1:
		problems.append("power_slots must be at least 1")
	var seen: Dictionary = {}
	for def in powers:
		if seen.has(def.id) or String(def.id).is_empty():
			problems.append("power id %s is empty or repeated" % def.id)
		seen[def.id] = true
		if def.max_nights < def.duration_nights:
			problems.append("power %s lasts longer than its maximum" % def.id)
		if def.behavior == &"" or def.effect_text.is_empty() or def.cost_text.is_empty():
			problems.append("power %s lacks a behavior or text" % def.id)
		if def.hp_delta == 0 and def.grant_moves.is_empty():
			problems.append("power %s has no battle effect" % def.id)
