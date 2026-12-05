class_name HllReplicaHost
extends RefCounted
## Host side of state replication. The host owns a set of named domains (a domain is a
## dictionary with text keys: the flags, the journal, the phase, the items, the battle).
## Each domain has a revision number. When a domain changes, the host sends a delta
## (the keys set and the keys removed, the revision it builds on, and the digest of the
## result). Every `BEAT_INTERVAL_MSEC` it also sends the revision and digest of every
## domain, so a client that lost, reordered or damaged a message notices and asks for a
## full copy. See HllReplicaClient for the other half.
##
## The class knows nothing about sockets. `send` is `func(peer_id: int, message:
## Dictionary) -> void`, where peer id 0 means every connected peer. Tests wire it to an
## HllFakeTransport; HllNet wires it to an RPC.

const BEAT_INTERVAL_MSEC: int = 1000
## A delta larger than this share of the domain is sent as a full copy.
const DELTA_LIMIT_SHARE: float = 0.5

var epoch: int = 0
var deltas_sent: int = 0
var fulls_sent: int = 0
var beats_sent: int = 0
var resyncs_served: int = 0
var resyncs_refused: int = 0

var _send: Callable
var _now: Callable
## name -> {"provider": Callable, "rev": int, "data": Dictionary, "dg": String}
var _domains: Dictionary = {}
var _last_beat: int = 0


func _init(p_epoch: int, send: Callable, now_msec: Callable) -> void:
	epoch = p_epoch
	_send = send
	_now = now_msec
	_last_beat = int(_now.call())


## Declares a domain. `provider` is `func() -> Dictionary`. The first refresh publishes
## revision 1; before then the domain is revision 0 and empty.
func add_domain(domain: StringName, provider: Callable) -> String:
	if not (
		HllSchema
		. validate(String(domain), {"type": "string", "pattern": HllNetCodec.NAME_PATTERN})
		. is_empty()
	):
		return "domain name is not lower snake case"
	if _domains.has(domain):
		return "domain already declared"
	if _domains.size() >= HllNetCodec.MAX_DOMAINS:
		return "too many domains"
	_domains[domain] = {"provider": provider, "rev": 0, "data": {}, "dg": HllNetCodec.digest({})}
	return ""


func remove_domain(domain: StringName) -> void:
	_domains.erase(domain)


func has_domain(domain: StringName) -> bool:
	return _domains.has(domain)


func domain_names() -> Array[StringName]:
	var out: Array[StringName] = []
	for domain: StringName in _domains:
		out.append(domain)
	return out


func rev(domain: StringName) -> int:
	return int((_domains.get(domain, {}) as Dictionary).get("rev", 0))


func digest_of(domain: StringName) -> String:
	return String((_domains.get(domain, {}) as Dictionary).get("dg", ""))


## The data last published for a domain (a copy).
func data_of(domain: StringName) -> Dictionary:
	return ((_domains.get(domain, {}) as Dictionary).get("data", {}) as Dictionary).duplicate(true)


## Reads every domain (or only `only`), and sends a delta for each one that changed.
## Returns how many changed.
func refresh(only: Array = []) -> int:
	var changed: int = 0
	for domain: StringName in _domains:
		if not only.is_empty() and not only.has(domain):
			continue
		if _publish(domain):
			changed += 1
	return changed


## Sends one peer a full copy of everything. Used when it joins or rejoins.
func sync_peer(peer_id: int) -> void:
	refresh()
	_send_full(peer_id, domain_names(), true)


## Handles a request that arrived from a client. The message is untrusted.
func handle(peer_id: int, message: Variant) -> String:
	var problem := HllSchema.validate(message, HllNetCodec.replica_message_spec()["resync"])
	if not problem.is_empty() or String((message as Dictionary)["k"]) != "resync":
		resyncs_refused += 1
		return "malformed resync request"
	var wanted: Array[StringName] = []
	for raw: Variant in (message as Dictionary)["domains"]:
		if _domains.has(StringName(raw)):
			wanted.append(StringName(raw))
	var everything: bool = (message as Dictionary)["domains"].is_empty()
	if everything:
		wanted = domain_names()
	if wanted.is_empty():
		resyncs_refused += 1
		return "no such domain"
	refresh()
	resyncs_served += 1
	_send_full(peer_id, wanted, everything)
	return ""


## Call often (every frame is fine). Sends the beat when it is due.
func tick() -> void:
	var now: int = int(_now.call())
	if now - _last_beat < BEAT_INTERVAL_MSEC:
		return
	_last_beat = now
	refresh()
	beat()


## Sends the revision and digest of every domain to every peer.
func beat() -> void:
	var revs: Dictionary = {}
	var dgs: Dictionary = {}
	for domain: StringName in _domains:
		revs[String(domain)] = int(_domains[domain]["rev"])
		dgs[String(domain)] = String(_domains[domain]["dg"])
	beats_sent += 1
	_send.call(0, {"k": "beat", "e": epoch, "revs": revs, "dgs": dgs})


# ---------------------------------------------------------------- internals


func _publish(domain: StringName) -> bool:
	var entry: Dictionary = _domains[domain]
	var provider: Callable = entry["provider"]
	if not provider.is_valid():
		return false
	var fresh: Dictionary = HllNetCodec.plain(provider.call())
	var old: Dictionary = entry["data"]
	var set_keys: Dictionary = {}
	var removed: Array[String] = []
	for key: String in fresh:
		if not old.has(key) or old[key] != fresh[key]:
			set_keys[key] = fresh[key]
	for key: String in old:
		if not fresh.has(key):
			removed.append(key)
	if set_keys.is_empty() and removed.is_empty() and int(entry["rev"]) > 0:
		return false
	var base: int = int(entry["rev"])
	entry["rev"] = base + 1
	entry["data"] = fresh
	entry["dg"] = HllNetCodec.digest(fresh)
	var changes: int = set_keys.size() + removed.size()
	if base == 0 or float(changes) > float(maxi(fresh.size(), 1)) * DELTA_LIMIT_SHARE:
		_send_full(0, [domain], false)
		return true
	deltas_sent += 1
	(
		_send
		. call(
			0,
			{
				"k": "delta",
				"e": epoch,
				"d": String(domain),
				"base": base,
				"rev": base + 1,
				"set": set_keys,
				"del": removed,
				"dg": entry["dg"],
			}
		)
	)
	return true


func _send_full(peer_id: int, names: Array[StringName], all: bool) -> void:
	var out: Dictionary = {}
	for domain: StringName in names:
		var entry: Dictionary = _domains[domain]
		out[String(domain)] = {
			"rev": int(entry["rev"]),
			"data": (entry["data"] as Dictionary).duplicate(true),
			"dg": entry["dg"]
		}
	fulls_sent += 1
	_send.call(peer_id, {"k": "full", "e": epoch, "all": all, "domains": out})
