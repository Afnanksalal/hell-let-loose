class_name HllPowerBook
extends RefCounted
## Turns daytime behavior into nighttime powers (issues #4 and #27).
##
## Rules, all numbers in the tuning (D054):
## - Discovery: a power is unknown until its behavior is done once. Until then the player
##   sees only its hint. Gaining it shows a "discovered" event, then a "gained" event.
## - Duration: a power lasts a number of nights. A night counts only when it is played
##   (`night_passed`); a sunset that ends in bed with no night leaves durations alone.
## - Stacking: repeating the behavior of an active power refreshes it, extends it up to a
##   cap, or does nothing, as its definition says. Different powers never merge.
## - Slots: only `power_slots` powers go into the night. The baby picks which with
##   `set_loadout`; the choice locks when the night starts (`lock`). Extra powers wait.
## - Reset: a power lists household events that end it at once (for example getting
##   caught at sunset takes the sugar away).
## - Survival: acquired powers keep their remaining nights across the sunset transition and
##   across saves.

## Most distinct powers one baby can hold, so a save cannot grow without bound.
const MAX_ACTIVE: int = 16

var _actors: Dictionary[StringName, Held] = {}
var _discovered: Array[StringName] = []
var _tuning: HllHouseholdTuning


## One baby's powers.
class Held:
	extends RefCounted
	## Earned powers in the order they were earned.
	var ids: Array[StringName] = []
	var nights: Dictionary[StringName, int] = {}
	var chosen: Array[StringName] = []
	var locked: Array[StringName] = []

	func drop(id: StringName) -> void:
		ids.erase(id)
		nights.erase(id)
		chosen.erase(id)
		locked.erase(id)


## What a baby's powers change in the battle, ready for `apply_to`.
class Bonus:
	extends RefCounted
	var hp_delta: int = 0
	var moves: Array[StringName] = []
	var power_ids: Array[StringName] = []


func _init(p_tuning: HllHouseholdTuning) -> void:
	_tuning = p_tuning


func add_actor(actor: StringName) -> void:
	if not _actors.has(actor):
		_actors[actor] = Held.new()


func remove_actor(actor: StringName) -> void:
	_actors.erase(actor)


func has_actor(actor: StringName) -> bool:
	return _actors.has(actor)


func is_discovered(power_id: StringName) -> bool:
	return _discovered.has(power_id)


## Undiscovered powers, as {id, hint}. The player sees what to try, not what it gives.
func hints() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for def in _tuning.powers:
		if not _discovered.has(def.id):
			out.append({"id": def.id, "hint": def.hint})
	return out


