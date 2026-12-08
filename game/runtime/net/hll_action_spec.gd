class_name HllActionSpec
extends RefCounted
## What the host demands of one kind of client request before it runs the handler.
## The checks run in this order, and the first failure refuses the request:
##
## 1. `schema` (an HllSchema spec for the payload; default is plain data of bounded size)
## 2. the host-only flag
## 3. `require_running` and `phases` (the session phase when the request arrives)
## 4. `owner_field` and `owner_check` (the sender may only act for what it owns)
## 5. `min_interval_msec` between accepted requests of this kind from one player
##
## A handler runs only after all of them pass, and only once per request id.

## HllSchema spec of the payload.
var schema: Dictionary = HllNetCodec.PLAIN_PAYLOAD
## The host alone may send this (a client request is refused).
var host_only: bool = false
## Refuse unless the session phase machine is running.
var require_running: bool = false
## Phases the request is allowed in. Empty means any phase.
var phases: Array[int] = []
## Payload field that names the thing acted for (a seat, an actor). Empty means none.
var owner_field: String = ""
## `func(player_id: int, value: Variant) -> bool`: true when the player owns `value`.
var owner_check: Callable = Callable()
## Smallest gap between two accepted requests of this kind from one player.
var min_interval_msec: int = 0


static func plain() -> HllActionSpec:
	return HllActionSpec.new()


## A spec with a payload schema, so a handler sees only data of the shape it expects.
static func with_schema(payload_schema: Dictionary) -> HllActionSpec:
	var spec := HllActionSpec.new()
	spec.schema = payload_schema
	return spec


## Returns "" when `payload` passes the schema, or the first problem.
func check_payload(payload: Variant) -> String:
	if not HllNetCodec.fits(payload):
		return "payload too large"
	return HllSchema.validate(payload, schema)
