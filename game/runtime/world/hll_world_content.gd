class_name HllWorldContent
extends RefCounted
## The world's authored content as registry kinds (D190): the discovery tree's unlock
## rules and the day generator's parts. HllContent calls `declare_into` and
## `scan_into`, so the shared registry, its localization check and the smoke test cover
## these kinds too. `validate` adds the rules a registry cannot see: id prefixes, a
## discovery tree with no cycles, and a day generator that can always build a day.

const KIND_UNLOCK: StringName = &"unlock"
const KIND_DAY_PART: StringName = &"day_part"

const UNLOCK_DIR: String = "res://game/data/world/unlocks"
const PART_DIR: String = "res://game/data/world/parts"

## Slots every day needs at least one usable part in without any unlock.
const REQUIRED_SLOTS: Array[StringName] = [
	&"weather",
	&"parent_mood",
	&"schedule",
	&"visitor",
	&"modifier",
	&"incident_who",
	&"incident_deed",
	&"incident_fallout",
	&"name_first",
	&"name_last",
	&"neighbour_trait",
	&"deed",
	&"house_mark",
	&"house_repair",
	&"heirloom",
]
## How many days must be possible at the start, before anything is unlocked.
const MIN_PARTS_PER_REQUIRED_SLOT: int = 4


static func declare_into(registry: HllRegistry) -> void:
	registry.declare(KIND_UNLOCK, &"HllUnlockRule", _unlock_refs, _unlock_texts)
	registry.declare(KIND_DAY_PART, &"HllDayPart", _part_refs, _part_texts)


static func scan_into(registry: HllRegistry) -> void:
	registry.scan_dir(KIND_UNLOCK, UNLOCK_DIR)
	registry.scan_dir(KIND_DAY_PART, PART_DIR)


## The text of one field of a resource in the current language, or `fallback`.
static func text(kind: StringName, id: StringName, field: String, fallback: String) -> String:
	return HllContent.locale().text(HllRegistry.loc_key(kind, id, field), fallback)


# --- validation ---------------------------------------------------------------------


## Problems with the world content in `registry`, sorted. Empty when it is sound.
static func validate(registry: HllRegistry) -> Array[String]:
	var out: Array[String] = []
	var rules: Dictionary = {}
	for id in registry.ids(KIND_UNLOCK):
		var rule := registry.get_resource(KIND_UNLOCK, id) as HllUnlockRule
		rules[id] = rule
		out.append_array(_rule_problems(rule))
	out.append_array(_cycle_problems(rules))
	var by_slot: Dictionary = {}
	for id in registry.ids(KIND_DAY_PART):
		var part := registry.get_resource(KIND_DAY_PART, id) as HllDayPart
		out.append_array(_part_problems(part))
		if part.requires_unlock == &"":
			by_slot[part.slot] = int(by_slot.get(part.slot, 0)) + 1
	for slot in REQUIRED_SLOTS:
		if int(by_slot.get(slot, 0)) < MIN_PARTS_PER_REQUIRED_SLOT:
			out.append(
				(
					"slot '%s': needs at least %d parts that need no unlock"
					% [slot, MIN_PARTS_PER_REQUIRED_SLOT]
				)
			)
	out.sort()
	return out


static func _rule_problems(rule: HllUnlockRule) -> Array[String]:
	var out: Array[String] = []
	var label := "unlock '%s'" % rule.id
	if not HllUnlockRule.CATEGORIES.has(rule.category):
		out.append("%s: unknown category '%s'" % [label, rule.category])
	elif not String(rule.id).begins_with(String(rule.category) + "_"):
		out.append("%s: id must start with '%s_'" % [label, rule.category])
	if rule.display_name.strip_edges().is_empty():
		out.append("%s: needs a name" % label)
	if rule.starting:
		if rule.event != &"" or not rule.requires.is_empty():
			out.append("%s: a starting unlock has no event and no requirements" % label)
		return out
	if rule.event == &"":
		out.append("%s: needs an event, an unlock never comes from time alone" % label)
	if rule.reason.strip_edges().is_empty():
		out.append("%s: needs a reason" % label)
	if rule.count < 1:
		out.append("%s: count must be at least 1" % label)
	if rule.requires.has(rule.id):
		out.append("%s: requires itself" % label)
	return out


