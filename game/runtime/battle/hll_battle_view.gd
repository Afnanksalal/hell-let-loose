class_name HllBattleView
extends RefCounted
## What the stage and the other peers see of an engine: plain values only, no
## engine references. The host builds one after every change and sends it to
## clients, who draw it. Intent text is made from data here, with the localized
## names, so each peer shows it in its own language.
##
## {actors: {id: {id, name, side, hp, max_hp, statuses, weakness, downed,
## downed_rounds, away}}, order: [ids, enemy last], outcome, round, guarded,
## guard_open_rounds, intent: {kind, move, target, staggered}}


static func build(engine: HllBattleEngine) -> Dictionary:
	var actors := {}
	var order: Array[StringName] = []
	for id in engine.party_ids():
		order.append(id)
	order.append(engine.enemy_id)
	for id in order:
		var member := engine.fighter(id)
		actors[id] = {
			"id": id,
			"name": member.display_name,
			"side": member.side,
			"hp": member.hp,
			"max_hp": member.max_hp,
			"statuses": member.statuses.duplicate(),
			"weakness": member.weakness,
			"downed": member.downed,
			"downed_rounds": member.downed_rounds,
			"away": member.away,
		}
	var plan := engine.intent
	return {
		"actors": actors,
		"order": order,
		"outcome": engine.outcome,
		"round": engine.round_number,
		"guarded": engine.is_guarded(),
		"guard_open_rounds": engine.guard_open_rounds(),
		"intent":
		(
			{
				"kind": plan.kind,
				"move": plan.move_id,
				"target": plan.target_id,
				"staggered": plan.staggered,
			}
			if plan != null
			else {}
		),
	}


## The same view from what the host replicates (the `battle` domain of HllNetBattle), for a
## peer that has no engine. `names` maps each party id to its display name in party order;
## the enemy's name and weakness come from `enemy`.
static func from_replica(replica: Dictionary, names: Dictionary, enemy: HllEnemy) -> Dictionary:
	var fighters: Dictionary = replica["fighters"]
	var actors := {}
	var order: Array[StringName] = []
	for raw_id: Variant in names:
		var id := StringName(raw_id)
		if fighters.has(id):
			order.append(id)
	order.append(enemy.id)
	for id in order:
		var fighter: Dictionary = fighters[id]
		var is_enemy := StringName(fighter["side"]) == &"enemy"
		actors[id] = {
			"id": id,
			"name": enemy.display_name if is_enemy else String(names[id]),
			"side": StringName(fighter["side"]),
			"hp": int(fighter["hp"]),
			"max_hp": int(fighter["max_hp"]),
			"statuses": (fighter["statuses"] as Dictionary).duplicate(),
			"weakness": enemy.weakness if is_enemy else &"",
			"downed": bool(fighter["downed"]),
			"downed_rounds": int(fighter["downed_rounds"]),
			"away": bool(fighter["away"]),
		}
	var plan: Dictionary = replica["intent"]
	return {
		"actors": actors,
		"order": order,
		"outcome": StringName(replica["outcome"]),
		"round": int(replica["round"]),
		"guarded": bool(replica["guarded"]),
		"guard_open_rounds": int(replica["guard_open_rounds"]),
		"intent":
		(
			{
				"kind": int(plan["kind"]),
				"move": StringName(plan["move"]),
				"target": StringName(plan["target"]),
				"staggered": bool(plan["staggered"]),
			}
			if not plan.is_empty()
			else {}
		),
	}


## The enemy move whose chart the party defends this round, from an intent as the view
## holds it. A surge uses the enemy's first move; an enemy that only buffs itself needs no
## defense, and then this returns null. A boss fight passes its `foe`, which knows the boss's own
## moves.
static func defense_move(intent: Dictionary, enemy: HllEnemy, foe: HllFoe = null) -> HllMove:
	if intent.is_empty() or enemy == null:
		return null
	if int(intent["kind"]) == HllBattleIntent.Kind.SURGE:
		return enemy.moves[0] if not enemy.moves.is_empty() else null
	var planned := (
		foe.move(StringName(intent["move"]))
		if foe != null
		else HllBattleData.move(StringName(intent["move"]))
	)
	if planned == null or planned.target == HllMove.Target.SELF:
		return null
	return planned


## The enemy's announced action as a sentence, from the view of a battle.
static func intent_text(
	view: Dictionary, enemy: HllEnemy, locale: HllLocale, foe: HllFoe = null
) -> String:
	var intent: Dictionary = view.get("intent", {})
	if intent.is_empty() or enemy == null:
		return ""
	if foe != null and foe.is_boss():
		return foe.intent_text(view, locale)
	if int(intent["kind"]) == HllBattleIntent.Kind.SURGE:
		var surge := locale.text(
			HllRegistry.loc_key(HllContent.KIND_ENEMY, enemy.id, "surge_name"), enemy.surge_name
		)
		if bool(intent["staggered"]):
			return _template(locale, "battle.intent.staggered") % surge
		return _template(locale, "battle.intent.surge") % surge
	var move := HllBattleData.move(StringName(intent["move"]))
	if move == null:
		return ""
	var move_name := locale.text(
		HllRegistry.loc_key(HllContent.KIND_MOVE, move.id, "name"), move.display_name
	)
	var target := StringName(intent["target"])
	if target == enemy.id:
		return _template(locale, "battle.intent.self") % move_name
	var target_name := String(view["actors"][target]["name"]) if view["actors"].has(target) else ""
	return _template(locale, "battle.intent.attack") % [move_name, target_name]


static func _template(locale: HllLocale, key: String) -> String:
	return locale.text(key, String(HllContent.UI_TEXTS[key]))
