class_name HllCampaignProgress
extends RefCounted
## The host's side of rewards and equipment (D080, D081): campaign-owned resource balances,
## the upgrades the household owns and the ids of the rewards already paid.
##
## Every payout carries a reward id (see HllProgressData.make_reward_id). A reward id pays
## once; asking again returns DUPLICATE and changes nothing, so a retry after a dropped
## message or a reconnect cannot pay twice. A lost or abandoned mission pays only what the
## data says and never takes anything away. Every refusal leaves the state unchanged.
## Resources the host does not own (stickers) are not stored here: they leave as one
## personal notice per actor, which that player's own file applies once.

const SAVE_VERSION: int = 1
const MAX_CLAIMS: int = 4096
const MAX_ACTORS: int = 16

var data: HllProgressData
var balances: Dictionary = {}
var upgrades: Array[StringName] = []
var claimed: Array[String] = []

var _claimed_set: Dictionary = {}


func _init(p_data: HllProgressData = null) -> void:
	data = p_data if p_data != null else HllProgressData.load_default()
	for resource in data.resources_owned_by(HllProgressData.OWNER_CAMPAIGN):
		balances[resource] = 0


## Pays the reward of one mission attempt. `actors` are the players who took part; each
## gets the personal part as a notice. The first outcome reported for a reward id is the
## one that counts.
func award(
	reward_id: String, mission: StringName, outcome: StringName, actors: Array[StringName]
) -> HllProgressResult:
	var refusal := _id_refusal(reward_id)
	if refusal == null:
		refusal = _content_refusal(reward_id, mission, outcome, actors)
	if refusal != null:
		return refusal
	return _pay(reward_id, data.grants_for(mission, outcome), _clean_actors(actors))


## Buys an upgrade from the shared balances. Atomic: nothing is spent unless it is bought.
func buy_upgrade(upgrade_id: StringName) -> HllProgressResult:
	if not data.has_upgrade(upgrade_id):
		return HllProgressResult.refuse(HllProgressResult.Status.UNKNOWN_UPGRADE, "unknown upgrade")
	if upgrades.has(upgrade_id):
		return HllProgressResult.refuse(HllProgressResult.Status.ALREADY_OWNED, "already owned")
	var entry := data.upgrade(upgrade_id)
	for required: StringName in entry["requires"]:
		if not upgrades.has(required):
			return HllProgressResult.refuse(
				HllProgressResult.Status.MISSING_REQUIREMENT, "needs %s first" % required
			)
	var cost: Dictionary = entry["cost"]
	for resource: StringName in cost:
		if balance(resource) < int(cost[resource]):
			return HllProgressResult.refuse(
				HllProgressResult.Status.INSUFFICIENT, "not enough %s" % resource
			)
	for resource: StringName in cost:
		balances[resource] = balance(resource) - int(cost[resource])
	upgrades.append(upgrade_id)
	return HllProgressResult.new()


func balance(resource: StringName) -> int:
	return int(balances.get(resource, 0))


func owns_upgrade(upgrade_id: StringName) -> bool:
	return upgrades.has(upgrade_id)


## True when an owned upgrade adds this function. Consumers ask this to decide what a
## party can do (battle: HllBattleEngine, household: HllHouseholdEngine).
func has_function(function_id: StringName) -> bool:
	for upgrade_id in upgrades:
		if data.upgrade_function(upgrade_id) == function_id:
			return true
	return false


func functions() -> Array[StringName]:
	var out: Array[StringName] = []
	for upgrade_id in upgrades:
		var function_id := data.upgrade_function(upgrade_id)
		if not out.has(function_id):
			out.append(function_id)
	return out


func has_claimed(reward_id: String) -> bool:
	return _claimed_set.has(reward_id)


## Ends a generation's ledger: balances and paid ids start again (reward ids carry the
## generation, so an old id can never match a new one). Upgrades stay.
func clear_for_next_generation(keep_upgrades: bool) -> void:
	for resource in balances:
		balances[resource] = 0
	claimed.clear()
	_claimed_set.clear()
	if not keep_upgrades:
		upgrades.clear()


func to_dict() -> Dictionary:
	var counts: Dictionary = {}
	for resource: StringName in balances:
		counts[resource] = balance(resource)
	return {
		"version": SAVE_VERSION,
		"balances": counts,
		"upgrades": upgrades.duplicate(),
		"claimed": claimed.duplicate(),
	}


## Builds the state from a dictionary that passed `schema`. Unknown upgrade ids and
## resources are refused by `problem_with`, which callers run first.
static func from_dict(raw: Dictionary, p_data: HllProgressData = null) -> HllCampaignProgress:
	var progress := HllCampaignProgress.new(p_data)
	for resource: Variant in raw["balances"]:
		progress.balances[StringName(resource)] = int(raw["balances"][resource])
	for upgrade_id: Variant in raw["upgrades"]:
		progress.upgrades.append(StringName(upgrade_id))
	for reward_id: Variant in raw["claimed"]:
		progress.claimed.append(String(reward_id))
		progress._claimed_set[String(reward_id)] = true
	return progress


