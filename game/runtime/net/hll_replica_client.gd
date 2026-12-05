class_name HllReplicaClient
extends RefCounted
## Client side of state replication: a read-only copy of the host's domains.
##
## Nothing the host sends is trusted. A message must pass its schema; a domain must be
## one the client declared and pass that domain's validator; a delta must build on the
## revision the client holds and produce the digest the host announced. A message that
## fails is refused whole and changes nothing.
##
## What the client does when the wire misbehaves:
## - duplicate or old delta: ignored (counted in `duplicates`).
## - delta ahead of the client (an earlier one is late or lost): kept for up to
##   `MAX_BUFFERED` revisions. If the gap is still open after `GAP_TIMEOUT_MSEC`, the
##   client asks the host for a full copy of that domain.
## - delta whose result does not match its digest, or a beat whose digest differs from the
##   client's at the same revision: a divergence. It is recorded in `divergence_log` and
##   the client asks for a full copy.
## - a request that gets no answer is repeated every `RESYNC_RETRY_MSEC`.
##
## The class reads no clock and has no sockets: `now` is `func() -> int` (msec) and
## `send_to_host` is `func(message: Dictionary) -> void`.

signal changed(domain: StringName, was_full: bool)
signal diverged(domain: StringName, kind: String)
signal refused(reason: String)

const GAP_TIMEOUT_MSEC: int = 400
const RESYNC_RETRY_MSEC: int = 1500
const MAX_BUFFERED: int = 32
const MAX_LOG: int = 64

var epoch: int = 0
var duplicates: int = 0
var stale: int = 0
var applied_deltas: int = 0
var applied_fulls: int = 0
var refused_count: int = 0
var resyncs_requested: int = 0
## Domains the host sent that this client never declared. They are ignored, not stored.
var unknown_domains: int = 0
## {"domain", "kind", "at", "local_rev", "recovered_at"} (recovered_at is -1 until healed).
var divergence_log: Array[Dictionary] = []

var _send_to_host: Callable
var _now: Callable
## name -> Callable: func(data: Dictionary) -> String ("" when valid)
var _validators: Dictionary = {}
## name -> {"rev": int, "data": Dictionary, "dg": String, "pending": Dictionary,
##          "gap_since": int, "behind_since": int}
var _domains: Dictionary = {}
## domain (or &"*" for everything) -> msec of the last request
var _asked: Dictionary = {}


func _init(send_to_host: Callable, now_msec: Callable) -> void:
	_send_to_host = send_to_host
	_now = now_msec


## Allows a domain. `validator` is `func(data: Dictionary) -> String` and returns "" when
## the data is acceptable. A domain with no validator is refused.
func declare(domain: StringName, validator: Callable) -> void:
	_validators[domain] = validator


func is_synced() -> bool:
	return epoch != 0


func has_domain(domain: StringName) -> bool:
	return _domains.has(domain)


## The held copy of a domain. Read it, do not change it.
func data(domain: StringName) -> Dictionary:
	return (_domains[domain]["data"] as Dictionary) if _domains.has(domain) else {}


func rev(domain: StringName) -> int:
	return int((_domains.get(domain, {}) as Dictionary).get("rev", 0))


func digest_of(domain: StringName) -> String:
	return String((_domains.get(domain, {}) as Dictionary).get("dg", ""))


## Forget everything, for a client that left the game.
func reset() -> void:
	epoch = 0
	_domains.clear()
	_asked.clear()


## Handles one message from the host. Returns "" when it was understood (even if it
## changed nothing) or the reason it was refused.
func receive(message: Variant) -> String:
	var problem := _check_message(message)
	if not problem.is_empty():
		return _refuse(problem)
	var msg: Dictionary = message
	match String(msg["k"]):
		"full":
			return _on_full(msg)
		"delta":
			return _on_delta(msg)
	return _on_beat(msg)


## "" when the message has a known kind and fits its schema and the size limit.
func _check_message(message: Variant) -> String:
	if not message is Dictionary or not (message as Dictionary).get("k") is String:
		return "not a replication message"
	var kind: String = (message as Dictionary)["k"]
	var specs: Dictionary = HllNetCodec.replica_message_spec()
	if not specs.has(kind) or kind == "resync":
		return "unknown message kind"
	if not HllNetCodec.fits(message, HllNetCodec.MAX_MESSAGE_BYTES):
		return "message too large"
	return HllSchema.validate(message, specs[kind])


