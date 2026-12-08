class_name HllItemHost
extends RefCounted
## The host's front door for items (D148). Clients may only ask to craft, open a crate or
## discard an item; the host drops rewards itself (`report_reward`). A request is checked
## for shape, size, phase and rate before it runs, a request id is handled once per player
## (a repeat gets the stored verdict, also after a reconnect), and a refusal changes
## nothing.
##
## A request is one of
##   {"request_id": int, "kind": "craft", "verb": String, "ingredients": [String, ...]}
##   {"request_id": int, "kind": "open_crate"}
##   {"request_id": int, "kind": "discard", "uid": String}
##   {"request_id": int, "kind": "equip" or "unequip", "uid": String}
## Discarding gives half the parts of the item back (D228): half of the ingredients of the recipe
## that made it, or half of the toy parts the crate cost. Skills are equipped in 3 slots.

const KIND_CRAFT: String = "craft"
const KIND_CRATE: String = "open_crate"
const KIND_DISCARD: String = "discard"
const KIND_EQUIP: String = "equip"
const KIND_UNEQUIP: String = "unequip"
const PHASES: Array[Phase.Id] = [Phase.Id.DAY, Phase.Id.SUNSET]
const MAX_REQUEST_ID: int = 2147483647
const MAX_INGREDIENTS: int = 4
const MAX_ID_LENGTH: int = 64

var section: HllItemSection
var progress: HllCampaignProgress
var crafting: HllItemCrafting
var grants: HllItemGrants
var requests: HllRequestBook = HllRequestBook.new()
var limiter: HllRateLimiter = HllRateLimiter.new(6.0, 1.0)


func _init(
	p_section: HllItemSection, p_progress: HllCampaignProgress, p_generator: HllItemGenerator
) -> void:
	section = p_section
	progress = p_progress
	crafting = HllItemCrafting.new(p_generator)
	grants = HllItemGrants.new(p_generator)


## Turns a reward the host just paid into drops. See HllItemGrants.on_reward.
func report_reward(reward: HllProgressResult, outcome: StringName, stage: int) -> HllItemResult:
	return grants.on_reward(section, reward, outcome, stage)


## One client request. `player_id` is the session player (stable across reconnects) and
## `stage` the age stage of the household's current party (the youngest, D085).
func handle(
	player_id: int, request: Variant, phase: Phase.Id, now_msec: int, stage: int
) -> HllItemResult:
	var shape := _shape_problem(request)
	if not shape.is_empty():
		return HllItemResult.refuse(HllItemResult.Status.INVALID, shape)
	var body: Dictionary = request
	var request_id: int = body["request_id"]
	var stored := requests.recall(player_id, request_id)
	if not stored.is_empty():
		return _replay(stored)
	if not limiter.allow(player_id, now_msec):
		return HllItemResult.refuse(HllItemResult.Status.RATE_LIMITED, "too many requests")
	if not PHASES.has(phase):
		return _remembered(
			player_id, request_id, HllItemResult.refuse(HllItemResult.Status.WRONG_PHASE, "not now")
		)
	var result: HllItemResult
	match body["kind"]:
		KIND_CRAFT:
			result = crafting.craft(
				section,
				StringName(body["verb"] as String),
				_ids(body["ingredients"] as Array),
				stage
			)
		KIND_CRATE:
			result = grants.open_crate(section, progress, stage)
		KIND_EQUIP, KIND_UNEQUIP:
			result = _equip(body["uid"] as String, body["kind"] == KIND_EQUIP)
		_:
			result = _discard(body["uid"] as String)
	return _remembered(player_id, request_id, result)


func _discard(uid: String) -> HllItemResult:
	var found := section.item(uid)
	if found == null:
		return HllItemResult.refuse(HllItemResult.Status.UNKNOWN_ITEM, "no such item")
	if found.is_heirloom():
		return HllItemResult.refuse(HllItemResult.Status.LOCKED, "an heirloom is never thrown away")
	var gone := section.remove_item(uid)
	var result := HllItemResult.new()
	result.outcome = HllItemResult.Outcome.DISCARDED
	result.items.append(gone)
	_refund(gone, result)
	return result


