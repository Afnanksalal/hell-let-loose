class_name HllTrust
extends RefCounted
## Trust between two characters, one number from 0 to 100 per relationship (D162). The
## relationship type comes from the two roles (baby, parent, dog, neighbour), and the data
## says which causes change it, how fast an idle bond fades and which content opens or closes
## at which level.
##
## Every change has a cause and a day, and the last few are kept as readable reasons. A cause
## has a daily cap per relationship, so repeating one act cannot farm trust. An event id is
## counted once. An idle relationship drifts toward its resting value after a grace period:
## a bond that once was strong never falls below a share of its peak, and a grudge slowly
## heals. A gate opens at its threshold and closes only a margin past it, so content does not
## flicker as trust wobbles.
##
## The host owns the only writable copy. Every refusal leaves the state unchanged.

const SAVE_VERSION: int = 1
const MAX_VALUE: int = 100
const DRIFT_DECAY: String = "drift_decay"
const DRIFT_HEAL: String = "drift_heal"
const MAX_DELTA_OVERRIDE: int = 30

var data: HllSocialData
## "a|b" (ids sorted) -> {type, a, b, value, peak, last_change_day, cap_day, caps, reasons, open}
var relations: Dictionary = {}

var _log: HllSocialEvents.Log = HllSocialEvents.Log.new()


func _init(p_data: HllSocialData) -> void:
	data = p_data


## The key of a relationship, with the ids in sorted order. "" for ids that cannot be related.
static func key_of(a: StringName, b: StringName) -> String:
	if a == b or not _is_id(a) or not _is_id(b):
		return ""
	return "%s|%s" % ([a, b] if String(a) < String(b) else [b, a])


## The relationship type two roles make, or an empty name when they make none.
func type_for(role_a: StringName, role_b: StringName) -> StringName:
	var roles: Array[String] = [String(role_a), String(role_b)]
	roles.sort()
	var pairs: Dictionary = data.trust["pairs"]
	for type_id: String in pairs:
		var wanted: Array = pairs[type_id]
		if wanted[0] == roles[0] and wanted[1] == roles[1]:
			return StringName(type_id)
	return &""


## Starts a relationship at its type's starting trust. Repeating it changes nothing.
func ensure(
	a: StringName, role_a: StringName, b: StringName, role_b: StringName, day: int
) -> HllSocialResult:
	var key := key_of(a, b)
	var type := type_for(role_a, role_b)
	var refusal := _ensure_refusal(key, type, day)
	if refusal != null:
		return refusal
	if relations.has(key):
		return HllSocialResult.success({"key": key, "created": false})
	var entry: Dictionary = (data.trust["types"] as Dictionary)[String(type)]
	var first := String(a) if String(a) < String(b) else String(b)
	var second := String(b) if first == String(a) else String(a)
	var value := int(entry["start"])
	relations[key] = {
		"type": String(type),
		"a": first,
		"b": second,
		"value": value,
		"peak": value,
		"last_change_day": day,
		"cap_day": day,
		"caps": {},
		"reasons": [],
		"open": _gates_open_at(entry, value, []),
	}
	return HllSocialResult.success({"key": key, "created": true})


func _ensure_refusal(key: String, type: StringName, day: int) -> HllSocialResult:
	if key.is_empty():
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad characters")
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad day")
	if type == &"":
		return HllSocialResult.refuse(HllSocialResult.Status.NOT_ALLOWED, "these two do not bond")
	if relations.has(key) and (relations[key] as Dictionary)["type"] != String(type):
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "roles changed")
	if not relations.has(key) and relations.size() >= int(data.trust["max_relations"]):
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "too many relationships")
	return null


func has_relation(a: StringName, b: StringName) -> bool:
	return relations.has(key_of(a, b))


func value_of(a: StringName, b: StringName) -> int:
	return int((relations.get(key_of(a, b), {}) as Dictionary).get("value", 0))


func type_of(a: StringName, b: StringName) -> StringName:
	return StringName((relations.get(key_of(a, b), {}) as Dictionary).get("type", ""))


