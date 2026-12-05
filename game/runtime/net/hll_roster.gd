class_name HllRoster
extends RefCounted
## The host's list of players, by stable player id (pid). A pid is handed out once and
## survives a reconnect: a player who drops keeps its record, with the peer id cleared,
## and a client that comes back with the record's secret token takes it again. A record
## that stays away longer than the grace period is forfeited by the host.
##
## The roster holds no network state of its own; HllNet decides when to add, detach and
## forfeit, and builds the lobby's `peers` entries from these records.

const HOST_PID: int = 1

## pid -> {"peer": int (0 when away), "token": String, "name": String, "look": Dictionary
##         (the wire form of an HllLook the host admitted), "gone_at": int}
var _players: Dictionary = {}
var _next_pid: int = HOST_PID + 1


func reset() -> void:
	_players.clear()
	_next_pid = HOST_PID + 1


## Adds a new player and returns its pid. The host is always pid 1.
func add(peer_id: int, display_name: String, look: HllLook, token: String) -> int:
	var pid := HOST_PID
	if peer_id != HllNet.HOST_ID:
		pid = _next_pid
		_next_pid += 1
	_players[pid] = {
		"peer": peer_id,
		"token": token,
		"name": display_name,
		"look": look.to_wire(),
		"gone_at": -1,
	}
	return pid


func has(pid: int) -> bool:
	return _players.has(pid)


func record(pid: int) -> Dictionary:
	return (_players.get(pid, {}) as Dictionary).duplicate()


## Gives an away player's slot to a new peer.
func rebind(pid: int, peer_id: int) -> void:
	if _players.has(pid):
		_players[pid]["peer"] = peer_id
		_players[pid]["gone_at"] = -1


## Marks a player as away since `now`. It keeps its record.
func detach(pid: int, now: int) -> void:
	if _players.has(pid):
		_players[pid]["peer"] = 0
		_players[pid]["gone_at"] = now


## Removes a player for good. The host cannot be removed. Returns true when it existed.
func forfeit(pid: int) -> bool:
	if pid == HOST_PID:
		return false
	return _players.erase(pid)


## The pid of an away player whose token matches, or 0.
func pid_for_token(token: String) -> int:
	if token.is_empty():
		return 0
	for pid: int in _players:
		var entry: Dictionary = _players[pid]
		if int(entry["peer"]) == 0 and String(entry["token"]) == token:
			return pid
	return 0


## The peer a player is connected as, or 0 when it is away or unknown.
func peer_of(pid: int) -> int:
	return int((_players.get(pid, {}) as Dictionary).get("peer", 0))


## Replaces the look of a player. Returns false for an unknown pid.
func set_look(pid: int, look: HllLook) -> bool:
	if not _players.has(pid):
		return false
	_players[pid]["look"] = look.to_wire()
	return true


func name_of(pid: int) -> String:
	return String((_players.get(pid, {}) as Dictionary).get("name", ""))


## Every pid with a slot, sorted.
func ids() -> Array[int]:
	var out: Array[int] = []
	for pid: int in _players:
		out.append(pid)
	out.sort()
	return out


## Players inside the grace period, sorted.
func away_ids() -> Array[int]:
	var out: Array[int] = []
	for pid in ids():
		if int(_players[pid]["peer"]) == 0:
			out.append(pid)
	return out


## Away players whose grace period ended by `now`.
func expired(now: int, grace_msec: int) -> Array[int]:
	var out: Array[int] = []
	for pid in away_ids():
		if now - int(_players[pid]["gone_at"]) >= grace_msec:
			out.append(pid)
	return out
