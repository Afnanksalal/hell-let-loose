class_name HllComposer
extends RefCounted
## Builds characters from part ids. It knows the content registry and nothing about
## scenes, so the host, the lobby and the tests ask it the same questions.
##
## `check` says whether a look is allowed and lists every reason it is not. `build` is
## strict: it returns a plan only for an allowed look. `build_safe` never fails: content
## that is missing or does not fit is replaced by the default part (or dropped when the
## slot is optional), each repair is logged once and listed, and the result always draws.
## `options` answers the picker: for each part of a slot, whether it can be chosen now
## and why not.

enum Code {
	UNKNOWN_SLOT,
	UNKNOWN_PART,
	WRONG_SLOT,
	MISSING_SLOT,
	BLOCKED,
	MISSING_REQUIREMENT,
	BAD_COLOR,
}

const MAX_REPAIRS: int = 32
const MAX_LOGGED: int = 64
const SEARCH_BUDGET: int = 100000

static var _logged: Dictionary = {}

var registry: HllRegistry
## `func(message: String) -> void`. Receives each repair message the first time it is seen.
## The default writes a warning to the log.
var warn: Callable = Callable()


## One reason a look is refused.
class Problem:
	extends RefCounted
	var code: HllComposer.Code = HllComposer.Code.UNKNOWN_PART
	var slot: StringName = &""
	var part_id: StringName = &""
	## The part it clashes with, or the missing tag for a requirement.
	var other_id: StringName = &""
	var message: String = ""

	func involves(id: StringName) -> bool:
		return part_id == id or other_id == id


## What `check` found.
class Checked:
	extends RefCounted
	var problems: Array[Problem] = []

	func ok() -> bool:
		return problems.is_empty()

	func messages() -> Array[String]:
		var out: Array[String] = []
		for problem in problems:
			out.append(problem.message)
		return out

	func first_message() -> String:
		return problems[0].message if not problems.is_empty() else ""

	func has_code(code: HllComposer.Code) -> bool:
		for problem in problems:
			if problem.code == code:
				return true
		return false


## What `build` and `build_safe` return.
class Built:
	extends RefCounted
	## Null when a strict build was refused.
	var plan: HllCharacterPlan = null
	var checked: Checked = Checked.new()
	## What `build_safe` changed, one sentence each. Empty when the look was used as it was.
	var repairs: Array[String] = []

	func ok() -> bool:
		return plan != null and repairs.is_empty()


## One choice in the picker.
class Option:
	extends RefCounted
	var slot: StringName = &""
	## Null for the "none" choice of an optional slot.
	var part: HllPart = null
	var available: bool = true
	## Why it cannot be chosen, or empty.
	var reason: String = ""
	var selected: bool = false


func _init(p_registry: HllRegistry = null) -> void:
	registry = p_registry if p_registry != null else HllContent.shared()


# --- checking -----------------------------------------------------------------------


func check(look: HllLook) -> Checked:
	var out := Checked.new()
	if look == null:
		out.problems.append(_problem(Code.MISSING_SLOT, &"", &"", &"", "There is no character."))
		return out
	var resolved: Array[HllPart] = []
	for key: Variant in look.parts:
		var slot := StringName(key)
		var id := StringName(look.parts[key])
		if not HllPart.SLOTS.has(slot):
			out.problems.append(
				_problem(
					Code.UNKNOWN_SLOT, slot, id, &"", "'%s' is not a place to wear a part." % slot
				)
			)
			continue
		var part := part_of(id)
		if part == null:
			out.problems.append(
				_problem(Code.UNKNOWN_PART, slot, id, &"", "This game has no part '%s'." % id)
			)
		elif part.slot != slot:
			out.problems.append(
				_problem(
					Code.WRONG_SLOT,
					slot,
					id,
					&"",
					"%s is %s, not %s." % [part.display_name, part.slot, slot]
				)
			)
		else:
			resolved.append(part)
	for slot in HllPart.REQUIRED_SLOTS:
		if not look.parts.has(slot):
			out.problems.append(
				_problem(Code.MISSING_SLOT, slot, &"", &"", "A character needs its %s." % slot)
			)
	for role in HllLookColors.ROLES:
		var index := int(look.colors.get(role, 0))
		if index < 0 or index >= HllLookColors.count(role):
			out.problems.append(
				_problem(
					Code.BAD_COLOR, role, &"", &"", "There is no %s colour %d." % [role, index]
				)
			)
	resolved.sort_custom(_by_slot_order)
	_check_pairs(resolved, out)
	_check_requirements(resolved, out)
	return out


