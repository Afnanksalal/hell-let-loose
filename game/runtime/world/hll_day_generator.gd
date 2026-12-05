class_name HllDayGenerator
extends RefCounted
## Builds one day plan from parts (D194): weather, visitors, the parent's mood and
## schedule, house changes, special events, holidays, a funny incident and modifiers.
## A plan is plain data, a pure function of the world seed, the day, the open unlocks,
## the neighbours and the novelty history.
##
## Several candidate plans are built from seeded rolls. A plan the world has seen before
## is refused outright; of the rest, the one whose parts are the freshest wins. So
## no two days in a save share a plan.

const YEAR_DAYS: int = 56
const CANDIDATES: int = 8
const MAX_ATTEMPTS: int = 64
const NEW_NEIGHBOUR_CHANCE: float = 0.3
const SECOND_VISITOR_CHANCE: float = 0.35
const HOUSE_CHANGE_CHANCE: float = 0.6
const SPECIAL_EVENT_CHANCE: float = 0.5
const SECOND_MODIFIER_CHANCE: float = 0.4
const NAME_TRIES: int = 12
const MIN_SCORE: float = 0.01
const KIND_PREFIX: String = "day_"
const KIND_INCIDENT: StringName = &"day_incident"
const KIND_NEIGHBOUR: StringName = &"day_neighbour"

## slot -> Array[HllDayPart], each sorted by id
var _parts: Dictionary = {}


## What `generate` produced: a plan, or why there is none.
class Result:
	extends RefCounted
	var plan: Dictionary = {}
	var error: String = ""

	func ok() -> bool:
		return error.is_empty()


## One candidate being built.
class Draft:
	extends RefCounted
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var score: float = 0.0
	var picks: Dictionary = {}
	var tags: Dictionary = {}
	var avoid: Dictionary = {}
	var plan: Dictionary = {}

	func used(part: HllDayPart) -> bool:
		return (picks.get(part.slot, []) as Array).has(part)

	func conflicts(part: HllDayPart) -> bool:
		for tag in part.tags:
			if avoid.has(tag):
				return true
		for tag in part.avoid_tags:
			if tags.has(tag):
				return true
		return false

	func add(part: HllDayPart) -> void:
		if not picks.has(part.slot):
			picks[part.slot] = []
		(picks[part.slot] as Array).append(part)
		for tag in part.tags:
			tags[tag] = true
		for tag in part.avoid_tags:
			avoid[tag] = true


func _init(registry: HllRegistry) -> void:
	for slot in HllDayPart.SLOTS:
		_parts[slot] = [] as Array[HllDayPart]
	for id in registry.ids(HllWorldContent.KIND_DAY_PART):
		var part := registry.get_resource(HllWorldContent.KIND_DAY_PART, id) as HllDayPart
		if _parts.has(part.slot):
			(_parts[part.slot] as Array).append(part)


func parts_in(slot: StringName) -> Array[HllDayPart]:
	var out: Array[HllDayPart] = []
	out.assign(_parts.get(slot, []))
	return out


## The plan for `day`. `seen` holds the key of every plan the world has used. Nothing
## passed in is changed.
func generate(
	world_seed: int,
	day: int,
	unlocks: HllUnlocks,
	memory: HllWorldMemory,
	novelty: HllNoveltyPort,
	seen: Dictionary
) -> Result:
	var out := Result.new()
	var best: Draft = null
	var found: int = 0
	for attempt in MAX_ATTEMPTS:
		var draft := _build(world_seed, day, attempt, unlocks, memory, novelty)
		if draft == null:
			out.error = "the parts do not make a day: a required slot has no usable part"
			return out
		if seen.has(int(draft.plan["key"])):
			continue
		if best == null or draft.score > best.score:
			best = draft
		found += 1
		if found >= CANDIDATES:
			break
	if best == null:
		out.error = "no unseen day plan for day %d" % day
		return out
	out.plan = best.plan
	return out


## Short title for a plan: its holiday or special event, else its weather.
func title(plan: Dictionary) -> String:
	for field in ["holiday", "special_event", "weather"]:
		var id := String(plan.get(field, ""))
		if not id.is_empty():
			return _name_of(StringName(id))
	return ""