## Applies one cause. `delta_override` replaces the cause's size (same sign, at most 30); the
## host uses it for a keepsake that gives a different amount. The result's data holds
## `delta` (what really changed, after the daily cap), `value`, `tier`, and the gates that
## `opened` or `closed`.
func apply(
	a: StringName,
	b: StringName,
	cause: StringName,
	event_id: String,
	day: int,
	delta_override: int = 0
) -> HllSocialResult:
	var refusal := _apply_refusal(a, b, cause, event_id, day, delta_override)
	if refusal != null:
		return refusal
	var key := key_of(a, b)
	var record: Dictionary = relations[key]
	var spec: Dictionary = (data.trust["causes"] as Dictionary)[String(cause)]
	var wanted := delta_override if delta_override != 0 else int(spec["delta"])
	_roll_caps(record, day)
	var caps: Dictionary = record["caps"]
	var used := int(caps.get(String(cause), 0))
	var room := int(spec["daily_cap"]) - used
	if room <= 0:
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "enough of that for today")
	var before := int(record["value"])
	var applied := signi(wanted) * mini(absi(wanted), room)
	var after := clampi(before + applied, 0, MAX_VALUE)
	var real := after - before
	_log.add(event_id, day)
	caps[String(cause)] = used + absi(applied)
	record["value"] = after
	record["peak"] = maxi(int(record["peak"]), after)
	record["last_change_day"] = day
	if real != 0:
		_add_reason(record, day, String(cause), real)
	var changes := _update_gates(record)
	var out := {
		"key": key,
		"delta": real,
		"value": after,
		"tier": String(tier_of(a, b)["id"]),
		"opened": changes["opened"],
		"closed": changes["closed"],
	}
	return HllSocialResult.success(out)


## The tier a relationship is in: {id, min, text}.
func tier_of(a: StringName, b: StringName) -> Dictionary:
	var record: Dictionary = relations.get(key_of(a, b), {})
	if record.is_empty():
		return {}
	var tiers: Array = ((data.trust["types"] as Dictionary)[record["type"]] as Dictionary)["tiers"]
	var found: Dictionary = tiers[0]
	for tier: Dictionary in tiers:
		if int(record["value"]) >= int(tier["min"]):
			found = tier
	return found.duplicate()


func is_open(a: StringName, b: StringName, gate: StringName) -> bool:
	var record: Dictionary = relations.get(key_of(a, b), {})
	return not record.is_empty() and (record["open"] as Array).has(String(gate))


func open_gates(a: StringName, b: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for gate: Variant in (relations.get(key_of(a, b), {}) as Dictionary).get("open", []):
		out.append(StringName(gate as String))
	return out


## Why a gate is open or closed, in words the player can read.
func why(a: StringName, b: StringName, gate_id: StringName) -> String:
	var record: Dictionary = relations.get(key_of(a, b), {})
	var gate := _gate(record, gate_id)
	if gate.is_empty():
		return ""
	var name := data.text("social.gate.%s.name" % gate_id)
	if is_open(a, b, gate_id):
		return data.fill(
			"social.trust.phrase.gate_open",
			{"gate": name, "text": data.text("social.gate.%s.open" % gate_id)}
		)
	return (
		data
		. fill(
			"social.trust.phrase.gate_closed",
			{
				"gate": name,
				"text": data.text("social.gate.%s.closed" % gate_id),
				"need": _need_text(gate, int(record["value"])),
			}
		)
	)


## The readable story of a relationship: its tier, then why each gate is open or closed, then
## the latest reasons for changes (newest first).
func explain(a: StringName, b: StringName) -> Array[String]:
	var record: Dictionary = relations.get(key_of(a, b), {})
	var out: Array[String] = []
	if record.is_empty():
		return out
	var type: String = record["type"]
	(
		out
		. append(
			(
				data
				. fill(
					"social.trust.phrase.tier_line",
					{
						"a": record["a"],
						"b": record["b"],
						"tier": data.text("social.trust.%s.tier.%s" % [type, tier_of(a, b)["id"]]),
					}
				)
			)
		)
	)
	for gate: Dictionary in ((data.trust["types"] as Dictionary)[type] as Dictionary)["gates"]:
		out.append(why(a, b, StringName(gate["id"] as String)))
	var reasons: Array = record["reasons"]
	for i in range(reasons.size() - 1, -1, -1):
		out.append(_reason_line(record, reasons[i]))
	return out


## One day passes: idle relationships drift. Returns what happened per gate as
## [{key, gate, opened}] so the host can react.
func end_day(day: int) -> Array[Dictionary]:
	var changes: Array[Dictionary] = []
	for key: String in relations:
		var record: Dictionary = relations[key]
		var entry: Dictionary = (data.trust["types"] as Dictionary)[record["type"]]
		var before := int(record["value"])
		var after := _drifted(record, entry, day)
		if after == before:
			continue
		record["value"] = after
		_add_reason(record, day, DRIFT_DECAY if after < before else DRIFT_HEAL, after - before)
		var gates := _update_gates(record)
		for gate: String in gates["opened"]:
			changes.append({"key": key, "gate": gate, "opened": true})
		for gate: String in gates["closed"]:
			changes.append({"key": key, "gate": gate, "opened": false})
	_log.prune(day, int(data.trust["event_window_days"]))
	return changes


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"relations": relations.duplicate(true),
		"processed": _log.to_dict(),
	}


