class_name HllKeepsakes
extends RefCounted
## Keepsakes (D160): objects made from real memories in the chronicle (HllMemoryBook). A
## keepsake has a kind (photo, toy, blanket, scribble), a limited number of charges and a
## cooldown. It can be used three ways, all validated by the host:
##   restore_memory   brings its own faded memory back (needs the keepsake, see the book),
##   unlock_callback  opens a callback scene the kind and the memory fit, once per scene,
##   boost_bond       raises trust between two characters by the kind's amount.
##
## A memory makes at most one keepsake, ever (`made`), so a spent keepsake cannot be remade
## for more charges. A spent keepsake is retired at the end of the day.
##
## Heirlooms: at a generation change the best-loved keepsakes carry over (see
## `next_generation`). An heirloom's memory is archived, so it cannot restore it, and it keeps
## only the uses its kind lists for heirlooms, with fewer charges and a weaker effect.
##
## Every use is counted once per event id and every refusal leaves the state unchanged.

const SAVE_VERSION: int = 1
const MAX_MADE: int = 512
const MAX_SERIAL: int = 1000000

var data: HllSocialData
var generation: int = 1
var serial: int = 0
## id -> {id, kind, memory, memory_kind, generation, made_day, nick, charges, uses,
## last_use_day, heirloom}
var items: Dictionary = {}
## Memory ids that already made a keepsake.
var made: Array[String] = []
## Callback ids opened in this generation.
var callbacks_done: Array[String] = []
var uses_day: int = -1
var uses_count: int = 0

var _log: HllSocialEvents.Log = HllSocialEvents.Log.new()


func _init(p_data: HllSocialData, p_generation: int = 1) -> void:
	data = p_data
	generation = p_generation


## Makes the keepsake of one memory if it qualifies. The kind is the memory's anchor when it
## has one, else the first kind that lists the memory's kind. Repeating it for a memory that
## already made one answers DUPLICATE.
func make_from_memory(
	book: HllMemoryBook, memory_id: StringName, day: int, seed_value: int
) -> HllSocialResult:
	if not book.records.has(memory_id):
		return HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "no such memory")
	if made.has(String(memory_id)):
		var again := HllSocialResult.refuse(HllSocialResult.Status.DUPLICATE, "already made")
		again.duplicate = true
		return again
	var record: Dictionary = book.records[memory_id]
	var kind_id := _kind_for(record)
	if kind_id.is_empty():
		return HllSocialResult.refuse(HllSocialResult.Status.NOT_ALLOWED, "nothing to keep")
	var kind: Dictionary = (data.keepsakes["kinds"] as Dictionary)[kind_id]
	if book.strength_of(memory_id) < float(kind["min_strength"]):
		return HllSocialResult.refuse(HllSocialResult.Status.LOCKED, "the memory is too faint")
	var no_room := _room_refusal()
	if no_room != null:
		return no_room
	serial += 1
	var id := "keepsake_%d" % serial
	var adjectives := (kind["nick_adjectives"] as Array).size()
	var nouns := (kind["nick_nouns"] as Array).size()
	items[id] = {
		"id": id,
		"kind": kind_id,
		"memory": String(memory_id),
		"memory_kind": record["kind"],
		"generation": generation,
		"made_day": day,
		"nick":
		[
			HllSocialRoll.pick(seed_value, "nick_a|%s" % memory_id, adjectives),
			HllSocialRoll.pick(seed_value, "nick_b|%s" % memory_id, nouns),
		],
		"charges": int(kind["charges"]),
		"uses": 0,
		"last_use_day": -1,
		"heirloom": false,
	}
	made.append(String(memory_id))
	return HllSocialResult.success(
		{"keepsake": id, "keepsake_kind": kind_id, "memory": String(memory_id)}
	)


## Makes a keepsake for every memory in the book that qualifies and has none yet. Returns the
## ids made, in memory-id order.
func sync(book: HllMemoryBook, day: int, seed_value: int) -> Array[String]:
	var out: Array[String] = []
	var ids: Array = book.records.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for memory_id: StringName in ids:
		if made.has(String(memory_id)):
			continue
		var result := make_from_memory(book, memory_id, day, seed_value)
		if result.ok():
			out.append(String(result.data["keepsake"]))
		elif result.status == HllSocialResult.Status.LIMIT:
			break
	return out