## What a saved section may hold, checked against the reward data: "" or the first problem.
static func problem_with(raw: Dictionary, p_data: HllProgressData = null) -> String:
	var known := p_data if p_data != null else HllProgressData.load_default()
	var shape := HllSchema.validate(raw, schema())
	if not shape.is_empty():
		return shape
	for resource: String in raw["balances"]:
		var id := StringName(resource)
		if known.owner_of(id) != HllProgressData.OWNER_CAMPAIGN:
			return "balance of %s is not a campaign resource" % resource
		if int(raw["balances"][resource]) > known.cap_of(id):
			return "balance of %s is over its cap" % resource
	for upgrade_id: String in raw["upgrades"]:
		if not known.has_upgrade(StringName(upgrade_id)):
			return "unknown upgrade %s" % upgrade_id
	if (raw["upgrades"] as Array).size() != _distinct(raw["upgrades"] as Array):
		return "an upgrade is listed twice"
	if (raw["claimed"] as Array).size() != _distinct(raw["claimed"] as Array):
		return "a reward is listed twice"
	return ""


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["balances", "upgrades", "claimed"],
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
			"upgrades":
			{
				"type": "array",
				"max": 64,
				"items": {"type": "string", "pattern": HllProgressData.ID_PATTERN},
			},
			"claimed":
			{
				"type": "array",
				"max": MAX_CLAIMS,
				"items": {"type": "string", "max": 96},
			},
		},
	}


static func empty_dict() -> Dictionary:
	return HllCampaignProgress.new().to_dict()


static func _distinct(items: Array) -> int:
	var seen: Dictionary = {}
	for item: Variant in items:
		seen[item] = true
	return seen.size()


func _id_refusal(reward_id: String) -> HllProgressResult:
	if not HllProgressData.is_reward_id(reward_id):
		return HllProgressResult.refuse(HllProgressResult.Status.INVALID, "bad reward id")
	if _claimed_set.has(reward_id):
		var again := HllProgressResult.refuse(
			HllProgressResult.Status.DUPLICATE, "already paid", reward_id
		)
		again.duplicate = true
		return again
	if claimed.size() >= MAX_CLAIMS:
		return HllProgressResult.refuse(
			HllProgressResult.Status.LEDGER_FULL, "too many rewards paid", reward_id
		)
	return null


func _content_refusal(
	reward_id: String, mission: StringName, outcome: StringName, actors: Array[StringName]
) -> HllProgressResult:
	if not data.has_mission(mission):
		return HllProgressResult.refuse(
			HllProgressResult.Status.UNKNOWN_MISSION, "unknown mission", reward_id
		)
	if not data.has_outcome(mission, outcome):
		return HllProgressResult.refuse(
			HllProgressResult.Status.UNKNOWN_OUTCOME, "unknown outcome", reward_id
		)
	if _clean_actors(actors).size() != actors.size():
		return HllProgressResult.refuse(
			HllProgressResult.Status.INVALID, "bad or repeated actor", reward_id
		)
	return null


func _pay(reward_id: String, grants: Dictionary, actors: Array[StringName]) -> HllProgressResult:
	var result := HllProgressResult.new()
	result.reward_id = reward_id
	for resource: StringName in grants:
		var amount := int(grants[resource])
		if data.owner_of(resource) == HllProgressData.OWNER_CAMPAIGN:
			var room := data.cap_of(resource) - balance(resource)
			var added := mini(amount, maxi(room, 0))
			balances[resource] = balance(resource) + added
			if added > 0:
				result.granted[resource] = added
			if added < amount:
				result.clipped[resource] = amount - added
		else:
			for actor in actors:
				var notice := _notice_for(result, actor, reward_id)
				(notice["grants"] as Dictionary)[String(resource)] = amount
	claimed.append(reward_id)
	_claimed_set[reward_id] = true
	return result


func _notice_for(result: HllProgressResult, actor: StringName, reward_id: String) -> Dictionary:
	for notice in result.notices:
		if notice["actor"] == String(actor):
			return notice
	var made := {"reward_id": reward_id, "actor": String(actor), "grants": {}}
	result.notices.append(made)
	return made


static func _clean_actors(actors: Array[StringName]) -> Array[StringName]:
	var out: Array[StringName] = []
	var pattern := RegEx.create_from_string(HllProgressData.ID_PATTERN)
	for actor in actors:
		if out.size() < MAX_ACTORS and not out.has(actor) and pattern.search(String(actor)) != null:
			out.append(actor)
	return out