## Builds the state from a dictionary that passed `problem_with`.
static func from_dict(raw: Dictionary, p_data: HllSocialData) -> HllTrust:
	var trust := HllTrust.new(p_data)
	trust.relations = (raw["relations"] as Dictionary).duplicate(true)
	trust._log.load_dict(raw["processed"] as Dictionary)
	return trust


## "" or the first problem of a saved section, checked against the data.
static func problem_with(raw: Dictionary, p_data: HllSocialData) -> String:
	var shape := HllSchema.validate(raw, schema())
	if not shape.is_empty():
		return shape
	var types: Dictionary = p_data.trust["types"]
	var causes: Dictionary = p_data.trust["causes"]
	if (raw["relations"] as Dictionary).size() > int(p_data.trust["max_relations"]):
		return "too many relationships"
	for key: String in raw["relations"]:
		var record: Dictionary = raw["relations"][key]
		if not types.has(record["type"]):
			return "relationship %s has an unknown type" % key
		if (
			key != "%s|%s" % [record["a"], record["b"]]
			or String(record["a"]) >= String(record["b"])
		):
			return "relationship %s is not named by its sorted ids" % key
		if int(record["peak"]) < int(record["value"]):
			return "relationship %s: peak is below the value" % key
		var gate_ids := _gate_ids(types[record["type"]] as Dictionary)
		for gate: String in record["open"]:
			if not gate_ids.has(gate):
				return "relationship %s: unknown gate %s" % [key, gate]
		for cause: String in record["caps"] as Dictionary:
			if not causes.has(cause):
				return "relationship %s: unknown cause %s" % [key, cause]
		for reason: Dictionary in record["reasons"]:
			var id: String = reason["cause"]
			if not causes.has(id) and id != DRIFT_DECAY and id != DRIFT_HEAL:
				return "relationship %s: unknown reason %s" % [key, id]
	return ""


static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": HllSocialData.ID_PATTERN}
	var reason := {
		"type": "dict",
		"strict": true,
		"required": ["day", "cause", "delta"],
		"fields":
		{
			"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			"cause": id_text,
			"delta": {"type": "int", "min": -MAX_VALUE, "max": MAX_VALUE},
		},
	}
	var record := {
		"type": "dict",
		"strict": true,
		"required":
		[
			"type",
			"a",
			"b",
			"value",
			"peak",
			"last_change_day",
			"cap_day",
			"caps",
			"reasons",
			"open"
		],
		"fields":
		{
			"type": id_text,
			"a": id_text,
			"b": id_text,
			"value": {"type": "int", "min": 0, "max": MAX_VALUE},
			"peak": {"type": "int", "min": 0, "max": MAX_VALUE},
			"last_change_day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			"cap_day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			"caps":
			{
				"type": "dict",
				"max": 64,
				"key_max": 64,
				"values": {"type": "int", "min": 0, "max": 1000},
			},
			"reasons": {"type": "array", "max": 20, "items": reason},
			"open": {"type": "array", "max": 8, "items": id_text},
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required": ["relations", "processed"],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"relations": {"type": "dict", "max": 256, "key_max": 130, "values": record},
			"processed": HllSocialEvents.Log.schema(),
		},
	}


static func empty_dict() -> Dictionary:
	return {"version": SAVE_VERSION, "relations": {}, "processed": {}}


static func _is_id(id: StringName) -> bool:
	return RegEx.create_from_string(HllSocialData.ID_PATTERN).search(String(id)) != null


