class_name HllStoryFixtures
extends RefCounted
## Small builders for story tests: storylets, journal content and registries made in memory,
## so a test can break exactly one rule and read what the validator says.


static func choice(
	label: String,
	effects: Array = [],
	conditions: Array = [],
	follow_up: StringName = &"",
	journal: Array = []
) -> Dictionary:
	var out: Dictionary = {"label": label, "effects": effects}
	if not conditions.is_empty():
		out["conditions"] = conditions
	if follow_up != &"":
		out["follow_up"] = follow_up
	if not journal.is_empty():
		out["journal"] = journal
	return out


static func set_flag(quality: StringName, value: Variant = true) -> Dictionary:
	return {"quality": quality, "op": "set", "value": value}


static func add(quality: StringName, value: float) -> Dictionary:
	return {"quality": quality, "op": "add", "value": value}


static func cond(quality: StringName, op: String, value: Variant = null) -> Dictionary:
	var out: Dictionary = {"quality": quality, "op": op}
	if value != null:
		out["value"] = value
	return out


static func journal(op: String, id: StringName) -> Dictionary:
	return {"op": op, "id": id}


static func storylet(
	id: StringName, phase: Phase.Id, choices: Array = [], conditions: Array = [], priority: int = 0
) -> HllStorylet:
	var s := HllStorylet.new()
	s.id = id
	s.phase = phase
	s.text = "Text of %s." % id
	s.priority = priority
	var typed_conditions: Array[Dictionary] = []
	for item: Dictionary in conditions:
		typed_conditions.append(item)
	s.conditions = typed_conditions
	var typed_choices: Array[Dictionary] = []
	for item: Dictionary in choices if not choices.is_empty() else [choice("Go on.")]:
		typed_choices.append(item)
	s.choices = typed_choices
	return s


## One storylet in every phase that has no conditions: the floor a real phase stands on.
static func floor_storylets() -> Array[HllStorylet]:
	var out: Array[HllStorylet] = []
	for phase: Phase.Id in Phase.ORDER:
		out.append(storylet(StringName("floor_%d" % int(phase)), phase))
	return out


static func clue(
	id: StringName, objective: StringName, scope: HllClue.Scope = HllClue.Scope.SHARED
) -> HllClue:
	var c := HllClue.new()
	c.id = id
	c.objective = objective
	c.scope = scope
	c.title = "Title of %s" % id
	c.text = "Text of %s." % id
	return c


static func objective(id: StringName, needed: int = 1) -> HllObjective:
	var o := HllObjective.new()
	o.id = id
	o.title = "Title of %s" % id
	o.text = "Text of %s." % id
	o.clues_needed = needed
	return o


static func line(
	id: StringName, phase: Phase.Id, text: String, after_choice: Dictionary = {}
) -> HllNarrationLine:
	var l := HllNarrationLine.new()
	l.id = id
	l.phase = phase
	l.text = text
	l.after_choice = after_choice
	return l


## A registry of exactly these resources (the shipped content is not included).
static func registry(
	storylets: Array = [], clues: Array = [], objectives: Array = [], lines: Array = []
) -> HllRegistry:
	var reg := HllContent.declare()
	for s: HllStorylet in storylets:
		reg.add(HllContent.KIND_STORYLET, s)
	for c: HllClue in clues:
		reg.add(HllContent.KIND_CLUE, c)
	for o: HllObjective in objectives:
		reg.add(HllContent.KIND_OBJECTIVE, o)
	for l: HllNarrationLine in lines:
		reg.add(HllContent.KIND_NARRATION, l)
	return reg


## The shipped content with extra storylets added.
static func shipped_plus(extra: Array = []) -> HllRegistry:
	var reg := HllContent.load_all()
	for s: HllStorylet in extra:
		reg.add(HllContent.KIND_STORYLET, s)
	return reg


static func has_problem(problems: Array[String], needle: String) -> bool:
	for line_text in problems:
		if line_text.contains(needle):
			return true
	return false
