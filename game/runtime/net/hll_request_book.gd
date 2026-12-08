class_name HllRequestBook
extends RefCounted
## The host's memory of the requests each player already sent. A request id is handled
## once: a repeat gets the stored verdict and the handler does not run again. That is what
## keeps a retry after a reconnect from granting a reward twice.
##
## Ids are remembered per player id (not peer id), so the memory survives a reconnect.
## Each player has room for `limit` ids. When the oldest is evicted, every id at or below
## it is treated as stale, so an evicted id can never run a second time.

var limit: int

## pid -> {"ids": {request id -> verdict}, "order": Array[int], "floor": int}
var _books: Dictionary = {}


func _init(p_limit: int = 128) -> void:
	limit = maxi(p_limit, 1)


## The stored verdict for a request id the player sent before, with "duplicate" set, or
## {} when the id is new. An id at or below the eviction floor is answered as stale.
func recall(pid: int, request_id: int) -> Dictionary:
	if request_id <= 0 or not _books.has(pid):
		return {}
	var book: Dictionary = _books[pid]
	var known: Dictionary = book["ids"]
	if known.has(request_id):
		var again: Dictionary = (known[request_id] as Dictionary).duplicate()
		again["duplicate"] = true
		return again
	if request_id <= int(book["floor"]):
		return {"ok": false, "reason": "stale request id", "kind": "", "duplicate": false}
	return {}


func remember(pid: int, request_id: int, verdict: Dictionary) -> void:
	if request_id <= 0 or pid <= 0:
		return
	if not _books.has(pid):
		_books[pid] = {"ids": {}, "order": [], "floor": 0}
	var book: Dictionary = _books[pid]
	(book["ids"] as Dictionary)[request_id] = verdict.duplicate()
	var order: Array = book["order"]
	order.append(request_id)
	if order.size() > limit:
		var evicted: int = order.pop_front()
		(book["ids"] as Dictionary).erase(evicted)
		book["floor"] = maxi(int(book["floor"]), evicted)


func forget(pid: int) -> void:
	_books.erase(pid)


func clear() -> void:
	_books.clear()
