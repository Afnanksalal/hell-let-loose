class_name HllFakeClock
extends RefCounted
## Manual clock for tests. Time only moves when the test calls `advance`, and scheduled
## callbacks run in time order (ties in scheduling order), so timing tests never sleep
## and never depend on frame rate.

var now_msec: int = 0

var _next_id: int = 1
## Each entry: {"id": int, "at": int, "callback": Callable}
var _pending: Array[Dictionary] = []


## Seconds, for code that takes a float time.
func now_seconds() -> float:
	return float(now_msec) / 1000.0


## Run `callback` once, `delay_msec` from now. Returns an id for `cancel`.
func schedule(delay_msec: int, callback: Callable) -> int:
	var id: int = _next_id
	_next_id += 1
	_pending.append({"id": id, "at": now_msec + maxi(delay_msec, 0), "callback": callback})
	return id


func cancel(id: int) -> bool:
	for i in _pending.size():
		if _pending[i]["id"] == id:
			_pending.remove_at(i)
			return true
	return false


func pending_count() -> int:
	return _pending.size()


## Move time forward and run everything that falls due, earliest first. A callback may
## schedule more work; it runs in this same call when it falls inside the window.
## Returns how many callbacks ran.
func advance(delta_msec: int) -> int:
	assert(delta_msec >= 0, "HllFakeClock cannot go backwards")
	var target: int = now_msec + maxi(delta_msec, 0)
	var ran: int = 0
	while true:
		var index: int = _next_due(target)
		if index < 0:
			break
		var entry: Dictionary = _pending[index]
		_pending.remove_at(index)
		now_msec = maxi(now_msec, int(entry["at"]))
		var callback: Callable = entry["callback"]
		if callback.is_valid():
			callback.call()
		ran += 1
	now_msec = target
	return ran


## Advance until nothing is scheduled. `limit_msec` stops runaway rescheduling.
func advance_until_idle(limit_msec: int = 600000) -> int:
	var ran: int = 0
	var deadline: int = now_msec + limit_msec
	while not _pending.is_empty():
		var soonest: int = _earliest()
		if soonest > deadline:
			break
		ran += advance(maxi(soonest - now_msec, 0))
	return ran


func _earliest() -> int:
	var soonest: int = int(_pending[0]["at"])
	for entry in _pending:
		soonest = mini(soonest, int(entry["at"]))
	return soonest


func _next_due(target: int) -> int:
	var best: int = -1
	for i in _pending.size():
		var at: int = _pending[i]["at"]
		if at > target:
			continue
		if best < 0 or at < int(_pending[best]["at"]):
			best = i
	return best