## What equipping `part_id` in `slot` would break, as the problems that name that part.
## Equipping into an empty optional slot or replacing a part are both answered.
func check_equip(look: HllLook, slot: StringName, part_id: StringName) -> Checked:
	var all := check(look.with_part(slot, part_id))
	var out := Checked.new()
	for problem in all.problems:
		if problem.involves(part_id) or problem.slot == slot:
			out.problems.append(problem)
	return out


func _check_pairs(parts: Array[HllPart], out: Checked) -> void:
	for i in parts.size():
		for j in range(i + 1, parts.size()):
			var a := parts[i]
			var b := parts[j]
			var blocker := _blocker(a, b)
			if blocker != null:
				var blocked := b if blocker == a else a
				out.problems.append(
					_problem(
						Code.BLOCKED,
						blocked.slot,
						blocked.id,
						blocker.id,
						_blocked_message(blocker, blocked)
					)
				)


## The part of the two that forbids the other, or null when they fit.
func _blocker(a: HllPart, b: HllPart) -> HllPart:
	for tag in a.blocks_tags:
		if b.has_tag(tag):
			return a
	for tag in b.blocks_tags:
		if a.has_tag(tag):
			return b
	return null


func _blocked_message(blocker: HllPart, blocked: HllPart) -> String:
	var text := "%s cannot be worn with %s" % [_name(blocker), _name(blocked)]
	if not blocker.conflict_note.is_empty():
		return "%s: %s." % [text, blocker.conflict_note.trim_suffix(".")]
	return text + "."


func _requires_message(part: HllPart, tag: StringName) -> String:
	if not part.requires_note.is_empty():
		return part.requires_note.trim_suffix(".") + "."
	return "%s needs something with '%s' to go with it." % [_name(part), tag]


func _check_requirements(parts: Array[HllPart], out: Checked) -> void:
	for part in parts:
		for tag in part.requires_tags:
			var found := false
			for other in parts:
				if other != part and other.has_tag(tag):
					found = true
					break
			if not found:
				out.problems.append(
					_problem(
						Code.MISSING_REQUIREMENT,
						part.slot,
						part.id,
						tag,
						_requires_message(part, tag)
					)
				)


# --- building -----------------------------------------------------------------------


## A plan for an allowed look, or no plan and the reasons.
func build(look: HllLook) -> Built:
	var out := Built.new()
	out.checked = check(look)
	if out.checked.ok():
		out.plan = _plan_of(look)
	return out


## A plan for any look. Repairs what is missing or does not fit and says what it did.
func build_safe(look: HllLook) -> Built:
	var out := Built.new()
	var current: HllLook = look.copy() if look != null else HllLook.new()
	out.checked = check(current)
	if out.checked.ok():
		out.plan = _plan_of(current)
		return out
	var repaired := _repair(current, out.repairs)
	var after := check(repaired)
	if not after.ok():
		out.repairs.append("No allowed character could be made, so nothing is drawn.")
		out.plan = HllCharacterPlan.new()
	else:
		out.plan = _plan_of(repaired)
	for line in out.repairs:
		_log(line)
	return out


func _repair(look: HllLook, repairs: Array[String]) -> HllLook:
	var current := look.copy()
	for key: Variant in current.parts.keys():
		if not HllPart.SLOTS.has(StringName(key)):
			current.parts.erase(key)
			repairs.append("Dropped '%s': it is not a place to wear a part." % key)
	for slot in HllPart.SLOTS:
		if not current.parts.has(slot):
			continue
		var part := part_of(StringName(current.parts[slot]))
		if part == null or part.slot != slot:
			var missing := String(current.parts[slot])
			var fallback := _fallback_for(slot) if HllPart.REQUIRED_SLOTS.has(slot) else null
			if fallback != null:
				current.parts[slot] = fallback.id
				repairs.append("Part '%s' is not available; used %s." % [missing, _name(fallback)])
			else:
				current.parts.erase(slot)
				repairs.append("Part '%s' is not available; left the %s empty." % [missing, slot])
	for slot in HllPart.REQUIRED_SLOTS:
		if not current.parts.has(slot):
			var fallback := _fallback_for(slot)
			if fallback != null:
				current.parts[slot] = fallback.id
				repairs.append("The %s was missing; used %s." % [slot, _name(fallback)])
	for role in HllLookColors.ROLES:
		var index := int(current.colors.get(role, 0))
		if index < 0 or index >= HllLookColors.count(role):
			current.colors[role] = 0
			repairs.append("The %s colour %d does not exist; used the first." % [role, index])
	var guard := 0
	while guard < MAX_REPAIRS:
		guard += 1
		var checked := check(current)
		var clash := _first_clash(checked)
		if clash == null:
			break
		var victim := _victim(current, clash)
		if victim == &"":
			break
		var default_part := _fallback_for(victim)
		var was := part_of(StringName(current.parts.get(victim, &"")))
		if HllPart.REQUIRED_SLOTS.has(victim) and default_part != null and was != default_part:
			current.parts[victim] = default_part.id
			repairs.append("%s did not fit; used %s." % [_name(was), _name(default_part)])
		else:
			current.parts.erase(victim)
			repairs.append("%s did not fit; took it off." % _name(was))
	return current


