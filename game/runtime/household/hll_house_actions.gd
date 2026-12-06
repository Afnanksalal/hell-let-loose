class_name HllHouseActions
extends RefCounted
## What pressing "interact" at a thing in the house asks of the household, by time of day
## and by what the baby holds. Pure, so the choices are testable without a scene.
##
## A plan is {"usable": bool, "prompt": String, "steps": Array[Dictionary], "line": String,
## "ends_day": bool, "local_hide": bool, "slow_motion": bool, "panel": String}. A plan with a
## panel opens that panel of the game (the crafting table) and asks the household nothing.
## Each step is a request: {"verb", "kind"?, "at"?, "spot"?}. The scene sends the steps in
## order and stops at the first one the household refuses. `line` is what the baby says when
## nothing is asked.

const NONE_PLAN: Dictionary = {
	"usable": false,
	"prompt": "",
	"steps": [],
	"line": "",
	"ends_day": false,
	"local_hide": false,
	"slow_motion": false,
	"panel": "",
}
const HIDING_STAGE: int = HllEscape.Stage.HIDING


## The plan for `kind` in `phase` (DAY, SUNSET or DAWN) given the household's `view` and
## the default `prompt` of the thing.
static func plan(kind: StringName, phase: Phase.Id, view: Dictionary, prompt: String) -> Dictionary:
	var out := NONE_PLAN.duplicate(true)
	out["prompt"] = prompt
	var held: Array = view.get("held", [])
	match phase:
		Phase.Id.DAY:
			_day(out, kind, held, view)
		Phase.Id.SUNSET:
			_sunset(out, kind, held, view)
		Phase.Id.DAWN:
			if kind == &"crib":
				_use(out, [_step(&"return_home", &"", &"crib")])
				out["prompt"] = "E  Climb back into the crib"
	return out


static func _day(out: Dictionary, kind: StringName, held: Array, view: Dictionary) -> void:
	match kind:
		&"crib":
			_use(out, [_step(&"nap", &"", &"crib")])
			out["ends_day"] = true
		&"flashlight":
			if held.has("flashlight"):
				_say(out, "You already have the flashlight.")
			else:
				_use(out, [_step(&"take", &"flashlight", &"flashlight")])
		&"blanket":
			if held.has("blanket"):
				_use(out, [_step(&"hug", &"", &"blanket")])
				out["prompt"] = "E  Hug your blanket"
			else:
				_use(out, [_step(&"take", &"blanket", &"blanket")])
		&"vase":
			if bool(view.get("vase_gone", false)):
				_say(out, "It is already in a hundred pieces.")
			else:
				_use(out, [_step(&"break_vase", &"", &"vase")])
				out["slow_motion"] = true
		&"dog":
			if held.has("cookie"):
				_use(out, [_step(&"feed_dog", &"cookie", &"dog")])
			elif bool(view.get("dog_friend", false)):
				_use(out, [_step(&"pet_dog", &"", &"dog")])
				out["prompt"] = "E  Pet the dog"
			else:
				_say(out, "The dog stares at your empty hands.")
		&"cookie_jar":
			if held.has("cookie"):
				_use(out, [_step(&"eat", &"cookie", &"cookie_jar")])
				out["prompt"] = "E  Eat the cookie"
			else:
				_use(out, [_step(&"take", &"cookie", &"cookie_jar")])
		&"bottle":
			_use(out, [_step(&"feed", &"", &"bottle")])
		&"neighbour":
			# A baby with the flashlight pranks the neighbour; any other baby waves.
			if held.has("flashlight"):
				_use(out, [_step(HllVisitor.GESTURE_PRANK, &"", &"")])
				out["prompt"] = "E  Shine the flashlight at the neighbour"
			else:
				_use(out, [_step(HllVisitor.GESTURE_WAVE, &"", &"")])
		&"toy_chest":
			out["usable"] = true
			out["local_hide"] = true
		&"craft_table":
			out["usable"] = true
			out["panel"] = "craft"
		&"memory_box":
			out["usable"] = true
			out["panel"] = "box"


static func _sunset(out: Dictionary, kind: StringName, held: Array, view: Dictionary) -> void:
	match kind:
		&"toy_chest":
			var hiding := int(view.get("stage", 0)) == HIDING_STAGE
			_use(out, [_step(&"unhide" if hiding else &"hide", &"", &"toy_chest")])
			if hiding:
				out["prompt"] = "E  Leave the hiding spot"
		&"crib":
			if held.has("blanket"):
				_use(out, [_step(&"drop", &"blanket", &"crib", &"crib")])
				out["prompt"] = "E  Tuck the blanket in the crib"
		&"blanket":
			if held.has("blanket"):
				_use(out, [_step(&"hug", &"", &"blanket")])
				out["prompt"] = "E  Hug your blanket"
			else:
				_use(out, [_step(&"take", &"blanket", &"blanket")])
		&"toy_pile":
			var steps: Array[Dictionary] = []
			if not held.has("toy"):
				steps.append(_step(&"take", &"toy", &"toy_pile"))
			steps.append(_step(&"distract", &"toy", &"toy_pile"))
			_use(out, steps)


static func _step(
	verb: StringName, kind: StringName, at: StringName, spot: StringName = &""
) -> Dictionary:
	var step: Dictionary = {"verb": String(verb), "at": String(at)}
	if kind != &"":
		step["kind"] = String(kind)
	if spot != &"":
		step["spot"] = String(spot)
	return step


static func _use(out: Dictionary, steps: Array[Dictionary]) -> void:
	out["usable"] = true
	out["steps"] = steps


static func _say(out: Dictionary, line: String) -> void:
	out["usable"] = true
	out["line"] = line
