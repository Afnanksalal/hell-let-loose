class_name HllNetCodec
extends RefCounted
## Everything that crosses the network is untrusted on the side that receives it. This
## class holds the specs and the helpers both sides use: each spec is an HllSchema
## dictionary, so a message is checked in one place before any code reads a field.
##
## Wire rules: dictionaries that carry peer ids use text keys (the schema only accepts
## text keys), and the receiver turns them back into integers after the check.

const KIND_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const NAME_PATTERN: String = "^[a-z][a-z0-9_]{0,31}$"
const TOKEN_PATTERN: String = "^[0-9a-f]{32}$"
const MAX_PEERS: int = 16
const MAX_KEYS: int = 64
const MAX_PAYLOAD_BYTES: int = 8192
const MAX_REASON_LENGTH: int = 120
const MAX_QUALITIES: int = 1024
const MAX_JOURNAL: int = 4096
const MAX_DOMAIN_ITEMS: int = 4096
const MAX_DOMAINS: int = 16
const MAX_MESSAGE_BYTES: int = 1 << 20
const EVENT_MAX_DEPTH: int = 10
const EVENT_NODE_BUDGET: int = 8192
const EVENT_MAX_STRING: int = 2048

const MAX_DAY: int = HllSaveCodec.MAX_DAY
const SAFE_INT: int = 9007199254740991
const MAX_COLOR: int = 15

## What a request payload or an event payload may hold when nothing stricter is declared.
const PLAIN_PAYLOAD: Dictionary = {
	"type": "dict",
	"max": MAX_KEYS,
	"key_max": 64,
	"values": {"type": "value", "max_depth": 4, "max_items": 64, "max_string": 256},
}

const _KIND: Dictionary = {"type": "string", "pattern": KIND_PATTERN}
const _REASON: Dictionary = {"type": "string", "max": MAX_REASON_LENGTH}

static var _journal_spec: Dictionary = {}

# ---------------------------------------------------------------- generic helpers


## Text for a request or event kind, or "" when it is not a valid kind.
static func kind_text(raw: Variant) -> String:
	if not (raw is String or raw is StringName):
		return ""
	var text := String(raw)
	return text if HllSchema.validate(text, _KIND).is_empty() else ""


## True for a whole number that is safe to carry as an int (also accepts whole floats).
static func is_whole(value: Variant) -> bool:
	return HllSchema.validate(value, {"type": "int", "min": -SAFE_INT, "max": SAFE_INT}).is_empty()


## Copies plain data with text keys, no StringNames and no non-finite numbers. Anything
## that is not plain data becomes its text form, so the result can always be sent.
static func plain(value: Variant) -> Variant:
	if value is Dictionary:
		var out: Dictionary = {}
		for key: Variant in value:
			out[str(key)] = plain(value[key])
		return out
	if value is Array:
		var list: Array = []
		for item: Variant in value:
			list.append(plain(item))
		return list
	if value is StringName:
		return String(value)
	if value is float and not is_finite(value):
		return 0.0
	if value == null or value is bool or value is int or value is float or value is String:
		return value
	return str(value)


## A short stable digest of plain data. Equal data gives an equal digest on every peer.
static func digest(value: Variant) -> String:
	return JSON.stringify(value, "", true, true).sha256_text().left(16)


## True when the variant encodes to at most `limit` bytes.
static func fits(value: Variant, limit: int = MAX_PAYLOAD_BYTES) -> bool:
	return var_to_bytes(value).size() <= limit


## Checks an event payload the host sent. Events carry whatever a system broadcasts
## (battle state, a day summary), so the rule is about size, not shape: bounded depth,
## node count and string length, only value types, and text or number keys. Returns ""
## when acceptable.
static func check_event(value: Variant) -> String:
	var budget: Array[int] = [EVENT_NODE_BUDGET]
	return _check_node(value, EVENT_MAX_DEPTH, budget)