static func _part_problems(part: HllDayPart) -> Array[String]:
	var out: Array[String] = []
	var label := "day_part '%s'" % part.id
	if not HllDayPart.SLOTS.has(part.slot):
		out.append("%s: unknown slot '%s'" % [label, part.slot])
		return out
	if not String(part.id).begins_with(String(part.slot) + "_"):
		out.append("%s: id must start with '%s_'" % [label, part.slot])
	if part.display_name.strip_edges().is_empty():
		out.append("%s: needs a name" % label)
	if (
		part.slot == &"holiday"
		and (part.calendar_day < 0 or part.calendar_day >= HllDayGenerator.YEAR_DAYS)
	):
		out.append("%s: a holiday needs a calendar_day inside the year" % label)
	if part.slot != &"holiday" and part.calendar_day != -1:
		out.append("%s: only a holiday has a calendar_day" % label)
	if part.is_neighbour and part.slot != &"visitor":
		out.append("%s: only a visitor can be a neighbour" % label)
	if part.slot == &"deed" and part.memory_weight == 0:
		out.append("%s: a deed needs a memory_weight other than 0" % label)
	if part.slot != &"deed" and part.memory_weight != 0:
		out.append("%s: only a deed has a memory_weight" % label)
	if part.slot in [&"house_change", &"house_mark"] and part.room == &"":
		out.append("%s: needs a room" % label)
	if part.effects.size() > HllDayPart.MAX_EFFECTS:
		out.append("%s: more than %d effects" % [label, HllDayPart.MAX_EFFECTS])
	for key: Variant in part.effects:
		var value: Variant = part.effects[key]
		var finite := (value is float or value is int) and is_finite(float(value))
		if not (key is String and finite) or absf(float(value)) > HllDayPart.MAX_EFFECT:
			out.append(
				"%s: effect '%s' must be a number within +-%s" % [label, key, HllDayPart.MAX_EFFECT]
			)
	if part.tags.size() > 8 or part.avoid_tags.size() > 8:
		out.append("%s: no more than 8 tags" % label)
	for tag in part.tags:
		if part.avoid_tags.has(tag):
			out.append("%s: avoids its own tag '%s'" % [label, tag])
	return out


## Cycles in `requires`, found by walking from every rule.
static func _cycle_problems(rules: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var ids: Array = rules.keys()
	ids.sort()
	for id: StringName in ids:
		var seen: Dictionary = {}
		var stack: Array[StringName] = [id]
		while not stack.is_empty():
			var current: StringName = stack.pop_back()
			var rule: HllUnlockRule = rules.get(current)
			if rule == null:
				continue
			for need in rule.requires:
				if need == id:
					out.append("unlock '%s': requirements loop back to it" % id)
					stack.clear()
					break
				if not seen.has(need):
					seen[need] = true
					stack.append(need)
	return out


# --- registry extractors ------------------------------------------------------------


static func _unlock_refs(resource: Resource) -> Array[Dictionary]:
	var rule := resource as HllUnlockRule
	var out: Array[Dictionary] = []
	for need in rule.requires:
		out.append({"kind": KIND_UNLOCK, "id": need, "field": "requires"})
	return out


static func _unlock_texts(resource: Resource) -> Dictionary:
	var rule := resource as HllUnlockRule
	return {"name": rule.display_name, "flavor": rule.flavor, "reason": rule.reason}


static func _part_refs(resource: Resource) -> Array[Dictionary]:
	var part := resource as HllDayPart
	var out: Array[Dictionary] = []
	if part.requires_unlock != &"":
		out.append({"kind": KIND_UNLOCK, "id": part.requires_unlock, "field": "requires_unlock"})
	if part.slot in [&"house_change", &"house_mark"] and part.room != &"":
		out.append({"kind": KIND_UNLOCK, "id": StringName("room_%s" % part.room), "field": "room"})
	return out


static func _part_texts(resource: Resource) -> Dictionary:
	var part := resource as HllDayPart
	return {"name": part.display_name, "flavor": part.flavor}