## The plan as lines of text for the day's opening card.
func describe(plan: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	for field in ["holiday", "weather", "parent_mood", "schedule", "special_event"]:
		_add_line(lines, StringName(String(plan.get(field, ""))))
	for field in ["visitors", "house_changes", "modifiers"]:
		for id: Variant in plan.get(field, []):
			_add_line(lines, StringName(String(id)))
	var neighbour: Dictionary = plan.get("neighbour", {})
	if not neighbour.is_empty():
		lines.append(_neighbour_line(neighbour))
	var incident: Dictionary = plan.get("incident", {})
	if not incident.is_empty():
		(
			lines
			. append(
				(
					"%s %s %s"
					% [
						_name_of(StringName(String(incident["who"]))),
						_name_of(StringName(String(incident["deed"]))),
						_name_of(StringName(String(incident["fallout"]))),
					]
				)
			)
		)
	return lines


# --- building -----------------------------------------------------------------------


## One candidate, or null when a required slot has nothing to pick.
func _build(
	world_seed: int,
	day: int,
	attempt: int,
	unlocks: HllUnlocks,
	memory: HllWorldMemory,
	novelty: HllNoveltyPort
) -> Draft:
	var draft := Draft.new()
	draft.rng.seed = hash("%d/%d/%d" % [world_seed, day, attempt])
	var allow_neighbour := memory.can_add_neighbour() or not memory.active_ids().is_empty()
	for slot: StringName in [&"weather", &"parent_mood", &"schedule"]:
		if _pick(draft, slot, unlocks, novelty, true) == null:
			return null
	var visitor := _pick(draft, &"visitor", unlocks, novelty, allow_neighbour)
	if visitor == null:
		return null
	if draft.rng.randf() < SECOND_VISITOR_CHANCE:
		_pick(draft, &"visitor", unlocks, novelty, false)
	if draft.rng.randf() < HOUSE_CHANGE_CHANCE:
		_pick(draft, &"house_change", unlocks, novelty, true)
	if draft.rng.randf() < SPECIAL_EVENT_CHANCE:
		_pick(draft, &"special_event", unlocks, novelty, true)
	_pick_holiday(draft, day, unlocks, novelty)
	if _pick(draft, &"modifier", unlocks, novelty, true) == null:
		return null
	if draft.rng.randf() < SECOND_MODIFIER_CHANCE:
		_pick(draft, &"modifier", unlocks, novelty, true)
	for slot: StringName in [&"incident_who", &"incident_deed", &"incident_fallout"]:
		if _pick(draft, slot, unlocks, novelty, true) == null:
			return null
	var neighbour: Dictionary = {}
	if _has_neighbour_visitor(draft):
		neighbour = _pick_neighbour(draft, unlocks, memory, novelty)
	_finish(draft, day, neighbour, novelty)
	return draft


func _pick(
	draft: Draft,
	slot: StringName,
	unlocks: HllUnlocks,
	novelty: HllNoveltyPort,
	allow_neighbour: bool
) -> HllDayPart:
	var options: Array[HllDayPart] = []
	var weights: Array[float] = []
	var total: float = 0.0
	for part: HllDayPart in _parts.get(slot, []):
		if part.slot == &"holiday" or draft.used(part) or draft.conflicts(part):
			continue
		if part.is_neighbour and not allow_neighbour:
			continue
		if part.requires_unlock != &"" and not unlocks.is_unlocked(part.requires_unlock):
			continue
		var fresh := maxf(novelty.score(_kind(slot), String(part.id)), MIN_SCORE)
		options.append(part)
		weights.append(part.weight * fresh)
		total += part.weight * fresh
	if options.is_empty():
		return null
	var roll := draft.rng.randf() * total
	var chosen: HllDayPart = options[options.size() - 1]
	for i in options.size():
		roll -= weights[i]
		if roll < 0.0:
			chosen = options[i]
			break
	draft.add(chosen)
	draft.score += novelty.score(_kind(slot), String(chosen.id))
	return chosen


func _pick_holiday(draft: Draft, day: int, unlocks: HllUnlocks, novelty: HllNoveltyPort) -> void:
	var today: int = day % YEAR_DAYS
	for part: HllDayPart in _parts.get(&"holiday", []):
		if part.calendar_day != today or draft.conflicts(part):
			continue
		if part.requires_unlock != &"" and not unlocks.is_unlocked(part.requires_unlock):
			continue
		draft.add(part)
		draft.score += novelty.score(_kind(&"holiday"), String(part.id))
		return


func _has_neighbour_visitor(draft: Draft) -> bool:
	for part: HllDayPart in draft.picks.get(&"visitor", []):
		if part.is_neighbour:
			return true
	return false


## A neighbour who comes by: one the party knows (the more it has been remembered, the
## likelier) or a new one built from a first name, a last name and a trait.
func _pick_neighbour(
	draft: Draft, unlocks: HllUnlocks, memory: HllWorldMemory, novelty: HllNoveltyPort
) -> Dictionary:
	var actives := memory.active_ids()
	var make_new := (
		memory.can_add_neighbour()
		and (actives.is_empty() or draft.rng.randf() < NEW_NEIGHBOUR_CHANCE)
	)
	if make_new:
		var created := _new_neighbour(draft, unlocks, memory, novelty)
		if not created.is_empty() or actives.is_empty():
			return created
	return _known_neighbour(draft, actives, memory, novelty)


func _known_neighbour(
	draft: Draft, actives: Array[StringName], memory: HllWorldMemory, novelty: HllNoveltyPort
) -> Dictionary:
	var weights: Array[float] = []
	var total: float = 0.0
	for id in actives:
		var entry := memory.neighbour(id)
		var weight := (
			(1.0 + absf(float(entry["opinion"])) / 50.0)
			/ (1.0 + float(entry["visits"]))
			* maxf(novelty.score(KIND_NEIGHBOUR, String(id)), MIN_SCORE)
		)
		weights.append(weight)
		total += weight
	var roll := draft.rng.randf() * total
	var chosen: StringName = actives[actives.size() - 1]
	for i in actives.size():
		roll -= weights[i]
		if roll < 0.0:
			chosen = actives[i]
			break
	var entry := memory.neighbour(chosen)
	draft.score += novelty.score(KIND_NEIGHBOUR, String(chosen))
	var recall := memory.strongest_memory(chosen)
	if not recall.is_empty():
		recall = {
			"deed": String(recall["deed"]),
			"day": int(recall["day"]),
			"weight": int(recall["weight"]),
			"generation": int(recall["generation"]),
		}
	return {
		"id": String(chosen),
		"name": String(entry["name"]),
		"trait": String(entry["trait"]),
		"is_new": false,
		"opinion": int(entry["opinion"]),
		"recall": recall,
	}


func _new_neighbour(
	draft: Draft, unlocks: HllUnlocks, memory: HllWorldMemory, novelty: HllNoveltyPort
) -> Dictionary:
	for _try in NAME_TRIES:
		var first := _pick_name_part(draft, &"name_first", unlocks, novelty)
		var last := _pick_name_part(draft, &"name_last", unlocks, novelty)
		var trait_part := _pick_name_part(draft, &"neighbour_trait", unlocks, novelty)
		if first == null or last == null or trait_part == null:
			return {}
		var full_name := "%s %s" % [_name_of(first.id), _name_of(last.id)]
		if memory.name_taken(full_name):
			continue
		draft.score += novelty.score(_kind(&"name_first"), String(first.id))
		return {
			"id": String(memory.preview_neighbour_id()),
			"name": full_name,
			"trait": String(trait_part.id),
			"is_new": true,
			"opinion": 0,
			"recall": {},
		}
	return {}


## A weighted pick that leaves the draft's tags alone: name parts are not part of the day.
func _pick_name_part(
	draft: Draft, slot: StringName, unlocks: HllUnlocks, novelty: HllNoveltyPort
) -> HllDayPart:
	var options: Array[HllDayPart] = []
	var total: float = 0.0
	for part: HllDayPart in _parts.get(slot, []):
		if part.requires_unlock == &"" or unlocks.is_unlocked(part.requires_unlock):
			options.append(part)
			total += part.weight * maxf(novelty.score(_kind(slot), String(part.id)), MIN_SCORE)
	if options.is_empty():
		return null
	var roll := draft.rng.randf() * total
	for part in options:
		roll -= part.weight * maxf(novelty.score(_kind(slot), String(part.id)), MIN_SCORE)
		if roll < 0.0:
			return part
	return options[options.size() - 1]


## Turns the picks into the plan and gives it its key.
func _finish(draft: Draft, day: int, neighbour: Dictionary, novelty: HllNoveltyPort) -> void:
	var weather := _ids(draft, &"weather")
	var incident := {
		"who": _ids(draft, &"incident_who")[0],
		"deed": _ids(draft, &"incident_deed")[0],
		"fallout": _ids(draft, &"incident_fallout")[0],
	}
	var plan := {
		"day": day,
		"weather": weather[0],
		"parent_mood": _ids(draft, &"parent_mood")[0],
		"schedule": _ids(draft, &"schedule")[0],
		"visitors": _ids(draft, &"visitor"),
		"house_changes": _ids(draft, &"house_change"),
		"special_event": _first_or_empty(_ids(draft, &"special_event")),
		"holiday": _first_or_empty(_ids(draft, &"holiday")),
		"incident": incident,
		"modifiers": _ids(draft, &"modifier"),
		"neighbour": neighbour,
		"effects": _effects(draft, neighbour),
	}
	plan["key"] = _key(plan)
	draft.score += novelty.score(
		KIND_INCIDENT, "%s/%s/%s" % [incident["who"], incident["deed"], incident["fallout"]]
	)
	draft.plan = plan


func _effects(draft: Draft, neighbour: Dictionary) -> Dictionary:
	var sums: Dictionary = {}
	for slot: StringName in draft.picks:
		for part: HllDayPart in draft.picks[slot]:
			for key: Variant in part.effects:
				sums[String(key)] = float(sums.get(String(key), 0.0)) + float(part.effects[key])
	if not neighbour.is_empty():
		sums["neighbour_mood"] = float(neighbour["opinion"]) / float(HllWorldMemory.MAX_OPINION)
	var keys: Array = sums.keys()
	keys.sort()
	var out: Dictionary = {}
	for key: String in keys:
		if out.size() >= HllDayPart.MAX_EFFECTS * 4:
			break
		out[key] = clampf(float(sums[key]), -HllDayPart.MAX_EFFECT, HllDayPart.MAX_EFFECT)
	return out


## A number that names the plan: the same parts and neighbour always give the same one.
static func _key(plan: Dictionary) -> int:
	var neighbour: Dictionary = plan["neighbour"]
	var incident: Dictionary = plan["incident"]
	var text := (
		"|"
		. join(
			[
				plan["weather"],
				plan["parent_mood"],
				plan["schedule"],
				",".join(plan["visitors"]),
				",".join(plan["house_changes"]),
				plan["special_event"],
				plan["holiday"],
				",".join(plan["modifiers"]),
				"%s/%s/%s" % [incident["who"], incident["deed"], incident["fallout"]],
				"%s/%s" % [neighbour.get("id", ""), neighbour.get("name", "")],
			]
		)
	)
	return hash(text) & HllWorld.KEY_MASK


## Each key of a plan that a day marks as used: [kind, key] pairs.
static func marks_of(plan: Dictionary) -> Array[Array]:
	var out: Array[Array] = []
	for slot: String in ["weather", "parent_mood", "schedule", "special_event", "holiday"]:
		var id := String(plan.get(slot, ""))
		if not id.is_empty():
			out.append([StringName(KIND_PREFIX + slot), id])
	for slot: String in ["visitors", "house_changes", "modifiers"]:
		var singular := {
			"visitors": "visitor", "house_changes": "house_change", "modifiers": "modifier"
		}
		for id: Variant in plan.get(slot, []):
			out.append([StringName(KIND_PREFIX + String(singular[slot])), String(id)])
	var incident: Dictionary = plan.get("incident", {})
	if not incident.is_empty():
		out.append([&"day_incident_who", String(incident["who"])])
		out.append([&"day_incident_deed", String(incident["deed"])])
		out.append([&"day_incident_fallout", String(incident["fallout"])])
		(
			out
			. append(
				[
					KIND_INCIDENT,
					"%s/%s/%s" % [incident["who"], incident["deed"], incident["fallout"]],
				]
			)
		)
	var neighbour: Dictionary = plan.get("neighbour", {})
	if not neighbour.is_empty():
		out.append([KIND_NEIGHBOUR, String(neighbour["id"])])
	return out


# --- small helpers ------------------------------------------------------------------


static func _kind(slot: StringName) -> StringName:
	return StringName(KIND_PREFIX + String(slot))


static func _ids(draft: Draft, slot: StringName) -> Array[String]:
	var out: Array[String] = []
	for part: HllDayPart in draft.picks.get(slot, []):
		out.append(String(part.id))
	return out


static func _first_or_empty(list: Array[String]) -> String:
	return list[0] if not list.is_empty() else ""


static func _name_of(id: StringName) -> String:
	var kind := HllWorldContent.KIND_DAY_PART
	return HllWorldContent.text(kind, id, "name", String(id))


func _add_line(lines: Array[String], id: StringName) -> void:
	if id == &"":
		return
	lines.append(_name_of(id))


func _neighbour_line(neighbour: Dictionary) -> String:
	var recall: Dictionary = neighbour.get("recall", {})
	if recall.is_empty():
		return HllContent.ui_text("world.neighbour_arrives") % neighbour["name"]
	var key := "world.neighbour_fond" if int(recall["weight"]) >= 0 else "world.neighbour_grudge"
	return (
		HllContent.ui_text(key) % [neighbour["name"], _name_of(StringName(String(recall["deed"])))]
	)