## Restores the keepsake's own faded memory through the book.
func use_restore(
	keepsake_id: StringName,
	memory_id: StringName,
	event_id: String,
	book: HllMemoryBook,
	state: CampaignState
) -> HllSocialResult:
	var refusal := _use_refusal(keepsake_id, HllSocialData.USE_RESTORE, event_id, state.day_index)
	if refusal != null:
		return refusal
	var item: Dictionary = items[String(keepsake_id)]
	if String(memory_id) != item["memory"] or int(item["generation"]) != book.generation:
		return HllSocialResult.refuse(HllSocialResult.Status.NOT_ALLOWED, "not its memory")
	var held: Array[StringName] = [StringName(item["kind"] as String)]
	var outcome := book.recover(memory_id, held, event_id, state)
	if not outcome.ok():
		return _from_outcome(outcome)
	_spend(item, event_id, state.day_index)
	return HllSocialResult.success(_used(item, {"memory": String(memory_id)}))


## Opens a callback scene. The scene must list the keepsake's kind and the memory's kind and
## must not have been opened yet. The result's `unlock` is the id to grant (`callback_<id>`).
func use_callback(
	keepsake_id: StringName, callback_id: StringName, event_id: String, day: int
) -> HllSocialResult:
	var refusal := _use_refusal(keepsake_id, HllSocialData.USE_CALLBACK, event_id, day)
	if refusal != null:
		return refusal
	var item: Dictionary = items[String(keepsake_id)]
	var callback := _callback(callback_id)
	if callback.is_empty():
		return HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "unknown scene")
	if (
		not (callback["kinds"] as Array).has(item["kind"])
		or not (callback["memory_kinds"] as Array).has(item["memory_kind"])
	):
		return HllSocialResult.refuse(HllSocialResult.Status.NOT_ALLOWED, "it does not fit")
	if callbacks_done.has(String(callback_id)):
		return HllSocialResult.refuse(HllSocialResult.Status.NOT_ALLOWED, "scene already opened")
	callbacks_done.append(String(callback_id))
	_spend(item, event_id, day)
	return HllSocialResult.success(
		_used(item, {"callback": String(callback_id), "unlock": unlock_id(callback_id)})
	)


## Raises trust between two characters. `trust` must already hold their relationship.
func use_bond(
	keepsake_id: StringName,
	a: StringName,
	b: StringName,
	event_id: String,
	trust: HllTrust,
	day: int
) -> HllSocialResult:
	var refusal := _use_refusal(keepsake_id, HllSocialData.USE_BOND, event_id, day)
	if refusal != null:
		return refusal
	var item: Dictionary = items[String(keepsake_id)]
	var amount := bond_amount(keepsake_id)
	var applied := trust.apply(a, b, &"keepsake_bond", event_id, day, amount)
	if not applied.ok():
		return applied
	_spend(item, event_id, day)
	return HllSocialResult.success(
		_used(
			item,
			{"delta": applied.data["delta"], "value": applied.data["value"], "trust": applied.data}
		)
	)


## The trust a keepsake gives: its kind's amount, scaled down for an heirloom.
func bond_amount(keepsake_id: StringName) -> int:
	var item: Dictionary = items.get(String(keepsake_id), {})
	if item.is_empty():
		return 0
	var kind: Dictionary = (data.keepsakes["kinds"] as Dictionary)[item["kind"]]
	var amount := int(kind["bond_boost"])
	if item["heirloom"]:
		amount = maxi(1, roundi(float(amount) * float(kind["heirloom"]["scale"])))
	return amount


## The unlock id a callback scene is opened under.
static func unlock_id(callback_id: StringName) -> StringName:
	return StringName("callback_%s" % callback_id)


## The name shown for a keepsake: its nickname.
func display_name(keepsake_id: StringName) -> String:
	var item: Dictionary = items.get(String(keepsake_id), {})
	if item.is_empty():
		return ""
	var kind: String = item["kind"]
	var nick: Array = item["nick"]
	return (
		"%s %s"
		% [
			data.text("social.keepsake.%s.adj.%d" % [kind, int(nick[0])]),
			data.text("social.keepsake.%s.noun.%d" % [kind, int(nick[1])]),
		]
	)


