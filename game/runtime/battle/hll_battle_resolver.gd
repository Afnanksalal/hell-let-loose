class_name HllBattleResolver
extends RefCounted
## Pure battle rules. Every function takes a state dictionary and returns a new
## one plus events. Nothing here touches nodes or the clock.
##
## State: {actors: {id: {id, name, side, hp, max_hp, statuses: {id: turns}, weakness}},
## order: [ids], cursor: int, round: int, outcome: StringName}

const DMG_MIN := 0.4
const DMG_MAX := 1.5
## Damage multiplier on a defended enemy move at 0 and at 1 defense accuracy.
const DEFEND_WORST := 1.3
const DEFEND_BEST := 0.2
const CRIT_MULT := 1.5
const WEAK_MULT := 1.5
## Below this accuracy a buff or debuff fizzles.
const MIN_STATUS_ACCURACY := 0.25
## Each point of defense accuracy cuts the odds of a status landing by this much.
const DEFEND_STATUS_CUT := 0.75
## A move whose mem_<id> quality is below this is forgotten.
const FORGOTTEN_BELOW := 0.2


static func make_state(party: Array, enemy: HllEnemy) -> Dictionary:
	var actors := {}
	var order: Array = []
	for member: Dictionary in party:
		var id: StringName = member["id"]
		var max_hp := int(member.get("max_hp", 60))
		actors[id] = _actor(id, str(member.get("name", id)), &"party", max_hp, &"")
		order.append(id)
	actors[enemy.id] = _actor(enemy.id, enemy.display_name, &"enemy", enemy.hp, enemy.weakness)
	order.append(enemy.id)
	return {"actors": actors, "order": order, "cursor": -1, "round": 0, "outcome": &""}


static func damage_for(power: float, accuracy: float) -> float:
	return power * lerpf(DMG_MIN, DMG_MAX, clampf(accuracy, 0.0, 1.0))


static func defended_scale(accuracy: float) -> float:
	return lerpf(DEFEND_WORST, DEFEND_BEST, clampf(accuracy, 0.0, 1.0))


static func outcome(state: Dictionary) -> StringName:
	var enemy_alive := false
	var party_alive := false
	for id: StringName in state["actors"]:
		var actor: Dictionary = state["actors"][id]
		if actor["hp"] <= 0:
			continue
		if actor["side"] == &"enemy":
			enemy_alive = true
		else:
			party_alive = true
	if not enemy_alive:
		return &"won"
	if not party_alive:
		return &"lost"
	return &""


static func is_forgotten(campaign: CampaignState, move_id: StringName) -> bool:
	return float(campaign.get_q(StringName("mem_%s" % move_id), 1.0)) < FORGOTTEN_BELOW


static func usable_moves(moves: Array, campaign: CampaignState) -> Array[HllMove]:
	var usable: Array[HllMove] = []
	for move: HllMove in moves:
		if not is_forgotten(campaign, move.id):
			usable.append(move)
	return usable


## Picks the next living actor. Returns {state, events, actor_id}; actor_id is
## empty when the battle is over.
static func advance(state: Dictionary) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	s["outcome"] = outcome(s)
	if s["outcome"] != &"":
		return {"state": s, "events": [], "actor_id": &""}
	var order: Array = s["order"]
	for _i in order.size():
		s["cursor"] = (int(s["cursor"]) + 1) % order.size()
		if s["cursor"] == 0:
			s["round"] = int(s["round"]) + 1
		var id: StringName = order[s["cursor"]]
		if s["actors"][id]["hp"] > 0:
			return {"state": s, "events": [], "actor_id": id}
	return {"state": s, "events": [], "actor_id": &""}


## Start-of-turn upkeep: per-turn status effects, then the turn counter ticks.
static func begin_turn(state: Dictionary, actor_id: StringName, defs: Dictionary) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	var events: Array[Dictionary] = []
	var actor: Dictionary = s["actors"][actor_id]
	for sid: StringName in actor["statuses"].keys():
		var def: HllStatus = defs[sid]
		if def.per_turn_damage > 0:
			actor["hp"] = maxi(0, actor["hp"] - def.per_turn_damage)
			events.append(_ev(&"tick_damage", actor_id, actor_id, def.per_turn_damage, sid))
		if def.per_turn_heal > 0:
			var healed := mini(def.per_turn_heal, actor["max_hp"] - actor["hp"])
			actor["hp"] += healed
			events.append(_ev(&"tick_heal", actor_id, actor_id, healed, sid))
		actor["statuses"][sid] -= 1
		if actor["statuses"][sid] <= 0:
			actor["statuses"].erase(sid)
			events.append(_ev(&"status_expired", actor_id, actor_id, 0, sid))
	if actor["hp"] <= 0:
		events.append(_ev(&"downed", actor_id, actor_id, 0, &""))
	s["outcome"] = outcome(s)
	return {"state": s, "events": events}