## Call often. Opens a resync for a gap that did not close and repeats a request that
## got no answer.
func tick() -> void:
	var now: int = int(_now.call())
	if epoch == 0:
		_ask([], now)
		return
	for domain: StringName in _domains:
		var entry: Dictionary = _domains[domain]
		var waiting_since: int = _earliest(int(entry["gap_since"]), int(entry["behind_since"]))
		if waiting_since >= 0 and now - waiting_since >= GAP_TIMEOUT_MSEC:
			_ask([domain], now)


# ---------------------------------------------------------------- internals


func _on_full(msg: Dictionary) -> String:
	var incoming_epoch: int = msg["e"]
	var all: bool = msg["all"]
	if incoming_epoch != epoch and not all:
		stale += 1
		return ""
	var checked: Dictionary = {}
	for key: Variant in msg["domains"]:
		var domain := StringName(key)
		if not _validators.has(domain):
			unknown_domains += 1
			continue
		var item: Dictionary = msg["domains"][key]
		var problem := _validate(domain, item["data"])
		if problem.is_empty() and HllNetCodec.digest(item["data"]) != String(item["dg"]):
			problem = "digest does not match the data"
		if not problem.is_empty():
			return _refuse("%s: %s" % [key, problem])
		checked[domain] = item
	if incoming_epoch != epoch:
		epoch = incoming_epoch
		_domains.clear()
	var now: int = int(_now.call())
	for domain: StringName in checked:
		var item: Dictionary = checked[domain]
		var held: Dictionary = _domains.get(domain, {})
		if (
			not held.is_empty()
			and int(item["rev"]) < int(held["rev"])
			and not _has_open_divergence(domain)
		):
			stale += 1
			continue
		_install(domain, int(item["rev"]), item["data"], item["dg"])
		_heal(domain, now)
		applied_fulls += 1
		changed.emit(domain, true)
	return ""


func _on_delta(msg: Dictionary) -> String:
	var domain := StringName(msg["d"])
	if int(msg["e"]) != epoch:
		stale += 1
		return ""
	if not _validators.has(domain):
		unknown_domains += 1
		return ""
	if not _domains.has(domain):
		_ask([domain], int(_now.call()))
		return ""
	var entry: Dictionary = _domains[domain]
	if int(msg["rev"]) <= int(entry["rev"]):
		duplicates += 1
		return ""
	if int(msg["base"]) != int(entry["rev"]):
		return _buffer_delta(entry, msg)
	var result := _apply_delta(domain, msg)
	if result.is_empty():
		_drain(domain)
	return result


## Keeps a delta that is ahead of the held revision until the missing ones arrive.
func _buffer_delta(entry: Dictionary, msg: Dictionary) -> String:
	var pending: Dictionary = entry["pending"]
	if pending.size() >= MAX_BUFFERED:
		return _refuse("too many deltas waiting")
	pending[int(msg["rev"])] = msg
	if int(entry["gap_since"]) < 0:
		entry["gap_since"] = int(_now.call())
	return ""


func _apply_delta(domain: StringName, msg: Dictionary) -> String:
	var entry: Dictionary = _domains[domain]
	var next: Dictionary = (entry["data"] as Dictionary).duplicate(true)
	for key: String in msg["del"]:
		next.erase(key)
	for key: String in msg["set"]:
		next[key] = (msg["set"] as Dictionary)[key]
	var problem := _validate(domain, next)
	if not problem.is_empty():
		return _refuse("%s: %s" % [domain, problem])
	if HllNetCodec.digest(next) != String(msg["dg"]):
		_diverge(domain, "delta_digest")
		_ask([domain], int(_now.call()))
		return ""
	entry["rev"] = int(msg["rev"])
	entry["data"] = next
	entry["dg"] = msg["dg"]
	entry["behind_since"] = -1
	applied_deltas += 1
	_heal(domain, int(_now.call()))
	changed.emit(domain, false)
	return ""


