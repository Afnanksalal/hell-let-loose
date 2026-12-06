class_name HllMemory
extends RefCounted
## Memory strength and aging (D016). Entries are plain dictionaries
## {id, strength 0..1, last_used_day}. `update` is the pure rule; the
## instance methods apply it to a set of entries and write `mem_<id>`
## qualities to the CampaignState. The host owns this state.

const SAVE_VERSION: int = 1
const AGE_QUALITY: StringName = &"age_days"
const DEFAULT_CONFIG_PATH: String = "res://game/data/aging/default_aging.tres"

var config: HllAgingConfig
var entries: Dictionary = {}
## id -> HllAgingConfig for memories whose kind fades at its own pace (see HllMemoryBook).
var entry_configs: Dictionary = {}

var _used_today: Dictionary = {}


func _init(p_config: HllAgingConfig = null) -> void:
	if p_config != null:
		config = p_config
	else:
		config = load(DEFAULT_CONFIG_PATH) as HllAgingConfig
		if config == null:
			config = HllAgingConfig.new()


# --- pure rules -----------------------------------------------------------


static func make_entry(id: StringName, strength: float, last_used_day: int = 0) -> Dictionary:
	return {"id": id, "strength": clampf(strength, 0.0, 1.0), "last_used_day": last_used_day}


static func is_forgotten(memory: Dictionary) -> bool:
	return float(memory.get("strength", 0.0)) <= 0.0


## Strength added by one use. Shrinks as strength approaches 1.0.
static func gain_amount(strength: float, cfg: HllAgingConfig) -> float:
	return cfg.gain_base * (1.0 - strength)


## Strength lost in one unused day. Older characters lose more, strong memories lose less.
static func fade_amount(strength: float, age_days: float, cfg: HllAgingConfig) -> float:
	var age_scale: float = 1.0 + maxf(age_days, 0.0) * cfg.age_fade_per_day
	var resist: float = 1.0 - cfg.strength_resist * strength
	return cfg.fade_base * age_scale * resist


## One step for one memory: used reinforces, unused fades. Returns a new
## dictionary. A forgotten memory stays forgotten.
static func update(
	memory: Dictionary, used: bool, age_days: float, cfg: HllAgingConfig, day: int = 0
) -> Dictionary:
	var result: Dictionary = memory.duplicate()
	var strength: float = float(memory.get("strength", 0.0))
	if strength <= 0.0:
		result["strength"] = 0.0
		return result
	if used:
		strength += gain_amount(strength, cfg)
		result["last_used_day"] = day
	else:
		strength -= fade_amount(strength, age_days, cfg)
	if strength <= cfg.forget_below:
		strength = 0.0
	result["strength"] = clampf(strength, 0.0, 1.0)
	return result


## Simulates `days` days. `schedule` maps id -> use every N days (0 = never used).
## Returns id -> Array[float] of strength after each day (index 0 = after day 1).
static func simulate(
	cfg: HllAgingConfig, days: int, schedule: Dictionary, start_age: float = 0.0
) -> Dictionary:
	var curves: Dictionary = {}
	var current: Dictionary = {}
	for id: StringName in schedule:
		current[id] = make_entry(id, cfg.start_strength)
		curves[id] = [] as Array[float]
	for day in range(1, days + 1):
		for id: StringName in schedule:
			var every: int = int(schedule[id])
			var used: bool = every > 0 and day % every == 0
			current[id] = update(current[id], used, start_age + day - 1, cfg, day)
			(curves[id] as Array[float]).append(float(current[id]["strength"]))
	return curves


# --- stateful wrapper -----------------------------------------------------


func learn(id: StringName, state: CampaignState, strength: float = -1.0) -> void:
	var s: float = config.start_strength if strength < 0.0 else strength
	entries[id] = make_entry(id, s, state.day_index)
	_write(id, state)


## The tuning that applies to one memory: its own when its kind set one, else the default.
func config_of(id: StringName) -> HllAgingConfig:
	var own: Variant = entry_configs.get(id)
	return own as HllAgingConfig if own is HllAgingConfig else config


func has_memory(id: StringName) -> bool:
	return entries.has(id)


func strength_of(id: StringName) -> float:
	if not entries.has(id):
		return 0.0
	return float(entries[id]["strength"])


## True while the memory still works (skill usable, friend remembered).
func is_remembered(id: StringName) -> bool:
	return strength_of(id) > 0.0


## Use in play. Returns false when the memory is unknown or already forgotten.
func use(id: StringName, state: CampaignState) -> bool:
	if not is_remembered(id):
		return false
	var age: float = float(state.get_q(AGE_QUALITY, 0.0))
	entries[id] = update(entries[id], true, age, config_of(id), state.day_index)
	_used_today[id] = true
	_write(id, state)
	return true


## Fades every memory that was not used today, then ages the character one day.
func end_day(state: CampaignState) -> void:
	var age: float = float(state.get_q(AGE_QUALITY, 0.0))
	for id: StringName in entries:
		if not _used_today.has(id):
			entries[id] = update(entries[id], false, age, config_of(id), state.day_index)
		_write(id, state)
	_used_today.clear()
	state.set_q(AGE_QUALITY, age + 1.0)


## Sets a known memory back to strength (a recovered memory). Returns false when the
## memory is unknown or strength is not above 0. The entry's use day is set to today.
func restore(id: StringName, strength: float, state: CampaignState) -> bool:
	if not entries.has(id) or strength <= 0.0:
		return false
	entries[id] = make_entry(id, strength, state.day_index)
	_write(id, state)
	return true


func ids_forgotten() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in entries:
		if is_forgotten(entries[id]):
			out.append(id)
	return out


func to_dict() -> Dictionary:
	var used: Array[String] = []
	for id: Variant in _used_today:
		used.append(String(id))
	used.sort()
	return {"version": SAVE_VERSION, "entries": entries.duplicate(true), "used_today": used}


static func from_dict(data: Dictionary, p_config: HllAgingConfig = null) -> HllMemory:
	var memory := HllMemory.new(p_config)
	var raw: Dictionary = data.get("entries", {})
	for id: Variant in raw:
		var entry: Dictionary = raw[id]
		memory.entries[StringName(id)] = make_entry(
			StringName(id), float(entry.get("strength", 0.0)), int(entry.get("last_used_day", 0))
		)
	# Saves from before the list existed have none: nothing was reinforced yet today.
	for id: Variant in data.get("used_today", []):
		if memory.entries.has(StringName(id)):
			memory._used_today[StringName(id)] = true
	return memory


func _write(id: StringName, state: CampaignState) -> void:
	state.set_q(StringName("mem_%s" % id), strength_of(id))
