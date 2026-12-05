class_name HllStorylet
extends Resource
## One authored story piece. It fires when its phase matches and every condition
## holds against the CampaignState. Code holds no story text; this Resource does.
##
## Condition: {quality: StringName, op: ">=" | "<=" | "==" | "flag" | "not_flag", value: Variant}
## Effect:    {quality: StringName, op: "set" | "add", value: Variant}
## Choice:    {label: String, effects: Array[Dictionary], follow_up: StringName (optional)}

## Qualities that stay inside a range when an effect writes them.
const CLAMPS: Dictionary = {&"suspicion": [0.0, 100.0]}

@export var id: StringName = &""
@export var phase: Phase.Id = Phase.Id.DAY
@export var conditions: Array[Dictionary] = []
@export var weight: float = 1.0
@export var priority: int = 0
@export var once: bool = false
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


static func check_condition(cond: Dictionary, state: CampaignState) -> bool:
	var quality := StringName(cond.get("quality", ""))
	var op := String(cond.get("op", "=="))
	var value: Variant = cond.get("value", 0)
	match op:
		"flag":
			return state.has_flag(quality)
		"not_flag":
			return not state.has_flag(quality)
		">=":
			return float(state.get_q(quality, 0)) >= float(value)
		"<=":
			return float(state.get_q(quality, 0)) <= float(value)
		"==":
			return state.get_q(quality, 0) == value
	push_warning("HllStorylet: unknown condition op '%s'" % op)
	return false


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