## Applies buffered deltas that now follow the held revision, in order.
func _drain(domain: StringName) -> void:
	var entry: Dictionary = _domains[domain]
	var pending: Dictionary = entry["pending"]
	while true:
		for held_rev: int in pending.keys():
			if held_rev <= int(entry["rev"]):
				pending.erase(held_rev)
		var next_msg: Variant = null
		for held_rev: int in pending:
			if int((pending[held_rev] as Dictionary)["base"]) == int(entry["rev"]):
				next_msg = pending[held_rev]
				break
		if next_msg == null:
			break
		pending.erase(int((next_msg as Dictionary)["rev"]))
		if not _apply_delta(domain, next_msg).is_empty():
			break
	entry["gap_since"] = int(_now.call()) if not pending.is_empty() else -1


func _on_beat(msg: Dictionary) -> String:
	if int(msg["e"]) != epoch:
		stale += 1
		_ask([], int(_now.call()))
		return ""
	var now: int = int(_now.call())
	var wanted: Array[StringName] = []
	for key: String in msg["revs"]:
		var domain := StringName(key)
		if not _validators.has(domain):
			continue
		var host_rev: int = msg["revs"][key]
		var entry: Dictionary = _domains.get(domain, {})
		if entry.is_empty():
			wanted.append(domain)
			continue
		var local_rev: int = entry["rev"]
		if local_rev < host_rev:
			if int(entry["behind_since"]) < 0:
				entry["behind_since"] = now
			continue
		entry["behind_since"] = -1
		if local_rev > host_rev:
			_diverge(domain, "ahead_of_host")
			wanted.append(domain)
		elif String(entry["dg"]) != String((msg["dgs"] as Dictionary).get(key, "")):
			_diverge(domain, "state_mismatch")
			wanted.append(domain)
	if not wanted.is_empty():
		_ask(wanted, now)
	return ""


func _install(domain: StringName, rev_in: int, data_in: Dictionary, dg: String) -> void:
	_domains[domain] = {
		"rev": rev_in,
		"data": data_in.duplicate(true),
		"dg": dg,
		"pending": {},
		"gap_since": -1,
		"behind_since": -1,
	}


func _note_gap(domain: StringName) -> void:
	_ask([domain], int(_now.call()))


func _validate(domain: StringName, data_in: Dictionary) -> String:
	if not _validators.has(domain):
		return "unknown domain"
	var validator: Callable = _validators[domain]
	if not validator.is_valid():
		return "no validator"
	return String(validator.call(data_in))


func _diverge(domain: StringName, kind: String) -> void:
	var entry: Dictionary = _domains.get(domain, {})
	(
		divergence_log
		. append(
			{
				"domain": String(domain),
				"kind": kind,
				"at": int(_now.call()),
				"local_rev": int(entry.get("rev", 0)),
				"recovered_at": -1,
			}
		)
	)
	if divergence_log.size() > MAX_LOG:
		divergence_log.pop_front()
	diverged.emit(domain, kind)


func _has_open_divergence(domain: StringName) -> bool:
	for record in divergence_log:
		if record["domain"] == String(domain) and int(record["recovered_at"]) < 0:
			return true
	return false


## A full copy arrived for `domain`: close the divergences that were waiting for it.
func _heal(domain: StringName, now: int) -> void:
	for record in divergence_log:
		if record["domain"] == String(domain) and int(record["recovered_at"]) < 0:
			record["recovered_at"] = now


## Asks the host for full copies. An empty list asks for everything. A request is not
## repeated before `RESYNC_RETRY_MSEC`, so a slow host is not flooded.
func _ask(domains: Array, now: int) -> void:
	var names: Array[String] = []
	for domain: StringName in domains:
		if now - int(_asked.get(domain, -1000000)) < RESYNC_RETRY_MSEC:
			continue
		_asked[domain] = now
		names.append(String(domain))
	if domains.is_empty():
		if now - int(_asked.get(&"*", -1000000)) < RESYNC_RETRY_MSEC:
			return
		_asked[&"*"] = now
	elif names.is_empty():
		return
	resyncs_requested += 1
	_send_to_host.call({"k": "resync", "e": epoch, "domains": names})


func _refuse(reason: String) -> String:
	refused_count += 1
	refused.emit(reason)
	return reason


static func _earliest(a: int, b: int) -> int:
	if a < 0:
		return b
	if b < 0:
		return a
	return mini(a, b)