static func _check_node(value: Variant, depth_left: int, budget: Array[int]) -> String:
	budget[0] -= 1
	if budget[0] < 0:
		return "too much data"
	if value == null or value is bool or value is int:
		return ""
	if value is float:
		return "" if is_finite(value) else "number is not finite"
	if value is String or value is StringName:
		return "" if String(value).length() <= EVENT_MAX_STRING else "text is too long"
	if (
		value is Vector2
		or value is Vector2i
		or value is Vector3
		or value is Color
		or value is Rect2
	):
		return ""
	if depth_left <= 0:
		return "nested too deeply"
	if value is Array:
		for item: Variant in value:
			var problem := _check_node(item, depth_left - 1, budget)
			if not problem.is_empty():
				return problem
		return ""
	if value is Dictionary:
		for key: Variant in value:
			if not (key is String or key is StringName or key is int):
				return "a key is not text or a number"
			var problem := _check_node(value[key], depth_left - 1, budget)
			if not problem.is_empty():
				return problem
		return ""
	return "not plain data"


# ---------------------------------------------------------------- lobby messages


static func peers_spec() -> Dictionary:
	return {
		"type": "dict",
		"max": MAX_PEERS,
		"key_max": 12,
		"values":
		{
			"type": "dict",
			"strict": true,
			"required": ["name", "color", "ready", "pid"],
			"fields":
			{
				"name": {"type": "string", "min": 1, "max": 16},
				"color": {"type": "int", "min": 0, "max": MAX_COLOR},
				"ready": {"type": "bool"},
				"pid": {"type": "int", "min": 1, "max": SAFE_INT},
				"onesie": {"type": "int", "min": 0, "max": MAX_COLOR},
				"skin": {"type": "int", "min": 0, "max": MAX_COLOR},
			},
		},
	}


## Peers keyed by peer id on the host. Returns the wire form (text keys).
static func peers_to_wire(peers: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for id: int in peers:
		out[str(id)] = peers[id]
	return out


## Checks the wire form of a peer list. Returns {"peers": Dictionary, "error": String};
## `peers` is keyed by integer peer id and is empty when `error` is set.
static func peers_from_wire(data: Variant) -> Dictionary:
	var problem := HllSchema.validate(data, peers_spec())
	if not problem.is_empty():
		return {"peers": {}, "error": problem}
	var out: Dictionary = {}
	for key: Variant in data:
		var text := String(key)
		if not text.is_valid_int() or int(text) < 1 or int(text) > 0x7fffffff:
			return {"peers": {}, "error": "peer id is not a number"}
		var entry: Dictionary = (data[key] as Dictionary).duplicate()
		for field: String in ["color", "pid", "onesie", "skin"]:
			if entry.has(field):
				entry[field] = int(entry[field])
		out[int(text)] = entry
	return {"peers": out, "error": ""}


static func welcome_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["ok", "reason"],
		"fields":
		{
			"ok": {"type": "bool"},
			"reason": _REASON,
			"pid": {"type": "int", "min": 1, "max": SAFE_INT},
			"token": {"type": "string", "pattern": TOKEN_PATTERN},
			"epoch": {"type": "int", "min": 1, "max": SAFE_INT},
			"resumed": {"type": "bool"},
			"version": {"type": "int", "min": 0, "max": 1000},
		},
	}


static func ack_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["id", "ok", "kind", "reason"],
		"fields":
		{
			"id": {"type": "int", "min": 0, "max": SAFE_INT},
			"ok": {"type": "bool"},
			"kind": {"type": "string", "max": 64},
			"reason": _REASON,
			"duplicate": {"type": "bool"},
		},
	}


# ---------------------------------------------------------------- replicated domains


static func lobby_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["state"],
		"fields": {"state": {"type": "int", "min": 0, "max": 1}},
	}


static func campaign_meta_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["day_index", "rng_seed"],
		"fields":
		{
			"day_index": {"type": "int", "min": 0, "max": MAX_DAY},
			"rng_seed": {"type": "int", "min": -SAFE_INT, "max": SAFE_INT},
		},
	}


static func flags_spec() -> Dictionary:
	return {
		"type": "dict",
		"max": MAX_QUALITIES,
		"key_max": 64,
		"values": {"type": "value", "max_depth": 3, "max_items": 64, "max_string": 256},
	}


static func journal_spec() -> Dictionary:
	if _journal_spec.is_empty():
		var campaign: Dictionary = HllSaveCodec.campaign_schema()["fields"]["campaign"]
		_journal_spec = campaign["fields"]["journal"]["items"]
	return _journal_spec