## The uses a keepsake allows now (an heirloom has fewer), empty when it is spent.
func uses_of(keepsake_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var item: Dictionary = items.get(String(keepsake_id), {})
	if item.is_empty() or int(item["charges"]) <= 0:
		return out
	for use: String in _allowed_uses(item):
		out.append(StringName(use))
	return out


## Callback scenes this keepsake could open now.
func callbacks_for(keepsake_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var item: Dictionary = items.get(String(keepsake_id), {})
	if item.is_empty():
		return out
	for callback: Dictionary in data.keepsakes["callbacks"]:
		if (
			(callback["kinds"] as Array).has(item["kind"])
			and (callback["memory_kinds"] as Array).has(item["memory_kind"])
			and not callbacks_done.has(callback["id"])
		):
			out.append(StringName(callback["id"] as String))
	return out


func heirlooms() -> Array[String]:
	var out: Array[String] = []
	for id: String in items:
		if (items[id] as Dictionary)["heirloom"]:
			out.append(id)
	out.sort()
	return out


## One day passes: spent keepsakes are retired, old event ids are forgotten. Returns the ids
## retired.
func end_day(day: int) -> Array[String]:
	var retired: Array[String] = []
	for id: String in items.keys():
		if int((items[id] as Dictionary)["charges"]) <= 0:
			retired.append(id)
			items.erase(id)
	retired.sort()
	_log.prune(day, int(data.keepsakes["limits"]["event_window_days"]))
	return retired


## A generation change. The best-loved keepsakes become heirlooms of the next generation and
## the rest are left behind. `strengths` maps memory id to its final strength (zero when the
## memory is gone). Returns {kept: [ids], dropped: [ids]}.
func next_generation(strengths: Dictionary, new_generation: int) -> Dictionary:
	var limits: Dictionary = data.keepsakes["limits"]
	var ranked: Array[String] = []
	for id: String in items:
		ranked.append(id)
	ranked.sort_custom(func(a: String, b: String) -> bool: return _before(a, b, strengths))
	var fresh_room := int(limits["heirlooms_per_generation"])
	var total_room := int(limits["max_heirlooms"])
	var kept: Array[String] = []
	var dropped: Array[String] = []
	var fresh := 0
	for id: String in ranked:
		var item: Dictionary = items[id]
		var is_old: bool = item["heirloom"]
		var fits_fresh := is_old or fresh < fresh_room
		if fits_fresh and kept.size() < total_room and _can_inherit(item):
			kept.append(id)
			fresh += 0 if is_old else 1
		else:
			dropped.append(id)
	for id: String in dropped:
		items.erase(id)
	for id: String in kept:
		_make_heirloom(items[id])
	callbacks_done.clear()
	_log = HllSocialEvents.Log.new()
	uses_day = -1
	uses_count = 0
	generation = new_generation
	kept.sort()
	dropped.sort()
	return {"kept": kept, "dropped": dropped}


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"generation": generation,
		"serial": serial,
		"items": items.duplicate(true),
		"made": made.duplicate(),
		"callbacks_done": callbacks_done.duplicate(),
		"uses_day": uses_day,
		"uses_count": uses_count,
		"processed": _log.to_dict(),
	}


## Builds the state from a dictionary that passed `problem_with`.
static func from_dict(raw: Dictionary, p_data: HllSocialData) -> HllKeepsakes:
	var keepsakes := HllKeepsakes.new(p_data, int(raw["generation"]))
	keepsakes.serial = int(raw["serial"])
	keepsakes.items = (raw["items"] as Dictionary).duplicate(true)
	for memory_id: Variant in raw["made"]:
		keepsakes.made.append(String(memory_id))
	for callback_id: Variant in raw["callbacks_done"]:
		keepsakes.callbacks_done.append(String(callback_id))
	keepsakes.uses_day = int(raw["uses_day"])
	keepsakes.uses_count = int(raw["uses_count"])
	keepsakes._log.load_dict(raw["processed"] as Dictionary)
	return keepsakes


## "" or the first problem of a saved section, checked against the data.
static func problem_with(raw: Dictionary, p_data: HllSocialData) -> String:
	var shape := HllSchema.validate(raw, schema())
	if not shape.is_empty():
		return shape
	var kinds: Dictionary = p_data.keepsakes["kinds"]
	var limits: Dictionary = p_data.keepsakes["limits"]
	if (raw["items"] as Dictionary).size() > int(limits["max_held"]):
		return "too many keepsakes"
	var callbacks := _callback_ids(p_data)
	for id: String in raw["items"]:
		var item: Dictionary = raw["items"][id]
		if item["id"] != id:
			return "keepsake %s has the wrong id" % id
		if not kinds.has(item["kind"]):
			return "keepsake %s has an unknown kind" % id
		var kind: Dictionary = kinds[item["kind"]]
		if int(item["charges"]) > int(kind["charges"]):
			return "keepsake %s has more charges than its kind" % id
		if int(item["generation"]) > int(raw["generation"]):
			return "keepsake %s comes from a later generation" % id
		if (item["nick"] as Array).size() != 2:
			return "keepsake %s has a bad nickname" % id
		if (
			int(item["nick"][0]) >= (kind["nick_adjectives"] as Array).size()
			or int(item["nick"][1]) >= (kind["nick_nouns"] as Array).size()
		):
			return "keepsake %s has a nickname out of range" % id
		if int(id.trim_prefix("keepsake_")) > int(raw["serial"]):
			return "keepsake %s is newer than the counter" % id
	for callback: String in raw["callbacks_done"]:
		if not callbacks.has(callback):
			return "unknown callback scene %s" % callback
	var heirlooms := 0
	for id: String in raw["items"]:
		if raw["items"][id]["heirloom"]:
			heirlooms += 1
	if heirlooms > int(limits["max_heirlooms"]):
		return "too many heirlooms"
	return ""


static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": HllSocialData.ID_PATTERN}
	var item := {
		"type": "dict",
		"strict": true,
		"required":
		[
			"id",
			"kind",
			"memory",
			"memory_kind",
			"generation",
			"made_day",
			"nick",
			"charges",
			"uses",
			"last_use_day",
			"heirloom"
		],
		"fields":
		{
			"id": id_text,
			"kind": id_text,
			"memory": id_text,
			"memory_kind": id_text,
			"generation": {"type": "int", "min": 1, "max": 9999},
			"made_day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			"nick":
			{"type": "array", "min": 2, "max": 2, "items": {"type": "int", "min": 0, "max": 31}},
			"charges": {"type": "int", "min": 0, "max": 20},
			"uses": {"type": "int", "min": 0, "max": 1000},
			"last_use_day": {"type": "int", "min": -1, "max": HllSaveCodec.MAX_DAY},
			"heirloom": {"type": "bool"},
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"generation",
			"serial",
			"items",
			"made",
			"callbacks_done",
			"uses_day",
			"uses_count",
			"processed"
		],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"generation": {"type": "int", "min": 1, "max": 9999},
			"serial": {"type": "int", "min": 0, "max": MAX_SERIAL},
			"items": {"type": "dict", "max": 64, "key_max": 64, "values": item},
			"made": {"type": "array", "max": MAX_MADE, "items": id_text},
			"callbacks_done": {"type": "array", "max": 64, "items": id_text},
			"uses_day": {"type": "int", "min": -1, "max": HllSaveCodec.MAX_DAY},
			"uses_count": {"type": "int", "min": 0, "max": 1000},
			"processed": HllSocialEvents.Log.schema(),
		},
	}


