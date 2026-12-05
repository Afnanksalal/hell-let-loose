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


## The enemy's announced action as a sentence, from the view of a battle.
static func intent_text(view: Dictionary, enemy: HllEnemy, locale: HllLocale) -> String:
	var intent: Dictionary = view.get("intent", {})
	if intent.is_empty() or enemy == null:
		return ""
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