func _first_clash(checked: Checked) -> Problem:
	for problem in checked.problems:
		if problem.code == Code.BLOCKED or problem.code == Code.MISSING_REQUIREMENT:
			return problem
	return null


## The slot to change to settle a clash: an optional part first, else a required part
## that is not the body, so a body is only ever replaced by the default look.
func _victim(look: HllLook, clash: Problem) -> StringName:
	var slots: Array[StringName] = []
	var involved: Array[StringName] = [clash.part_id]
	if clash.code == Code.BLOCKED:
		involved.append(clash.other_id)
	for id in involved:
		var part := part_of(id)
		if part != null and look.part_id(part.slot) == part.id:
			slots.append(part.slot)
	slots.sort_custom(func(a: StringName, b: StringName) -> bool: return _rank(a) > _rank(b))
	for slot in slots:
		if not HllPart.REQUIRED_SLOTS.has(slot):
			return slot
	for slot in slots:
		if slot != HllPart.SLOT_BODY:
			return slot
	return &""


func _rank(slot: StringName) -> int:
	return HllPart.SLOTS.find(slot)


func _fallback_for(slot: StringName) -> HllPart:
	var wanted: StringName = HllLook.DEFAULT_PARTS.get(slot, &"")
	var part := part_of(wanted)
	if part != null and part.slot == slot:
		return part
	var all := parts_in_slot(slot)
	return all[0] if not all.is_empty() else null


func _plan_of(look: HllLook) -> HllCharacterPlan:
	var plan := HllCharacterPlan.new()
	plan.look = look.copy()
	var body := part_of(look.part_id(HllPart.SLOT_BODY))
	var staged: Array[Dictionary] = []
	for slot in HllPart.SLOTS:
		var part := part_of(look.part_id(slot))
		if part == null:
			continue
		for index in part.layers.size():
			staged.append({"part": part, "layer": part.layers[index], "index": index})
	staged.sort_custom(_by_layer_order)
	for entry in staged:
		var part: HllPart = entry["part"]
		var source: HllPartLayer = entry["layer"]
		var layer := HllCharacterPlan.Layer.new()
		layer.part_id = part.id
		layer.slot = part.slot
		layer.art = source.art
		layer.z = source.z
		layer.position = (
			(body.anchor(source.attach) if body != null else Vector2.ZERO) + source.offset
		)
		layer.scale = source.scale
		layer.tint = HllLookColors.tint_color(source.tint, look.colors)
		layer.group = source.group
		plan.layers.append(layer)
	return plan


func _by_layer_order(a: Dictionary, b: Dictionary) -> bool:
	var layer_a: HllPartLayer = a["layer"]
	var layer_b: HllPartLayer = b["layer"]
	if layer_a.z != layer_b.z:
		return layer_a.z < layer_b.z
	var slot_a := _rank((a["part"] as HllPart).slot)
	var slot_b := _rank((b["part"] as HllPart).slot)
	if slot_a != slot_b:
		return slot_a < slot_b
	return int(a["index"]) < int(b["index"])


# --- the picker ---------------------------------------------------------------------


## Every choice of a slot, in picker order, with whether it fits the rest of `look`.
## An optional slot starts with a "none" choice.
func options(look: HllLook, slot: StringName) -> Array[Option]:
	var out: Array[Option] = []
	if not HllPart.REQUIRED_SLOTS.has(slot):
		var none := Option.new()
		none.slot = slot
		none.selected = not look.parts.has(slot)
		var without := check(look.with_part(slot, &""))
		for problem in without.problems:
			if problem.code == Code.MISSING_REQUIREMENT or problem.code == Code.BLOCKED:
				none.available = false
				none.reason = problem.message
				break
		out.append(none)
	for part in parts_in_slot(slot):
		var option := Option.new()
		option.slot = slot
		option.part = part
		option.selected = look.part_id(slot) == part.id
		var equip := check_equip(look, slot, part.id)
		if not equip.ok():
			option.available = false
			option.reason = equip.first_message()
		out.append(option)
	return out


