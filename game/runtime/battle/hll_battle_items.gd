class_name HllBattleItems
extends RefCounted
## Battle items held in the game's HllItemLedger. The warm bottle wakes a downed
## baby. Using one goes through the ledger first (it is consumed once, and a
## repeated request id changes nothing), then the engine revives the baby.

const KIND: StringName = &"warm_bottle"
const SPOT: StringName = &"nursery"
const ID_PREFIX := "bottle_"


## A ledger that knows the battle item kind and its home spot.
static func new_ledger() -> HllItemLedger:
	var ledger := HllItemLedger.new()
	define(ledger)
	return ledger


## Declares the kind and the spot. Returns "" or the problem.
static func define(ledger: HllItemLedger) -> String:
	var kind := HllItemLedger.Kind.new()
	kind.id = KIND
	kind.consumable = true
	kind.usable_phases = [Phase.Id.NIGHT]
	var problem := ledger.define_kind(kind)
	if not problem.is_empty():
		return problem
	return ledger.add_spot(SPOT)


## Seats the party in the ledger and gives every baby that holds no bottle a new
## one for this night. Returns the problems met ("" entries are never added).
static func restock(ledger: HllItemLedger, party_ids: Array[StringName], day: int) -> Array[String]:
	var problems: Array[String] = []
	for id in party_ids:
		if not ledger.has_actor(id):
			var seated := ledger.add_actor(id)
			if not seated.is_empty():
				problems.append("%s: %s" % [id, seated])
				continue
		if bottle_of(ledger, id) != &"":
			continue
		# A bottle of this baby that lies about (a loaded save puts down what a baby the
		# household does not seat was holding) is picked up again, so a reload never makes one.
		var lying := _lying_bottle(ledger, id)
		if lying != &"":
			var again := ledger.pick_up(id, lying, 0.0, StringName("restock_%s_%d" % [lying, day]))
			if again.ok():
				continue
		var item := StringName("%s%s_%d" % [ID_PREFIX, id, day])
		var added := ledger.add_item(item, KIND, SPOT)
		if added.is_empty():
			var taken := ledger.pick_up(id, item, 0.0, StringName("stock_%s" % item))
			if not taken.ok():
				problems.append("%s: %s" % [item, taken.reason])
		else:
			problems.append("%s: %s" % [item, added])
	return problems


## The bottle a baby holds, or &"".
static func bottle_of(ledger: HllItemLedger, actor: StringName) -> StringName:
	for item in ledger.held_by(actor):
		if ledger.kind_of(item) == KIND:
			return item
	return &""


## An unused bottle stocked for `actor` that nobody holds, or &"". The lowest id first.
static func _lying_bottle(ledger: HllItemLedger, actor: StringName) -> StringName:
	var prefix := "%s%s_" % [ID_PREFIX, actor]
	var found: Array[StringName] = []
	for item in ledger.item_ids():
		if (
			String(item).begins_with(prefix)
			and ledger.kind_of(item) == KIND
			and ledger.holder_of(item) == &""
			and not ledger.is_gone(item)
		):
			found.append(item)
	found.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return found[0] if not found.is_empty() else &""


## Uses the actor's bottle on a downed baby. The engine is asked first, so a
## refused revive never spends the bottle. Returns "" or the reason it failed.
static func revive(
	ledger: HllItemLedger,
	engine: HllBattleEngine,
	actor: StringName,
	target: StringName,
	request_id: StringName
) -> String:
	var item := bottle_of(ledger, actor)
	if item == &"":
		return "no bottle"
	var refusal := engine.revive_refusal(actor, target)
	if refusal != &"":
		return String(refusal)
	var used := ledger.use(actor, item, 0.0, Phase.Id.NIGHT, request_id)
	if not used.ok():
		return used.reason
	if used.duplicate:
		return "repeated request"
	var receipt := engine.revive_with_item(actor, target, item)
	return "" if receipt.accepted else String(receipt.reason)