static func empty_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"generation": 1,
		"serial": 0,
		"items": {},
		"made": [],
		"callbacks_done": [],
		"uses_day": -1,
		"uses_count": 0,
		"processed": {},
	}


static func _callback_ids(p_data: HllSocialData) -> Array[String]:
	var out: Array[String] = []
	for callback: Dictionary in p_data.keepsakes["callbacks"]:
		out.append(callback["id"])
	return out


func _kind_for(record: Dictionary) -> String:
	var kinds: Dictionary = data.keepsakes["kinds"]
	var anchor: String = record["anchor"]
	if not anchor.is_empty():
		return anchor if kinds.has(anchor) else ""
	var ids: Array = kinds.keys()
	ids.sort()
	for id: String in ids:
		if ((kinds[id] as Dictionary)["memory_kinds"] as Array).has(record["kind"]):
			return id
	return ""


func _callback(callback_id: StringName) -> Dictionary:
	for callback: Dictionary in data.keepsakes["callbacks"]:
		if callback["id"] == String(callback_id):
			return callback
	return {}


func _allowed_uses(item: Dictionary) -> Array:
	var kind: Dictionary = (data.keepsakes["kinds"] as Dictionary)[item["kind"]]
	return (kind["heirloom"]["uses"] if item["heirloom"] else kind["uses"]) as Array