## options: defended (bool), crit (bool), rng (RandomNumberGenerator).
## `accuracy` is the attacker's accuracy, or the defender's when `defended`.
static func resolve_move(
	state: Dictionary,
	actor_id: StringName,
	target_id: StringName,
	move: HllMove,
	accuracy: float,
	defs: Dictionary,
	options: Dictionary = {}
) -> Dictionary:
	var s: Dictionary = state.duplicate(true)
	var events: Array[Dictionary] = []
	var actor: Dictionary = s["actors"][actor_id]
	var target: Dictionary = s["actors"][target_id]
	var defended: bool = options.get("defended", false)
	var crit: bool = options.get("crit", false) and not defended
	var rng: RandomNumberGenerator = options.get("rng", null)
	events.append(_ev(&"move_used", actor_id, target_id, 0, move.id))
	if move.kind == HllMove.Kind.ATTACK:
		var scale := defended_scale(accuracy) if defended else damage_for(1.0, accuracy)
		var amount := move.power * scale
		amount *= _mult(actor, defs, "damage_out_mult") * _mult(target, defs, "damage_in_mult")
		if target["weakness"] == move.id:
			amount *= WEAK_MULT
			events.append(_ev(&"weakness", actor_id, target_id, 0, move.id))
		if crit:
			amount *= CRIT_MULT
			events.append(_ev(&"crit", actor_id, target_id, 0, move.id))
		var dealt := mini(maxi(1, roundi(amount)), target["hp"])
		target["hp"] -= dealt
		events.append(_ev(&"damage", actor_id, target_id, dealt, move.id))
		if target["hp"] <= 0:
			events.append(_ev(&"downed", actor_id, target_id, 0, move.id))
	elif move.kind == HllMove.Kind.HEAL:
		var raw := roundi(damage_for(move.power, accuracy))
		var healed := mini(raw, target["max_hp"] - target["hp"])
		target["hp"] += healed
		events.append(_ev(&"heal", actor_id, target_id, healed, move.id))
	_apply_status(target, actor_id, target_id, move, accuracy, defended, rng, defs, events)
	s["outcome"] = outcome(s)
	return {"state": s, "events": events}


## Who a move aims at. Enemies pick a random living baby when given an rng.
static func pick_target(
	state: Dictionary, actor_id: StringName, move: HllMove, rng: RandomNumberGenerator = null
) -> StringName:
	var actors: Dictionary = state["actors"]
	var side: StringName = actors[actor_id]["side"]
	if move.target == HllMove.Target.SELF:
		return actor_id
	var want_same := move.target == HllMove.Target.ALLY
	var pool: Array[StringName] = []
	for id: StringName in state["order"]:
		var other: Dictionary = actors[id]
		if other["hp"] > 0 and (other["side"] == side) == want_same:
			pool.append(id)
	if pool.is_empty():
		return actor_id
	if want_same or rng == null:
		pool.sort_custom(
			func(a: StringName, b: StringName) -> bool: return _ratio(actors[a]) < _ratio(actors[b])
		)
		return pool[0]
	return pool[rng.randi_range(0, pool.size() - 1)]


static func _apply_status(
	target: Dictionary,
	actor_id: StringName,
	target_id: StringName,
	move: HllMove,
	accuracy: float,
	defended: bool,
	rng: RandomNumberGenerator,
	defs: Dictionary,
	events: Array[Dictionary]
) -> void:
	if move.status_id == &"" or move.status_chance <= 0.0 or target["hp"] <= 0:
		return
	var chance := move.status_chance
	if defended:
		chance *= 1.0 - accuracy * DEFEND_STATUS_CUT
	elif accuracy < MIN_STATUS_ACCURACY:
		return
	var roll := rng.randf() if rng != null else 0.0
	if roll >= chance:
		return
	var def: HllStatus = defs[move.status_id]
	target["statuses"][move.status_id] = def.turns
	events.append(_ev(&"status_applied", actor_id, target_id, def.turns, move.status_id))


static func _mult(actor: Dictionary, defs: Dictionary, field: String) -> float:
	var total := 1.0
	for sid: StringName in actor["statuses"]:
		total *= float(defs[sid].get(field))
	return total


static func _ratio(actor: Dictionary) -> float:
	return float(actor["hp"]) / float(actor["max_hp"])


static func _actor(
	id: StringName, nm: String, side: StringName, hp: int, weak: StringName
) -> Dictionary:
	return {
		"id": id,
		"name": nm,
		"side": side,
		"hp": hp,
		"max_hp": hp,
		"statuses": {},
		"weakness": weak,
	}


static func _ev(
	type: StringName, actor: StringName, target: StringName, amount: int, ref: StringName
) -> Dictionary:
	return {"type": type, "actor": actor, "target": target, "amount": amount, "ref": ref}