static func _gate_ids(entry: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for gate: Dictionary in entry["gates"]:
		out.append(gate["id"])
	return out


func _apply_refusal(
	a: StringName, b: StringName, cause: StringName, event_id: String, day: int, delta_override: int
) -> HllSocialResult:
	var key := key_of(a, b)
	if key.is_empty():
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad characters")
	var refusal := _log.refusal(event_id, day)
	if refusal != null:
		return refusal
	var causes: Dictionary = data.trust["causes"]
	if not relations.has(key) or not causes.has(String(cause)):
		return HllSocialResult.refuse(
			HllSocialResult.Status.UNKNOWN, "no such relationship or cause"
		)
	var spec: Dictionary = causes[String(cause)]
	if not (spec["types"] as Array).has((relations[key] as Dictionary)["type"]):
		return HllSocialResult.refuse(HllSocialResult.Status.NOT_ALLOWED, "that cannot happen here")
	return _override_refusal(spec, delta_override)


func _override_refusal(spec: Dictionary, delta_override: int) -> HllSocialResult:
	if delta_override != 0:
		if signi(delta_override) != signi(int(spec["delta"])):
			return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "wrong direction")
		if absi(delta_override) > MAX_DELTA_OVERRIDE:
			return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "too large a change")
	return null


func _roll_caps(record: Dictionary, day: int) -> void:
	if int(record["cap_day"]) != day:
		record["cap_day"] = day
		record["caps"] = {}


func _add_reason(record: Dictionary, day: int, cause: String, delta: int) -> void:
	var reasons: Array = record["reasons"]
	var drift := cause == DRIFT_DECAY or cause == DRIFT_HEAL
	if drift and not reasons.is_empty() and (reasons.back() as Dictionary)["cause"] == cause:
		var last: Dictionary = reasons.back()
		last["delta"] = clampi(int(last["delta"]) + delta, -MAX_VALUE, MAX_VALUE)
		last["day"] = day
		return
	reasons.append({"day": day, "cause": cause, "delta": delta})
	while reasons.size() > int(data.trust["reasons_kept"]):
		reasons.pop_front()


func _reason_line(record: Dictionary, reason: Dictionary) -> String:
	var cause: String = reason["cause"]
	var text := (
		data.text("social.trust.phrase.%s" % cause)
		if cause == DRIFT_DECAY or cause == DRIFT_HEAL
		else data.text("social.cause.%s" % cause)
	)
	var delta := int(reason["delta"])
	return (
		data
		. fill(
			"social.trust.phrase.reason_line",
			{
				"day": reason["day"],
				"a": record["a"],
				"b": record["b"],
				"cause": text,
				"delta": "+%d" % delta if delta > 0 else str(delta),
			}
		)
	)


## The value after one idle day, or the same value while the bond is not idle.
func _drifted(record: Dictionary, entry: Dictionary, day: int) -> int:
	var value := int(record["value"])
	if day - int(record["last_change_day"]) <= int(entry["grace_days"]):
		return value
	var floor_value := maxi(
		int(entry["rest"]), int(float(record["peak"]) * float(entry["keep_ratio"]))
	)
	if value > floor_value:
		return maxi(floor_value, value - int(entry["decay_per_day"]))
	if value < int(entry["rest"]):
		return mini(int(entry["rest"]), value + int(entry["heal_per_day"]))
	return value


## Opens and closes gates for the record's value, with the margin that stops flicker.
func _update_gates(record: Dictionary) -> Dictionary:
	var entry: Dictionary = (data.trust["types"] as Dictionary)[record["type"]]
	var open_now: Array = record["open"]
	var next := _gates_open_at(entry, int(record["value"]), open_now)
	var opened: Array[String] = []
	var closed: Array[String] = []
	for gate: String in next:
		if not open_now.has(gate):
			opened.append(gate)
	for gate: String in open_now:
		if not next.has(gate):
			closed.append(gate)
	record["open"] = next
	return {"opened": opened, "closed": closed}


func _gates_open_at(entry: Dictionary, value: int, was_open: Array) -> Array:
	var out: Array = []
	var margin := int(entry["gate_margin"])
	for gate: Dictionary in entry["gates"]:
		var slack := margin if was_open.has(gate["id"]) else 0
		var above := not gate.has("min") or value >= int(gate["min"]) - slack
		var below := not gate.has("max") or value <= int(gate["max"]) + slack
		if above and below:
			out.append(gate["id"])
	return out


func _gate(record: Dictionary, gate_id: StringName) -> Dictionary:
	if record.is_empty():
		return {}
	var entry: Dictionary = (data.trust["types"] as Dictionary)[record["type"]]
	for gate: Dictionary in entry["gates"]:
		if gate["id"] == String(gate_id):
			return gate
	return {}


func _need_text(gate: Dictionary, value: int) -> String:
	if gate.has("min") and value < int(gate["min"]):
		return data.fill(
			"social.trust.phrase.need_min",
			{"need": gate["min"], "now": value, "more": int(gate["min"]) - value}
		)
	return data.fill("social.trust.phrase.need_max", {"need": gate["max"], "now": value})