## The refusal for a use, or null when the keepsake may be used for it now.
func _use_refusal(
	keepsake_id: StringName, use: StringName, event_id: String, day: int
) -> HllSocialResult:
	var refusal := _log.refusal(event_id, day)
	if refusal != null:
		return refusal
	return _item_refusal(keepsake_id, use, day)


func _room_refusal() -> HllSocialResult:
	if items.size() >= int(data.keepsakes["limits"]["max_held"]) or made.size() >= MAX_MADE:
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "no room for more keepsakes")
	if serial >= MAX_SERIAL:
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "too many keepsakes made")
	return null


func _item_refusal(keepsake_id: StringName, use: StringName, day: int) -> HllSocialResult:
	if not items.has(String(keepsake_id)):
		return HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "no such keepsake")
	var item: Dictionary = items[String(keepsake_id)]
	if not _allowed_uses(item).has(String(use)):
		return HllSocialResult.refuse(HllSocialResult.Status.NOT_ALLOWED, "it cannot do that")
	if int(item["charges"]) <= 0:
		return HllSocialResult.refuse(HllSocialResult.Status.EMPTY, "no charges left")
	var kind: Dictionary = (data.keepsakes["kinds"] as Dictionary)[item["kind"]]
	var last := int(item["last_use_day"])
	if last >= 0 and day - last < int(kind["cooldown_days"]):
		return HllSocialResult.refuse(HllSocialResult.Status.TOO_SOON, "still resting")
	if uses_day == day and uses_count >= int(data.keepsakes["limits"]["max_uses_per_day"]):
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "enough keepsakes for today")
	return null


func _spend(item: Dictionary, event_id: String, day: int) -> void:
	item["charges"] = int(item["charges"]) - 1
	item["uses"] = int(item["uses"]) + 1
	item["last_use_day"] = day
	if uses_day != day:
		uses_day = day
		uses_count = 0
	uses_count += 1
	_log.add(event_id, day)


func _used(item: Dictionary, extra: Dictionary) -> Dictionary:
	var out := {
		"keepsake": item["id"],
		"keepsake_kind": item["kind"],
		"charges": item["charges"],
		"spent": int(item["charges"]) <= 0,
		"heirloom": item["heirloom"],
	}
	out.merge(extra)
	return out


func _can_inherit(item: Dictionary) -> bool:
	var kind: Dictionary = (data.keepsakes["kinds"] as Dictionary)[item["kind"]]
	return (
		int(kind["heirloom"]["charges"]) > 0 and not (kind["heirloom"]["uses"] as Array).is_empty()
	)


func _make_heirloom(item: Dictionary) -> void:
	var kind: Dictionary = (data.keepsakes["kinds"] as Dictionary)[item["kind"]]
	item["heirloom"] = true
	item["charges"] = int(kind["heirloom"]["charges"])
	item["last_use_day"] = -1


## True when `a` is more loved than `b`: uses and the memory's final strength count most, the
## kind's weight breaks ties, then the id.
func _before(a: String, b: String, strengths: Dictionary) -> bool:
	var score_a := _love(items[a], strengths)
	var score_b := _love(items[b], strengths)
	if score_a != score_b:
		return score_a > score_b
	return a < b


func _love(item: Dictionary, strengths: Dictionary) -> int:
	var kind: Dictionary = (data.keepsakes["kinds"] as Dictionary)[item["kind"]]
	var strength := float(strengths.get(item["memory"], 0.0))
	var old_bonus := 1000 if item["heirloom"] else 0
	return (
		old_bonus
		+ int(item["uses"]) * 10
		+ roundi(clampf(strength, 0.0, 1.0) * 100.0)
		+ int(kind["heirloom"]["weight"]) * 5
	)


static func _from_outcome(outcome: HllMemoryBook.Outcome) -> HllSocialResult:
	match outcome.status:
		HllMemoryBook.Outcome.Status.DUPLICATE:
			var again := HllSocialResult.refuse(HllSocialResult.Status.DUPLICATE, outcome.reason)
			again.duplicate = true
			return again
		HllMemoryBook.Outcome.Status.INVALID:
			return HllSocialResult.refuse(HllSocialResult.Status.INVALID, outcome.reason)
	return HllSocialResult.refuse(HllSocialResult.Status.NOT_ALLOWED, outcome.reason)
