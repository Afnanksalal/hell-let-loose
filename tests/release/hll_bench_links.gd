class_name HllBenchLinks
extends RefCounted
## Replays what the host published during a co-op night through the production replica
## classes (HllReplicaHost and HllReplicaClient) over the fake transport, once for each
## named network condition in HllPerfTargets. It measures what loopback cannot: how long
## three clients take to hold the host's state when messages are late, lost, duplicated and
## reordered, and what the repair traffic costs. Message size is the encoded size of the
## message (`var_to_bytes`), which is what an RPC argument costs before ENet framing.

const HOST: int = 1
const STEP_MSEC: int = 10
const SETTLE_LIMIT_MSEC: int = 30000
const SEED: int = 20260606

var _clock: HllFakeClock
var _wire: HllFakeTransport
var _host: HllReplicaHost
var _clients: Array[HllReplicaClient] = []
var _bytes_to_clients: int = 0
var _bytes_to_host: int = 0
var _live: Dictionary = {}


## One entry per profile: {converged, converge_msec (the slowest a client was to hold any
## published change), update_ms, bytes_to_clients, bytes_to_host, resyncs, divergences,
## dropped, duplicated, messages}.
func run(trace: Array[Dictionary], clients: int) -> Dictionary:
	var out: Dictionary = {}
	for profile in HllPerfTargets.LINKS:
		out[String(profile["name"])] = _replay(trace, clients, profile)
	return out


func _replay(trace: Array[Dictionary], client_count: int, profile: Dictionary) -> Dictionary:
	_build(trace, client_count, profile)
	var index := 0
	var end_of_trace: int = int(trace[trace.size() - 1]["t"]) if not trace.is_empty() else 0
	var pending: Array[Dictionary] = []
	var latencies: Array[float] = []
	var limit := end_of_trace + SETTLE_LIMIT_MSEC
	while _clock.now_msec <= limit and (_clock.now_msec <= end_of_trace or not pending.is_empty()):
		while index < trace.size() and int(trace[index]["t"]) <= _clock.now_msec:
			var domain := StringName(trace[index]["domain"])
			_live[domain] = trace[index]["data"]
			index += 1
			_host.refresh()
			pending.append(
				{"domain": domain, "rev": _host.rev(domain), "at": _clock.now_msec, "seen": {}}
			)
		_step()
		pending = _settle(pending, latencies)
	var resyncs := 0
	var divergences := 0
	for client in _clients:
		resyncs += client.resyncs_requested
		divergences += client.divergence_log.size()
	var summary := HllBenchReport.summarize(latencies)
	var result := {
		"converged": pending.is_empty() and _all_in_sync(),
		"converge_msec": roundi(summary["max"]),
		"update_ms": summary,
		"updates": trace.size(),
		"bytes_to_clients": _bytes_to_clients,
		"bytes_to_host": _bytes_to_host,
		"resyncs": resyncs,
		"divergences": divergences,
		"messages": _wire.sent_count,
		"dropped": _wire.dropped_count,
		"duplicated": _wire.duplicated_count,
	}
	_teardown()
	return result


## The host, the clients and the wire hold lambdas that capture this object, and this object
## holds them: a cycle reference counting never frees. Let go of them once a profile is done.
func _teardown() -> void:
	_host = null
	_clients = []
	_wire = null
	_clock = null
	_live = {}


## Records, for each published change, how long each client took to hold that revision
## or a later one; returns the changes some client still lacks.
func _settle(pending: Array[Dictionary], latencies: Array[float]) -> Array[Dictionary]:
	var left: Array[Dictionary] = []
	for change in pending:
		var seen: Dictionary = change["seen"]
		for i in _clients.size():
			if not seen.has(i) and _clients[i].rev(change["domain"]) >= int(change["rev"]):
				seen[i] = true
				latencies.append(float(_clock.now_msec - int(change["at"])))
		if seen.size() < _clients.size():
			left.append(change)
	return left


func _build(trace: Array[Dictionary], client_count: int, profile: Dictionary) -> void:
	_clock = HllFakeClock.new()
	_wire = HllFakeTransport.new(_clock, HllTestRng.new(SEED))
	var link := HllFakeTransport.Link.new()
	link.delay_msec = int(profile["delay_msec"])
	link.jitter_msec = int(profile["jitter_msec"])
	link.drop_rate = float(profile["drop"])
	link.duplicate_rate = float(profile["duplicate"])
	link.reorder_rate = float(profile["reorder"])
	_wire.set_default_link(link)
	_bytes_to_clients = 0
	_bytes_to_host = 0
	_live = {}
	_clients = []
	var now := func() -> int: return _clock.now_msec
	_host = HllReplicaHost.new(77, _send_from_host, now)
	var names: Dictionary = {}
	for entry in trace:
		names[StringName(entry["domain"])] = true
	for domain: StringName in names:
		_host.add_domain(domain, func() -> Dictionary: return _live.get(domain, {}))
	_wire.register(HOST, func(from: int, message: Variant) -> void: _host.handle(from, message))
	for i in client_count:
		var peer := 2 + i
		var client := HllReplicaClient.new(
			func(message: Dictionary) -> void: _send_from_client(peer, message), now
		)
		for domain: StringName in names:
			client.declare(domain, func(_data: Dictionary) -> String: return "")
		_wire.register(peer, func(_from: int, message: Variant) -> void: client.receive(message))
		_clients.append(client)
		_host.sync_peer(peer)


func _send_from_host(peer_id: int, message: Dictionary) -> void:
	var targets: Array[int] = []
	if peer_id == 0:
		for i in _clients.size():
			targets.append(2 + i)
	else:
		targets.append(peer_id)
	for peer in targets:
		_bytes_to_clients += var_to_bytes(message).size()
		_wire.send(HOST, peer, message)


func _send_from_client(peer: int, message: Dictionary) -> void:
	_bytes_to_host += var_to_bytes(message).size()
	_wire.send(peer, HOST, message)


func _step() -> void:
	_clock.advance(STEP_MSEC)
	_host.tick()
	for client in _clients:
		client.tick()


func _all_in_sync() -> bool:
	for domain in _host.domain_names():
		for client in _clients:
			if client.digest_of(domain) != _host.digest_of(domain):
				return false
	return true