## A random allowed look. The caller seeds `rng`, so the same seed gives the same look.
## Each slot picks among the choices that fit what is already chosen; if the result is
## still not allowed (content with rules that reach forward), the default parts are used
## with the random colours.
func random_look(rng: RandomNumberGenerator) -> HllLook:
	var look := HllLook.new()
	for slot in HllPart.SLOTS:
		var choices: Array[StringName] = []
		for option in options(look, slot):
			if option.available:
				choices.append(option.part.id if option.part != null else &"")
		if choices.is_empty():
			continue
		var pick := choices[rng.randi_range(0, choices.size() - 1)]
		if pick != &"":
			look.parts[slot] = pick
	for role in HllLookColors.ROLES:
		look.colors[role] = rng.randi_range(0, HllLookColors.count(role) - 1)
	if check(look).ok():
		return look
	var fallback := HllLook.default_look()
	fallback.colors = look.colors.duplicate()
	return fallback


# --- content ------------------------------------------------------------------------


func part_of(id: StringName) -> HllPart:
	if id == &"":
		return null
	return registry.get_resource(HllIdentityCatalog.KIND_PART, id) as HllPart


## The parts of a slot in picker order: `sort_order`, then id.
func parts_in_slot(slot: StringName) -> Array[HllPart]:
	var out: Array[HllPart] = []
	for id in registry.ids(HllIdentityCatalog.KIND_PART):
		var part := part_of(id)
		if part != null and part.slot == slot:
			out.append(part)
	out.sort_custom(
		func(a: HllPart, b: HllPart) -> bool:
			if a.sort_order != b.sort_order:
				return a.sort_order < b.sort_order
			return String(a.id) < String(b.id)
	)
	return out


## A look that is allowed and contains `seed_look`'s parts, or null when none exists.
## It fills the slots `seed_look` leaves open, trying "empty" first for optional slots,
## and stops after SEARCH_BUDGET tries.
func complete(seed_look: HllLook) -> HllLook:
	var budget: Array[int] = [SEARCH_BUDGET]
	return _complete(seed_look.copy(), 0, budget)


func _complete(look: HllLook, index: int, budget: Array[int]) -> HllLook:
	if budget[0] <= 0:
		return null
	budget[0] -= 1
	if index >= HllPart.SLOTS.size():
		return look if check(look).ok() else null
	var slot := HllPart.SLOTS[index]
	if look.parts.has(slot):
		return _complete(look, index + 1, budget)
	var choices: Array[StringName] = []
	if not HllPart.REQUIRED_SLOTS.has(slot):
		choices.append(&"")
	for part in parts_in_slot(slot):
		choices.append(part.id)
	for id in choices:
		var next := look.with_part(slot, id)
		if id != &"" and _pair_clash(next):
			continue
		var found := _complete(next, index + 1, budget)
		if found != null:
			return found
	return null


func _pair_clash(look: HllLook) -> bool:
	var resolved: Array[HllPart] = []
	for slot in HllPart.SLOTS:
		var part := part_of(look.part_id(slot))
		if part != null:
			resolved.append(part)
	var found := Checked.new()
	_check_pairs(resolved, found)
	return not found.ok()


# --- helpers ------------------------------------------------------------------------


func _by_slot_order(a: HllPart, b: HllPart) -> bool:
	return _rank(a.slot) < _rank(b.slot)


func _name(part: HllPart) -> String:
	if part == null:
		return "A part"
	return HllContent.locale().text(
		HllRegistry.loc_key(HllIdentityCatalog.KIND_PART, part.id, "name"), part.display_name
	)


func _problem(
	code: Code, slot: StringName, id: StringName, other: StringName, text: String
) -> Problem:
	var out := Problem.new()
	out.code = code
	out.slot = slot
	out.part_id = id
	out.other_id = other
	out.message = text
	return out


func _log(message: String) -> void:
	if warn.is_valid():
		warn.call(message)
		return
	if _logged.has(message) or _logged.size() >= MAX_LOGGED:
		return
	_logged[message] = true
	push_warning("Identity: %s" % message)