## Active powers of a baby in the order they were earned.
## Each: {id, nights, name, effect, cost}.
func active(actor: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not _actors.has(actor):
		return out
	var held: Held = _actors[actor]
	for id in held.ids:
		var def := _tuning.power(id)
		(
			out
			. append(
				{
					"id": id,
					"nights": held.nights[id],
					"name": def.display_name,
					"effect": def.effect_text,
					"cost": def.cost_text,
				}
			)
		)
	return out


func nights_left(actor: StringName, power_id: StringName) -> int:
	if not _actors.has(actor):
		return 0
	return (_actors[actor] as Held).nights.get(power_id, 0)


## The powers that would go into the night: the baby's choice, or the first earned.
func loadout(actor: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	if not _actors.has(actor):
		return out
	var held: Held = _actors[actor]
	var source: Array[StringName] = held.chosen if not held.chosen.is_empty() else held.ids
	for id in source:
		if out.size() < _tuning.power_slots and held.ids.has(id):
			out.append(id)
	return out


## Picks which active powers go into the night. Refused while the night is locked, for
## an unknown or inactive power, a repeat, or more than the slots allow. Returns "" or
## the reason, and changes nothing on a refusal.
func set_loadout(actor: StringName, ids: Array[StringName]) -> String:
	if not _actors.has(actor):
		return "unknown baby"
	var held: Held = _actors[actor]
	if not held.locked.is_empty():
		return "the night has started"
	if ids.size() > _tuning.power_slots:
		return "only %d powers fit" % _tuning.power_slots
	var seen: Array[StringName] = []
	for id in ids:
		if not held.ids.has(id):
			return "%s is not active" % id
		if seen.has(id):
			return "%s is listed twice" % id
		seen.append(id)
	held.chosen = seen
	return ""


## Records a behavior. Returns the events it caused, each {type, actor, power, nights}
## with type "power_discovered", "power_gained", "power_refreshed", "power_extended" or
## "power_ignored".
func notify(actor: StringName, behavior: StringName) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not _actors.has(actor):
		return events
	for def in _tuning.power_for_behavior(behavior):
		events.append_array(_earn(actor, _actors[actor], def))
	return events


## The night starts: the loadout is fixed and can no longer change.
func lock(actor: StringName) -> void:
	if _actors.has(actor):
		var held: Held = _actors[actor]
		held.locked = loadout(actor)


## True when the night's powers are fixed for this baby.
func is_locked(actor: StringName) -> bool:
	return _actors.has(actor) and not (_actors[actor] as Held).locked.is_empty()


## The night was played. Locked powers lose a night; those at zero expire. Returns
## "power_used" events for powers that remain and "power_expired" for those that ended.
func night_passed() -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for actor in _sorted_actors():
		var held: Held = _actors[actor]
		var played: Array[StringName] = held.locked.duplicate()
		for id in played:
			held.nights[id] -= 1
			if held.nights[id] <= 0:
				held.drop(id)
				events.append(_event(&"power_expired", actor, id, 0))
			else:
				events.append(_event(&"power_used", actor, id, held.nights[id]))
		held.locked.clear()
	return events


## The night did not happen: unlock without spending any night.
func unlock_all() -> void:
	for actor in _actors:
		(_actors[actor] as Held).locked.clear()


## A household event happened. Powers that list it end now. Returns "power_reset" events.
func reset_on(event_id: StringName) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for actor in _sorted_actors():
		var held: Held = _actors[actor]
		var ending: Array[StringName] = []
		for id in held.ids:
			if _tuning.power(id).reset_on.has(event_id):
				ending.append(id)
		for id in ending:
			held.drop(id)
			events.append(_event(&"power_reset", actor, id, 0))
	return events


## What the baby's powers change in battle. Uses the locked set once the night has
## started, and the current loadout before that.
func bonus(actor: StringName) -> Bonus:
	var out := Bonus.new()
	if not _actors.has(actor):
		return out
	var held: Held = _actors[actor]
	var ids: Array[StringName] = held.locked if not held.locked.is_empty() else loadout(actor)
	for id in ids:
		var def := _tuning.power(id)
		out.hp_delta += def.hp_delta
		out.power_ids.append(id)
		for move_id in def.grant_moves:
			if not out.moves.has(move_id):
				out.moves.append(move_id)
	return out


## A new participant with the bonus applied: hp changed (never below 1 or above the
## engine's limit) and granted moves appended when the engine knows them. `extra_hp` is
## the preparation from needs. The input participant is not changed.
static func apply_to(
	seat: HllBattleParticipant, power_bonus: Bonus, known_moves: Dictionary, extra_hp: int = 0
) -> HllBattleParticipant:
	var moves: Array[StringName] = seat.move_ids.duplicate()
	for move_id in power_bonus.moves:
		if known_moves.has(move_id) and not moves.has(move_id):
			moves.append(move_id)
	var hp: int = clampi(seat.max_hp + power_bonus.hp_delta + extra_hp, 1, HllBattleEngine.MAX_HP)
	return HllBattleParticipant.make(seat.id, seat.display_name, hp, moves)


func to_dict() -> Dictionary:
	var actors: Dictionary = {}
	for actor in _sorted_actors():
		var held: Held = _actors[actor]
		var active_list: Array = []
		for id in held.ids:
			active_list.append({"id": String(id), "nights": held.nights[id]})
		actors[String(actor)] = {
			"active": active_list,
			"chosen": _names(held.chosen),
			"locked": _names(held.locked),
		}
	return {"actors": actors, "discovered": _names(_discovered)}


static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": "^[a-z][a-z0-9_]{0,63}$"}
	var power_entry := {
		"type": "dict",
		"strict": true,
		"required": ["id", "nights"],
		"fields": {"id": id_text, "nights": {"type": "int", "min": 1, "max": 9}},
	}
	return {
		"type": "dict",
		"strict": true,
		"required": ["actors", "discovered"],
		"fields":
		{
			"actors":
			{
				"type": "dict",
				"max": HllHouseholdEngine.MAX_BABIES,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["active", "chosen", "locked"],
					"fields":
					{
						"active": {"type": "array", "max": MAX_ACTIVE, "items": power_entry},
						"chosen": {"type": "array", "max": MAX_ACTIVE, "items": id_text},
						"locked": {"type": "array", "max": MAX_ACTIVE, "items": id_text},
					},
				},
			},
			"discovered": {"type": "array", "max": MAX_ACTIVE * 4, "items": id_text},
		},
	}


## Replaces the state from saved data. Powers the tuning no longer defines are dropped and
## nights are clamped to the power's maximum. Returns "" or the problem; nothing changes
## on a problem.
func restore(data: Dictionary) -> String:
	var problem := HllSchema.validate(data, schema())
	if not problem.is_empty():
		return problem
	var actors: Dictionary[StringName, Held] = {}
	for actor_name: String in data["actors"]:
		var saved: Dictionary = data["actors"][actor_name]
		var held := Held.new()
		for entry: Dictionary in saved["active"]:
			var id := StringName(entry["id"])
			var def := _tuning.power(id)
			if def == null or held.ids.has(id):
				continue
			held.ids.append(id)
			held.nights[id] = mini(int(entry["nights"]), def.max_nights)
		held.chosen = _known(saved["chosen"], held.ids)
		held.locked = _known(saved["locked"], held.ids)
		actors[StringName(actor_name)] = held
	var found: Array[StringName] = []
	for id_text: String in data["discovered"]:
		var id := StringName(id_text)
		if _tuning.power(id) != null and not found.has(id):
			found.append(id)
	_actors = actors
	_discovered = found
	return ""


func _earn(actor: StringName, held: Held, def: HllPowerDef) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not _discovered.has(def.id):
		_discovered.append(def.id)
		events.append(_event(&"power_discovered", actor, def.id, def.duration_nights))
	if held.ids.has(def.id):
		var current: int = held.nights[def.id]
		match def.stacking:
			HllPowerDef.Stacking.REFRESH:
				held.nights[def.id] = maxi(current, def.duration_nights)
				events.append(_event(&"power_refreshed", actor, def.id, held.nights[def.id]))
			HllPowerDef.Stacking.EXTEND:
				held.nights[def.id] = mini(current + def.duration_nights, def.max_nights)
				events.append(_event(&"power_extended", actor, def.id, held.nights[def.id]))
			_:
				events.append(_event(&"power_ignored", actor, def.id, current))
		return events
	if held.ids.size() >= MAX_ACTIVE:
		events.append(_event(&"power_ignored", actor, def.id, 0))
		return events
	held.ids.append(def.id)
	held.nights[def.id] = def.duration_nights
	events.append(_event(&"power_gained", actor, def.id, def.duration_nights))
	return events


func _event(type: StringName, actor: StringName, power_id: StringName, nights: int) -> Dictionary:
	return {"type": type, "actor": actor, "power": power_id, "nights": nights}


func _sorted_actors() -> Array[StringName]:
	var out: Array[StringName] = []
	for actor in _actors:
		out.append(actor)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


func _names(ids: Array[StringName]) -> Array:
	var out: Array = []
	for id in ids:
		out.append(String(id))
	return out


func _known(names: Array, allowed: Array[StringName]) -> Array[StringName]:
	var out: Array[StringName] = []
	for text: String in names:
		var id := StringName(text)
		if allowed.has(id) and not out.has(id):
			out.append(id)
	return out
