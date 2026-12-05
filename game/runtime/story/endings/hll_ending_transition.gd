class_name HllEndingTransition
extends RefCounted
## The adapter between an earned ending and the generation handoff. The host API is
## `HllGenerationTransition.begin(path, payload, ending) -> Result` with `ok()`, `status`,
## `message` and `payload`. `bridge` wraps that object (or any object with the same
## `begin`); `from_callable` wraps a function with the same arguments that returns that
## result or a dictionary {"ok", "status", "message", "payload"}. An unwired adapter
## refuses every handoff, so nothing irreversible happens by accident.

const NOT_WIRED: int = -1
const BAD_ANSWER: int = -2

var _target: Object = null
var _call: Callable = Callable()


static func bridge(target: Object) -> HllEndingTransition:
	var out := HllEndingTransition.new()
	if target != null and target.has_method("begin"):
		out._target = target
	return out


static func from_callable(begin_call: Callable) -> HllEndingTransition:
	var out := HllEndingTransition.new()
	out._call = begin_call
	return out


func is_wired() -> bool:
	return _target != null or _call.is_valid()


## {"ok": bool, "status": int, "message": String, "payload": Dictionary}
func begin(path: String, payload: Dictionary, ending: StringName) -> Dictionary:
	if not is_wired():
		return _answer(false, NOT_WIRED, "the generation handoff is not wired", {})
	var raw: Variant = (
		_target.call("begin", path, payload, ending)
		if _target != null
		else _call.call(path, payload, ending)
	)
	return read_answer(raw)


## Reads what the host API answered, as a result object or a dictionary.
static func read_answer(raw: Variant) -> Dictionary:
	if raw is Dictionary:
		var data: Dictionary = raw
		var result_payload: Variant = data.get("payload", {})
		var status: Variant = data.get("status")
		return _answer(
			data.get("ok") is bool and bool(data["ok"]),
			int(status) if status is int else BAD_ANSWER,
			str(data.get("message", "")),
			result_payload if result_payload is Dictionary else {}
		)
	if raw is Object and (raw as Object).has_method("ok"):
		var result := raw as Object
		var result_payload: Variant = result.get("payload")
		var said_ok: Variant = result.call("ok")
		return _answer(
			said_ok is bool and bool(said_ok),
			int(result.get("status")) if result.get("status") is int else BAD_ANSWER,
			str(result.get("message")) if result.get("message") != null else "",
			result_payload if result_payload is Dictionary else {}
		)
	return _answer(false, BAD_ANSWER, "the generation handoff gave no readable answer", {})


static func _answer(ok: bool, status: int, message: String, payload: Dictionary) -> Dictionary:
	return {"ok": ok, "status": status, "message": message, "payload": payload}
