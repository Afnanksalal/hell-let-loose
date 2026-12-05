class_name HllHouseLink
extends RefCounted
## What the house scene talks to. The scene never touches the household: it asks this link
## to make a request, to report where the baby is, or to say the parent saw it, and it
## listens for the answers and for the household's view. The game builds the link: on the
## host (and in a solo game) it calls HllHouseHost directly, on a client it sends the same
## messages over the network. The scene cannot tell which.
##
## Answers are plain data (HllHouseHost.answer_of) and the view is HllHouseHost.snapshot.

## The household answered request `request_id` (a refusal has `ok` false and a reason).
signal answered(request_id: String, answer: Dictionary)
## The household changed: needs, suspicion, what the baby holds.
signal view_changed(view: Dictionary)
## Things that happened with no request behind them (a cry, a noise, a power, a check).
signal events_arrived(events: Array)
## The household settled a claim that the parent saw the baby: {accepted, reason, caught,
## plopped, failed}.
signal caught(info: Dictionary)

## The latest view. Empty until the first one arrives.
var view: Dictionary = {}

var _send_request: Callable
var _send_position: Callable
var _send_seen: Callable
var _counter: int = 0
var _last_pos: Vector2 = Vector2.ZERO
## request id -> Callable(answer)
var _then: Dictionary = {}


## `send_request(payload: Dictionary)`, `send_position(pos: Vector2)` and
## `send_seen(bedtime: bool, pos: Vector2)` carry the scene's messages to the household.
func _init(p_send_request: Callable, p_send_position: Callable, p_send_seen: Callable) -> void:
	_send_request = p_send_request
	_send_position = p_send_position
	_send_seen = p_send_seen


## Asks the household to do `verb`. `fields` adds "kind", "at", "spot" or "target"; the
## baby's position goes with it. `then` is called with the answer (the answer may come
## before this returns, or a moment later over the network). Returns the request's id.
func request(
	verb: StringName, fields: Dictionary, pos: Vector2, then: Callable = Callable()
) -> String:
	_counter += 1
	var id := "r%d" % _counter
	var payload: Dictionary = fields.duplicate()
	payload["id"] = id
	payload["verb"] = String(verb)
	payload["x"] = pos.x
	payload["y"] = pos.y
	if then.is_valid():
		_then[id] = then
	_send_request.call(payload)
	return id


func report_position(pos: Vector2) -> void:
	_last_pos = pos
	_send_position.call(pos)


## Says the parent saw the baby where it last reported being.
func claim_seen(bedtime: bool) -> void:
	_send_seen.call(bedtime, _last_pos)


## Where the baby last said it was.
func last_position() -> Vector2:
	return _last_pos


# --- what the game delivers ----------------------------------------------------------------


func receive_answer(request_id: String, answer: Dictionary) -> void:
	answered.emit(request_id, answer)
	if _then.has(request_id):
		var then: Callable = _then[request_id]
		_then.erase(request_id)
		then.call(answer)


## Forgets the requests nobody answered (a new phase starts).
func forget_pending() -> void:
	_then.clear()


func receive_view(new_view: Dictionary) -> void:
	view = new_view
	view_changed.emit(view)


func receive_events(events: Array) -> void:
	if not events.is_empty():
		events_arrived.emit(events)


func receive_caught(info: Dictionary) -> void:
	caught.emit(info)


## True when the baby holds an item of `kind`.
func holds(kind: StringName) -> bool:
	return (view.get("held", []) as Array).has(String(kind))
