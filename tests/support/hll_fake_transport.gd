class_name HllFakeTransport
extends RefCounted
## In-memory message transport for tests, driven by an HllFakeClock and an HllTestRng.
## Each link can add delay and jitter, drop, duplicate and reorder messages. With the same
## seed and the same sends, delivery is identical on every run.
##
## Messages are deep-copied when sent and again for each delivery, so a receiver that edits
## its copy cannot change what another delivery sees.
##
## Usage:
##   var wire := HllFakeTransport.new(clock, rng)
##   wire.register(1, func(from: int, msg: Variant) -> void: ...)
##   wire.set_default_link(HllFakeTransport.Link.lossy(0.2))
##   wire.send(2, 1, {"kind": "ping"})
##   clock.advance(100)


## Behaviour of one direction between two endpoints.
class Link:
	extends RefCounted
	## Base one-way latency.
	var delay_msec: int = 0
	## Extra latency drawn uniformly from 0..jitter_msec for every delivery.
	var jitter_msec: int = 0
	var drop_rate: float = 0.0
	## Chance that a delivered message is delivered a second time.
	var duplicate_rate: float = 0.0
	## Chance that a message is held back by 1..reorder_extra_msec, so later ones overtake it.
	var reorder_rate: float = 0.0
	var reorder_extra_msec: int = 50

	static func perfect() -> Link:
		return Link.new()

	static func delayed(delay: int, jitter: int = 0) -> Link:
		var link := Link.new()
		link.delay_msec = delay
		link.jitter_msec = jitter
		return link

	static func lossy(drop: float) -> Link:
		var link := Link.new()
		link.drop_rate = drop
		return link

	## Everything at once, for soak tests.
	static func hostile(delay: int = 20) -> Link:
		var link := Link.new()
		link.delay_msec = delay
		link.jitter_msec = delay
		link.drop_rate = 0.15
		link.duplicate_rate = 0.15
		link.reorder_rate = 0.3
		return link


var sent_count: int = 0
var dropped_count: int = 0
var duplicated_count: int = 0
var delivered_count: int = 0
## Every delivery in order: {"from": int, "to": int, "at": int, "message": Variant}
var delivery_log: Array[Dictionary] = []

var _clock: HllFakeClock
var _rng: HllTestRng
var _receivers: Dictionary = {}
var _default_link: Link = Link.perfect()
## "from>to" -> Link
var _links: Dictionary = {}
## "from>to" -> number of upcoming sends to drop regardless of the link
var _forced_drops: Dictionary = {}
var _blocked: Dictionary = {}


func _init(clock: HllFakeClock, rng: HllTestRng) -> void:
	_clock = clock
	_rng = rng


## `receiver` is `func(from: int, message: Variant) -> void`.
func register(endpoint: int, receiver: Callable) -> void:
	_receivers[endpoint] = receiver


func unregister(endpoint: int) -> void:
	_receivers.erase(endpoint)


func set_default_link(link: Link) -> void:
	_default_link = link


## Applies to messages from `from` to `to` only. Set the reverse direction separately.
func set_link(from: int, to: int, link: Link) -> void:
	_links[_key(from, to)] = link


## Drop the next `count` messages from `from` to `to`, whatever the link says.
func drop_next(from: int, to: int, count: int = 1) -> void:
	_forced_drops[_key(from, to)] = int(_forced_drops.get(_key(from, to), 0)) + count


## Cut or restore both directions between two endpoints.
func set_partitioned(a: int, b: int, partitioned: bool) -> void:
	if partitioned:
		_blocked[_key(a, b)] = true
		_blocked[_key(b, a)] = true
	else:
		_blocked.erase(_key(a, b))
		_blocked.erase(_key(b, a))


## Queue a message. Returns how many deliveries were scheduled: 0 dropped, 1 normal, 2 duplicated.
func send(from: int, to: int, message: Variant) -> int:
	sent_count += 1
	var key: String = _key(from, to)
	if _blocked.has(key) or _take_forced_drop(key):
		dropped_count += 1
		return 0
	var link: Link = _links.get(key, _default_link)
	if _rng.chance(link.drop_rate):
		dropped_count += 1
		return 0
	var scheduled: int = 1
	_schedule(from, to, message, link)
	if _rng.chance(link.duplicate_rate):
		duplicated_count += 1
		scheduled += 1
		_schedule(from, to, message, link)
	return scheduled


## Deliveries still waiting for the clock.
func in_flight() -> int:
	return _clock.pending_count()


func _schedule(from: int, to: int, message: Variant, link: Link) -> void:
	var delay: int = link.delay_msec
	if link.jitter_msec > 0:
		delay += _rng.int_in(0, link.jitter_msec)
	if link.reorder_rate > 0.0 and _rng.chance(link.reorder_rate):
		delay += _rng.int_in(1, maxi(link.reorder_extra_msec, 1))
	var copy: Variant = _copy(message)
	_clock.schedule(delay, _deliver.bind(from, to, copy))


func _deliver(from: int, to: int, message: Variant) -> void:
	if not _receivers.has(to):
		return
	var receiver: Callable = _receivers[to]
	if not receiver.is_valid():
		return
	delivered_count += 1
	var handed: Variant = _copy(message)
	delivery_log.append({"from": from, "to": to, "at": _clock.now_msec, "message": handed})
	receiver.call(from, _copy(message))


func _take_forced_drop(key: String) -> bool:
	var remaining: int = int(_forced_drops.get(key, 0))
	if remaining <= 0:
		return false
	_forced_drops[key] = remaining - 1
	return true


func _key(from: int, to: int) -> String:
	return "%d>%d" % [from, to]


func _copy(message: Variant) -> Variant:
	if message is Dictionary or message is Array:
		return message.duplicate(true)
	return message
