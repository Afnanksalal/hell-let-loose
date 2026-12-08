class_name HllPersonalProgress
extends RefCounted
## One player's personal progression: stickers earned, cosmetics bought with them and the
## reward ids already applied (D081). It lives in the player's own file, beside the one
## HllPlayerData writes, and is never part of the host's campaign save. Forgetting,
## aging and generation changes never read or write it.
##
## The host sends a notice for each personal payout. `apply_notice` checks it against the
## reward data and applies each reward id once, so a notice that arrives twice, late or
## after a reconnect cannot pay twice. The player data schema is not changed: `mirror_to`
## copies cosmetic ids into HllPlayerData through its own `unlock`.

const PATH: String = "user://progress_v1.json"
const SAVE_VERSION: int = 1
const MAX_CLAIMS: int = 2048
const MAX_COSMETICS: int = 256

var data: HllProgressData
var balances: Dictionary = {}
var cosmetics: Array[StringName] = []
var claimed: Array[String] = []

var _claimed_set: Dictionary = {}


func _init(p_data: HllProgressData = null) -> void:
	data = p_data if p_data != null else HllProgressData.load_default()
	for resource in data.resources_owned_by(HllProgressData.OWNER_PERSONAL):
		balances[resource] = 0


## Applies a notice built by HllCampaignProgress. Untrusted: every field is checked.
func apply_notice(notice: Variant) -> HllProgressResult:
	var refusal := _shape_refusal(notice)
	if refusal != null:
		return refusal
	var id: String = (notice as Dictionary)["reward_id"]
	var table: Dictionary = (notice as Dictionary)["grants"]
	refusal = _grants_refusal(id, table)
	if refusal != null:
		return refusal
	var result := HllProgressResult.new()
	result.reward_id = id
	for key: String in table:
		var resource := StringName(key)
		var amount := int(table[key])
		var added := mini(amount, data.cap_of(resource) - balance(resource))
		balances[resource] = balance(resource) + added
		if added > 0:
			result.granted[resource] = added
		if added < amount:
			result.clipped[resource] = amount - added
	claimed.append(id)
	_claimed_set[id] = true
	return result


func _shape_refusal(notice: Variant) -> HllProgressResult:
	if not notice is Dictionary:
		return HllProgressResult.refuse(
			HllProgressResult.Status.INVALID, "notice is not a dictionary"
		)
	var body: Dictionary = notice
	if (
		not HllProgressData.is_reward_id(body.get("reward_id"))
		or not body.get("grants") is Dictionary
	):
		return HllProgressResult.refuse(HllProgressResult.Status.INVALID, "malformed notice")
	var id: String = body["reward_id"]
	if _claimed_set.has(id):
		var again := HllProgressResult.refuse(
			HllProgressResult.Status.DUPLICATE, "already applied", id
		)
		again.duplicate = true
		return again
	if claimed.size() >= MAX_CLAIMS:
		return HllProgressResult.refuse(
			HllProgressResult.Status.LEDGER_FULL, "too many rewards", id
		)
	return null


func _grants_refusal(id: String, table: Dictionary) -> HllProgressResult:
	if table.is_empty() or table.size() > data.resource_ids().size():
		return HllProgressResult.refuse(
			HllProgressResult.Status.INVALID, "empty or large notice", id
		)
	for key: Variant in table:
		var resource := StringName(str(key))
		if not key is String or not data.has_resource(resource):
			return HllProgressResult.refuse(
				HllProgressResult.Status.UNKNOWN_RESOURCE, "unknown resource", id
			)
		if data.owner_of(resource) != HllProgressData.OWNER_PERSONAL:
			return HllProgressResult.refuse(
				HllProgressResult.Status.NOT_OWNER, "not a personal resource", id
			)
		var amount: Variant = table[key]
		if not amount is int or int(amount) < 1 or int(amount) > data.cap_of(resource):
			return HllProgressResult.refuse(HllProgressResult.Status.INVALID, "bad amount", id)
	return null