func _equip(uid: String, on: bool) -> HllItemResult:
	var found := section.item(uid)
	if found == null:
		return HllItemResult.refuse(HllItemResult.Status.UNKNOWN_ITEM, "no such item")
	var changed := _put_on(found) if on else section.equipped.has(uid)
	if not on and changed:
		section.equipped.erase(uid)
	if not changed:
		return HllItemResult.refuse(
			HllItemResult.Status.LOCKED,
			"only a skill that fits a free slot can be equipped" if on else "not equipped"
		)
	var result := HllItemResult.new()
	result.outcome = HllItemResult.Outcome.EQUIPPED if on else HllItemResult.Outcome.UNEQUIPPED
	result.items.append(found)
	return result


## Puts an owned skill in a free slot of the SKILL_SLOTS (D228). False for an item that is not
## a skill, one already equipped, or full slots.
func _put_on(found: HllGeneratedItem) -> bool:
	if found.kind != &"skill" or section.equipped.has(found.uid):
		return false
	if section.equipped.size() >= HllItemSection.SKILL_SLOTS:
		return false
	section.equipped.append(found.uid)
	return true


## Gives half the parts of a discarded item back: the ingredients of its recipe go to the
## section, the toy parts of its crate go back to the balance. A reward drop has no parts.
func _refund(gone: HllGeneratedItem, result: HllItemResult) -> void:
	if gone.origin.begins_with("craft:"):
		var recipe := (
			HllItemCatalog.shared().part(
				HllItemContent.KIND_RECIPE, StringName(gone.origin.trim_prefix("craft:"))
			)
			as HllRecipe
		)
		if recipe == null:
			return
		var parts: Array = Array(recipe.inputs)
		parts.sort()
		for i in parts.size() / 2:
			var id := StringName(parts[i] as String)
			var kept := section.add_ingredient(id, 1)
			result.ingredients[id] = int(result.ingredients.get(id, 0)) + kept
	elif gone.origin.begins_with("crate:"):
		var cost := grants.tables.crate_cost()
		for resource: StringName in cost:
			var back := int(cost[resource]) / 2
			progress.balances[resource] = progress.balance(resource) + back
			result.ingredients[resource] = back


func _remembered(player_id: int, request_id: int, result: HllItemResult) -> HllItemResult:
	requests.remember(player_id, request_id, result.to_verdict())
	return result


func _replay(stored: Dictionary) -> HllItemResult:
	if not stored.has("status"):
		return HllItemResult.refuse(
			HllItemResult.Status.INVALID, String(stored.get("reason", "stale request id"))
		)
	var again := HllItemResult.new()
	again.status = int(stored["status"]) as HllItemResult.Status
	again.outcome = int(stored["outcome"]) as HllItemResult.Outcome
	again.message = String(stored.get("reason", ""))
	again.text = String(stored.get("text", ""))
	again.recipe_id = StringName(String(stored.get("recipe", "")))
	again.duplicate = true
	return again


static func _ids(raw: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Variant in raw:
		out.append(StringName(entry as String))
	return out


static func _shape_problem(request: Variant) -> String:
	if not request is Dictionary:
		return "request is not a dictionary"
	var body: Dictionary = request
	var request_id: Variant = body.get("request_id")
	if not request_id is int or int(request_id) < 1 or int(request_id) > MAX_REQUEST_ID:
		return "bad request id"
	var kind: Variant = body.get("kind")
	if not kind is String:
		return "unknown request kind"
	match kind:
		KIND_CRAFT:
			return _craft_problem(body)
		KIND_CRATE:
			return "" if body.size() == 2 else "request has the wrong fields"
		KIND_DISCARD, KIND_EQUIP, KIND_UNEQUIP:
			if body.size() != 3:
				return "request has the wrong fields"
			return "" if _is_id(body.get("uid"), HllGeneratedItem.UID_PATTERN) else "bad item id"
	return "unknown request kind"


static func _craft_problem(body: Dictionary) -> String:
	if body.size() != 4:
		return "request has the wrong fields"
	if not _is_id(body.get("verb"), HllItemTables.ID_PATTERN):
		return "bad verb"
	var list: Variant = body.get("ingredients")
	if not list is Array or (list as Array).is_empty() or (list as Array).size() > MAX_INGREDIENTS:
		return "bad ingredient list"
	for entry: Variant in list:
		if not _is_id(entry, HllItemTables.ID_PATTERN):
			return "bad ingredient id"
	return ""


static func _is_id(value: Variant, pattern: String) -> bool:
	if not value is String or (value as String).length() > MAX_ID_LENGTH:
		return false
	return RegEx.create_from_string(pattern).search(value as String) != null
