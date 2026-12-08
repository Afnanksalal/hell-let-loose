class_name HllStorylet
extends Resource
## One authored story piece. It fires when its phase matches and every condition
## holds against the CampaignState. Code holds no story text; this Resource does.
##
## Condition: {quality: StringName, op: ">=" | "<=" | "==" | "flag" | "not_flag", value: Variant}
## Effect:    {quality: StringName, op: "set" | "add", value: Variant}
## Choice:    {label: String, effects: Array[Dictionary], follow_up: StringName (optional),
##             conditions: Array[Dictionary] (optional, the choice is hidden until they hold),
##             journal: Array[Dictionary] (optional)}
## Journal entry: {op: "open" | "complete" | "fail" | "discover", id: StringName}
##
## Journal entries open or close an objective, or discover a clue. They are kept apart from
## `effects`, which only write campaign qualities; HllStoryEngine applies them to its
## HllStoryJournal. A condition on the reserved quality "@day" reads the campaign day.
##
## A storylet that needs `participants` (ids such as "dog") is only offered while each
## is present: the quality "away_<id>" marks one as unavailable. Then `fallback_id`
## names the storylet to play instead.

## Qualities that stay inside a range when an effect writes them.
const CLAMPS: Dictionary = {
	&"suspicion": [0.0, 100.0],
	&"cookies_eaten": [0.0, 99.0],
	&"clue_count": [0.0, 99.0],
	&"haunt_level": [0.0, 9.0],
}
## Journal entry ops of a choice.
const JOURNAL_OPS: Array[String] = ["open", "discover", "complete", "fail"]
const STATE_OPS: Array[String] = ["set", "add"]
const CONDITION_OPS: Array[String] = [">=", "<=", "==", "flag", "not_flag"]
## The quality name that reads the campaign day.
const DAY_QUALITY: StringName = &"@day"
const AWAY_PREFIX: String = "away_"

@export var id: StringName = &""
@export var phase: Phase.Id = Phase.Id.DAY
@export var conditions: Array[Dictionary] = []
@export var weight: float = 1.0
@export var priority: int = 0
@export var once: bool = false
@export var participants: Array[StringName] = []
@export var fallback_id: StringName = &""
@export_multiline var text: String = ""
@export var choices: Array[Dictionary] = []


## True when every condition holds. Phase and `once` are the selector's job.
func conditions_met(state: CampaignState) -> bool:
	for cond: Dictionary in conditions:
		if not check_condition(cond, state):
			return false
	return true


## Narrator text with {quality} placeholders replaced by current values.
func render_text(state: CampaignState) -> String:
	return render_template(text, state)


## The participants that are not available right now (marked away).
func missing_participants(state: CampaignState) -> Array[StringName]:
	var out: Array[StringName] = []
	for who in participants:
		if state.has_flag(StringName(AWAY_PREFIX + String(who))):
			out.append(who)
	return out


## True when `choice` has no conditions or all of them hold.
static func choice_visible(choice: Dictionary, state: CampaignState) -> bool:
	for cond: Dictionary in choice.get("conditions", []):
		if not check_condition(cond, state):
			return false
	return true


static func check_condition(cond: Dictionary, state: CampaignState) -> bool:
	var quality := StringName(cond.get("quality", ""))
	var op := String(cond.get("op", "=="))
	var value: Variant = cond.get("value", 0)
	var current: Variant = (
		float(state.day_index) if quality == DAY_QUALITY else state.get_q(quality, 0)
	)
	match op:
		"flag":
			return state.has_flag(quality)
		"not_flag":
			return not state.has_flag(quality)
		">=":
			return float(current) >= float(value)
		"<=":
			return float(current) <= float(value)
		"==":
			return same_value(current, value)
	return false


## Equal values of the same kind. Text compares with text and numbers with numbers; values
## of different kinds are never equal, and comparing them never raises.
static func same_value(a: Variant, b: Variant) -> bool:
	var a_text := a is String or a is StringName
	var b_text := b is String or b is StringName
	if a_text or b_text:
		return a_text and b_text and String(a) == String(b)
	var a_number := a is int or a is float
	var b_number := b is int or b is float
	if a_number or b_number:
		return a_number and b_number and float(a) == float(b)
	return typeof(a) == typeof(b) and a == b


static func apply_effect(effect: Dictionary, state: CampaignState) -> void:
	var quality := StringName(effect.get("quality", ""))
	var value: Variant = effect.get("value", 0)
	match String(effect.get("op", "set")):
		"set":
			state.set_q(quality, value)
		"add":
			state.add_q(quality, float(value))
		_:
			push_warning("HllStorylet: unknown effect op '%s'" % effect.get("op"))
			return
	if CLAMPS.has(quality):
		var bounds: Array = CLAMPS[quality]
		var current := float(state.get_q(quality, 0))
		state.set_q(quality, clampf(current, float(bounds[0]), float(bounds[1])))


static func apply_effects(effects: Array, state: CampaignState) -> void:
	for effect: Dictionary in effects:
		apply_effect(effect, state)


static func render_template(template: String, state: CampaignState) -> String:
	var regex := RegEx.new()
	regex.compile("\\{(\\w+)\\}")
	var out := template
	for m: RegExMatch in regex.search_all(template):
		var key := StringName(m.get_string(1))
		out = out.replace(m.get_string(0), format_value(state.get_q(key, 0)))
	return out


static func format_value(value: Variant) -> String:
	if value is float and is_equal_approx(value, roundf(value)):
		return str(int(value))
	return str(value)
