class_name HllSocialEvents
extends RefCounted
## What the host observed, in the shape every social system reads (D160). It is the same shape
## the memory book takes: {"type", "event_id", ...fields}. Events come only from the host's
## own observation of the game, never from a client request.
##
## `Log` remembers which event ids were already counted, so a retry, a replay or a duplicate
## message counts once. An id older than the window is dropped, so the log stays small.

const EVENT_ID_PATTERN: String = "^[a-z0-9][a-z0-9_]{0,95}$"
const MAX_FIELDS: int = 12
const MAX_FIELD_LENGTH: int = 64
const MAX_LOG: int = 512


## "" when the event has a known type, a valid id and plain small fields; otherwise why not.
static func problem_with(event: Variant) -> String:
	if not event is Dictionary:
		return "an event is a dictionary"
	var body: Dictionary = event
	var type: Variant = body.get("type")
	if not type is String or not HllSocialData.event_types().has(StringName(type as String)):
		return "unknown event type"
	var event_id: Variant = body.get("event_id")
	if (
		not event_id is String
		or RegEx.create_from_string(EVENT_ID_PATTERN).search(event_id as String) == null
	):
		return "bad event id"
	if body.size() > MAX_FIELDS:
		return "too many fields"
	for key: Variant in body:
		var value: Variant = body[key]
		if not key is String or not (value is String or value is int or value is bool):
			return "fields must be text, whole numbers or flags"
		if str(value).length() > MAX_FIELD_LENGTH:
			return "a field is too long"
	return ""


## True when every field of `match` is present in the event with the same value.
static func matches(event: Dictionary, wanted: Dictionary) -> bool:
	for field: Variant in wanted:
		if str(event.get(field, "")) != str(wanted[field]):
			return false
	return true


## Fills {fields} of a template from the event, lower-cased. "" when a field is missing or
## the result is not a safe key.
static func key_for(template: String, event: Dictionary) -> String:
	var text := template
	for name: String in HllSocialData.placeholders(template):
		if not event.has(name):
			return ""
		text = text.replace("{%s}" % name, str(event[name]).to_lower())
	if RegEx.create_from_string("^[a-z0-9_]{1,64}$").search(text) == null:
		return ""
	return text


## The ids of events already counted, with the day each was counted.
class Log:
	extends RefCounted
	var ids: Dictionary = {}

	func has(event_id: String) -> bool:
		return ids.has(event_id)

	func full() -> bool:
		return ids.size() >= HllSocialEvents.MAX_LOG

	## The refusal for an action under this event id on this day, or null: a bad day or id,
	## an id already counted (marked `duplicate`), or a log with no room left.
	func refusal(event_id: String, day: int) -> HllSocialResult:
		var invalid := HllSocialResult.Status.INVALID
		if day < 0 or day > HllSaveCodec.MAX_DAY:
			return HllSocialResult.refuse(invalid, "bad day")
		if RegEx.create_from_string(HllSocialEvents.EVENT_ID_PATTERN).search(event_id) == null:
			return HllSocialResult.refuse(invalid, "bad event id")
		if has(event_id):
			var again := HllSocialResult.refuse(HllSocialResult.Status.DUPLICATE, "already counted")
			again.duplicate = true
			return again
		if full():
			return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "too many events today")
		return null

	func add(event_id: String, day: int) -> void:
		ids[event_id] = day

	func prune(day: int, window: int) -> void:
		for event_id: String in ids.keys():
			if day - int(ids[event_id]) > window:
				ids.erase(event_id)

	func to_dict() -> Dictionary:
		return ids.duplicate()

	func load_dict(raw: Dictionary) -> void:
		ids.clear()
		for event_id: Variant in raw:
			ids[String(event_id)] = int(raw[event_id])

	static func schema() -> Dictionary:
		return {
			"type": "dict",
			"max": HllSocialEvents.MAX_LOG,
			"key_max": 96,
			"values": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
		}