## The journal travels as {"0": entry, "1": entry, ...} so an appended entry is one key.
static func journal_to_domain(journal: Array) -> Dictionary:
	var out: Dictionary = {}
	for i in journal.size():
		out[str(i)] = plain(journal[i])
	return out


## Checks a journal domain: entries valid and numbered from 0 with no gap.
static func check_journal_domain(data: Variant) -> String:
	if not data is Dictionary:
		return "journal is not an object"
	var entries: Dictionary = data
	if entries.size() > MAX_JOURNAL:
		return "journal is too long"
	for i in entries.size():
		if not entries.has(str(i)):
			return "journal has a gap"
		var problem := HllSchema.validate(entries[str(i)], journal_spec(), "$.journal[%d]" % i)
		if not problem.is_empty():
			return problem
	return ""


static func journal_from_domain(data: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in data.size():
		out.append((data[str(i)] as Dictionary).duplicate(true))
	return out


## Checks the full form of a campaign snapshot (the same rules a save file follows).
static func check_campaign(data: Variant) -> String:
	var spec: Dictionary = HllSaveCodec.campaign_schema()["fields"]["campaign"]
	return HllSchema.validate(data, spec)


# ---------------------------------------------------------------- replication messages


static func replica_message_spec() -> Dictionary:
	var domain_name := {"type": "string", "pattern": NAME_PATTERN}
	var bulk := {"type": "value", "max_depth": 6, "max_items": MAX_DOMAIN_ITEMS, "max_string": 512}
	return {
		"full":
		{
			"type": "dict",
			"strict": true,
			"required": ["k", "e", "domains", "all"],
			"fields":
			{
				"k": {"type": "string", "max": 8},
				"e": {"type": "int", "min": 1, "max": SAFE_INT},
				"all": {"type": "bool"},
				"domains":
				{
					"type": "dict",
					"max": MAX_DOMAINS,
					"key_max": 32,
					"values":
					{
						"type": "dict",
						"strict": true,
						"required": ["rev", "data", "dg"],
						"fields":
						{
							"rev": {"type": "int", "min": 0, "max": SAFE_INT},
							"data":
							{
								"type": "dict",
								"max": MAX_DOMAIN_ITEMS,
								"key_max": 64,
								"values": bulk
							},
							"dg": {"type": "string", "max": 16},
						},
					},
				},
			},
		},
		"delta":
		{
			"type": "dict",
			"strict": true,
			"required": ["k", "e", "d", "base", "rev", "set", "del", "dg"],
			"fields":
			{
				"k": {"type": "string", "max": 8},
				"e": {"type": "int", "min": 1, "max": SAFE_INT},
				"d": domain_name,
				"base": {"type": "int", "min": 0, "max": SAFE_INT},
				"rev": {"type": "int", "min": 1, "max": SAFE_INT},
				"set": {"type": "dict", "max": MAX_DOMAIN_ITEMS, "key_max": 64, "values": bulk},
				"del":
				{"type": "array", "max": MAX_DOMAIN_ITEMS, "items": {"type": "string", "max": 64}},
				"dg": {"type": "string", "max": 16},
			},
		},
		"beat":
		{
			"type": "dict",
			"strict": true,
			"required": ["k", "e", "revs", "dgs"],
			"fields":
			{
				"k": {"type": "string", "max": 8},
				"e": {"type": "int", "min": 1, "max": SAFE_INT},
				"revs":
				{
					"type": "dict",
					"max": MAX_DOMAINS,
					"key_max": 32,
					"values": {"type": "int", "min": 0, "max": SAFE_INT},
				},
				"dgs":
				{
					"type": "dict",
					"max": MAX_DOMAINS,
					"key_max": 32,
					"values": {"type": "string", "max": 16},
				},
			},
		},
		"resync":
		{
			"type": "dict",
			"strict": true,
			"required": ["k", "e", "domains"],
			"fields":
			{
				"k": {"type": "string", "max": 8},
				"e": {"type": "int", "min": 0, "max": SAFE_INT},
				"domains": {"type": "array", "max": MAX_DOMAINS, "items": domain_name},
			},
		},
	}