## Spends stickers on a cosmetic. Atomic, and a cosmetic is only ever bought once.
func buy_cosmetic(cosmetic_id: StringName) -> HllProgressResult:
	if not data.has_cosmetic(cosmetic_id):
		return HllProgressResult.refuse(
			HllProgressResult.Status.UNKNOWN_COSMETIC, "unknown cosmetic"
		)
	if cosmetics.has(cosmetic_id):
		return HllProgressResult.refuse(HllProgressResult.Status.ALREADY_OWNED, "already owned")
	if cosmetics.size() >= MAX_COSMETICS:
		return HllProgressResult.refuse(HllProgressResult.Status.LEDGER_FULL, "collection is full")
	var cost := data.cosmetic_cost(cosmetic_id)
	if balance(&"stickers") < cost:
		return HllProgressResult.refuse(
			HllProgressResult.Status.INSUFFICIENT, "not enough stickers"
		)
	balances[&"stickers"] = balance(&"stickers") - cost
	cosmetics.append(cosmetic_id)
	return HllProgressResult.new()


func balance(resource: StringName) -> int:
	return int(balances.get(resource, 0))


func owns_cosmetic(cosmetic_id: StringName) -> bool:
	return cosmetics.has(cosmetic_id)


func has_claimed(reward_id: String) -> bool:
	return _claimed_set.has(reward_id)


## Adds every owned cosmetic to the player's unlock list through its public `unlock`.
## Returns how many were newly added. Never removes anything from the player data.
func mirror_to(player: HllPlayerData) -> int:
	var added := 0
	for cosmetic_id in cosmetics:
		if player.unlock(cosmetic_id):
			added += 1
	return added


func to_dict() -> Dictionary:
	var counts: Dictionary = {}
	for resource: StringName in balances:
		counts[resource] = balance(resource)
	return {
		"version": SAVE_VERSION,
		"balances": counts,
		"cosmetics": cosmetics.duplicate(),
		"claimed": claimed.duplicate(),
	}


static func from_dict(raw: Dictionary, p_data: HllProgressData = null) -> HllPersonalProgress:
	var progress := HllPersonalProgress.new(p_data)
	for resource: Variant in raw["balances"]:
		progress.balances[StringName(resource)] = int(raw["balances"][resource])
	for cosmetic_id: Variant in raw["cosmetics"]:
		progress.cosmetics.append(StringName(cosmetic_id))
	for reward_id: Variant in raw["claimed"]:
		progress.claimed.append(String(reward_id))
		progress._claimed_set[String(reward_id)] = true
	return progress


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["balances", "cosmetics", "claimed"],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"balances":
			{
				"type": "dict",
				"max": 64,
				"key_max": 64,
				"values": {"type": "int", "min": 0, "max": HllProgressData.MAX_CAP},
			},
			"cosmetics":
			{
				"type": "array",
				"max": MAX_COSMETICS,
				"items": {"type": "string", "pattern": HllProgressData.ID_PATTERN},
			},
			"claimed": {"type": "array", "max": MAX_CLAIMS, "items": {"type": "string", "max": 96}},
		},
	}


func save(path: String = PATH) -> Error:
	return HllSaveStore.new().write(path, HllSaveCodec.KIND_PROGRESS, to_dict()).error


## The player's progress, or a new one when there is no usable file. `load_result` says why.
static func load_or_default(path: String = PATH) -> HllPersonalProgress:
	var loaded := load_result(path)
	if not loaded.ok() or schema_problem(loaded.payload) != "":
		return HllPersonalProgress.new()
	return from_dict(loaded.payload)


static func load_result(path: String = PATH) -> HllSaveCodec.Loaded:
	return HllSaveStore.new().read(path, HllSaveCodec.KIND_PROGRESS)


## Checks a loaded payload against the reward data too: "" or the first problem.
static func schema_problem(raw: Dictionary, p_data: HllProgressData = null) -> String:
	var known := p_data if p_data != null else HllProgressData.load_default()
	var shape := HllSchema.validate(raw, schema())
	if not shape.is_empty():
		return shape
	for resource: String in raw["balances"]:
		if known.owner_of(StringName(resource)) != HllProgressData.OWNER_PERSONAL:
			return "balance of %s is not a personal resource" % resource
		if int(raw["balances"][resource]) > known.cap_of(StringName(resource)):
			return "balance of %s is over its cap" % resource
	for cosmetic_id: String in raw["cosmetics"]:
		if not known.has_cosmetic(StringName(cosmetic_id)):
			return "unknown cosmetic %s" % cosmetic_id
	return ""
