class_name HllRateLimiter
extends RefCounted
## Token bucket per key (a peer id). It reads no clock: the caller passes `now_msec`, so
## tests drive it with an HllFakeClock and the host with its own clock.
##
## Each key starts with `capacity` tokens and earns `refill_per_sec` more every second up
## to `capacity`. `allow` spends one (or `cost`) and says whether the request may go on.
## Refused requests are counted, so the host can drop a peer that keeps flooding.

var capacity: float
var refill_per_sec: float

## key -> {"tokens": float, "at": int, "refused": int}
var _buckets: Dictionary = {}


func _init(p_capacity: float = 30.0, p_refill_per_sec: float = 15.0) -> void:
	capacity = maxf(p_capacity, 1.0)
	refill_per_sec = maxf(p_refill_per_sec, 0.0)


## Spends `cost` tokens for `key` at `now_msec`. Returns false (and counts a refusal)
## when the bucket is too low. A clock that moves backwards earns nothing.
func allow(key: int, now_msec: int, cost: float = 1.0) -> bool:
	var bucket: Dictionary = _buckets.get(key, {})
	if bucket.is_empty():
		bucket = {"tokens": capacity, "at": now_msec, "refused": 0}
		_buckets[key] = bucket
	var elapsed_sec: float = maxf(float(now_msec - int(bucket["at"])), 0.0) / 1000.0
	bucket["tokens"] = minf(capacity, float(bucket["tokens"]) + elapsed_sec * refill_per_sec)
	bucket["at"] = maxi(int(bucket["at"]), now_msec)
	if float(bucket["tokens"]) < cost:
		bucket["refused"] = int(bucket["refused"]) + 1
		return false
	bucket["tokens"] = float(bucket["tokens"]) - cost
	return true


## How many requests of `key` were refused since it was last forgotten or calmed.
func refused(key: int) -> int:
	return int((_buckets.get(key, {}) as Dictionary).get("refused", 0))


## Sets the refusal count back to 0, for a peer that has been warned.
func calm(key: int) -> void:
	if _buckets.has(key):
		(_buckets[key] as Dictionary)["refused"] = 0


func forget(key: int) -> void:
	_buckets.erase(key)


func clear() -> void:
	_buckets.clear()
