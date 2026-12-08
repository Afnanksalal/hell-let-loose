class_name HllNarrator
extends RefCounted
## Turns campaign state and the journal into short comic callbacks.
## Tone: tiny babies taking huge duties very seriously.
##
## A rule has `phases`, optional `conditions` (same format as storylets),
## optional `fired` (a storylet id found in the journal) and `lines`.

const RULES: Array = [
	{
		"phases": [Phase.Id.MORNING],
		"topic": &"vase_broken",
		"conditions": [{"quality": &"vase_broken", "op": "flag"}],
		"lines":
		[
			"The vase has been declared missing in action. Nobody at crib level knows anything.",
			"Mom stands over the vase pieces. You stand over them too, with the same face. A baby face.",
			"The vase is in a better place now: many small places, all over the floor.",
		],
	},
	{
		"phases": [Phase.Id.MORNING],
		"topic": &"cookies_eaten",
		"conditions": [{"quality": &"cookies_eaten", "op": ">=", "value": 2}],
		"lines":
		[
			"Cookie crumbs on the onesie remain unexplained. Experts blame wind.",
			"The cookie jar is lighter by {cookies_eaten}. The babies are heavier by exactly that.",
		],
	},
	{
		"phases": [Phase.Id.MORNING],
		"topic": &"suspicion",
		"conditions": [{"quality": &"suspicion", "op": ">=", "value": 60}],
		"lines":
		[
			"Dad squints at you over his coffee. You squint back. It is a standoff between professionals.",
			"Suspicion is at {suspicion}. Even the dog is acting innocent, which is how you know.",
		],
	},
	{
		"phases": [Phase.Id.MORNING],
		"topic": &"night_won",
		"conditions": [{"quality": &"night_won", "op": "flag"}],
		"lines":
		[
			"A hero wakes up in a crib. History will never know. The nap schedule insists.",
			"Last night: one monster defeated. This morning: one very serious yawn.",
		],
	},
	{
		"phases": [Phase.Id.MORNING],
		"topic": &"night_lost",
		"conditions": [{"quality": &"night_lost", "op": "flag"}],
		"lines":
		[
			"The night went badly. The babies are brave about it, mostly by crying.",
			"A tactical retreat, said the babies, wearing the same face as a loss.",
		],
	},
	{
		"phases": [Phase.Id.NIGHT, Phase.Id.BEDTIME],
		"topic": &"dog_friend",
		"conditions": [{"quality": &"dog_friend", "op": "flag"}],
		"lines":
		[
			"Biscuit the dog guards the door. He is not trained for this. Neither are you.",
			"A loyal dog sits nearby, wagging with the confidence of someone who has no plan.",
		],
	},
	{
		"phases": [Phase.Id.NIGHT],
		"topic": &"has_flashlight",
		"conditions": [{"quality": &"has_flashlight", "op": "flag"}],
		"lines":
		[
			"The flashlight is held with both hands and total authority.",
			"One baby holds the flashlight. Everyone else holds that baby. It is a system.",
		],
	},
	{
		"phases": [Phase.Id.DAY],
		"topic": &"day_vase_wobble",
		"fired": &"day_vase_wobble",
		"lines": ["Somewhere, a vase remembers what you did."],
	},
	{
		"phases": [Phase.Id.DAY, Phase.Id.BEDTIME],
		"topic": &"suspicion",
		"conditions": [{"quality": &"suspicion", "op": ">=", "value": 40}],
		"lines":
		[
			"The grown-ups have started whispering. Whispering is how you know it is serious.",
			"Suspicion sits at {suspicion}. The house feels like it is holding its breath.",
		],
	},
]


## Every matching callback line for the phase. One line per rule, picked with a
## seed from the state so the same state always reads the same.
## With a `variety` engine each matching rule is spoken by the grammar instead of its
## fixed lines: a fresh line about the rule's topic, never repeated until it runs out.
static func callbacks(
	state: CampaignState, phase: Phase.Id, variety: HllVariety = null
) -> Array[String]:
	var out: Array[String] = []
	var index := 0
	for rule: Dictionary in RULES:
		index += 1
		if not _rule_matches(rule, state, phase):
			continue
		if variety != null:
			var spoken := variety.compose(&"narrator", phase, state, StringName(rule["topic"]))
			if spoken != null:
				out.append(spoken.text)
				continue
		var lines: Array = rule["lines"]
		var rng := RandomNumberGenerator.new()
		rng.seed = state.rng_seed + state.day_index + index * 31
		out.append(HllStorylet.render_template(lines[rng.randi() % lines.size()], state))
	return out


## Callback lines joined for display. Empty when nothing applies.
static func narrate(state: CampaignState, phase: Phase.Id, variety: HllVariety = null) -> String:
	return "\n".join(callbacks(state, phase, variety))


static func _rule_matches(rule: Dictionary, state: CampaignState, phase: Phase.Id) -> bool:
	if not (rule["phases"] as Array).has(phase):
		return false
	for cond: Dictionary in rule.get("conditions", []):
		if not HllStorylet.check_condition(cond, state):
			return false
	if rule.has("fired"):
		var found := false
		for entry in state.journal:
			if (
				entry.get("kind") == HllStorySelector.JOURNAL_STORYLET
				and entry.get("id") == rule["fired"]
			):
				found = true
				break
		if not found:
			return false
	return true
