class_name HllMechSuction
extends HllBossMechanic
## Vacuum Wraith. Its bag fills with the damage it deals, and it heals half of it back.
## A full bag bursts as a surge. A team combo on the weak point pops the bag first.

const BURST_TAG: StringName = &"bag_burst"

var _bag: int = 0


func id() -> StringName:
	return &"suction"


func validate(def: HllBossDef) -> Array[String]:
	var out := HllBossMechanic.missing_params(def, [&"bag_cap"])
	out.append_array(HllBossMechanic.missing_tag(def, BURST_TAG))
	if not def.lines.has("bag_hint"):
		out.append("mechanic needs the line 'bag_hint'")
	return out


func on_start(_ctx: HllBossBattle) -> void:
	_bag = 0


func on_exposed(ctx: HllBossBattle) -> void:
	_bag = 0
	ctx.record(&"bag_emptied", &"", 0)


func on_round_end(ctx: HllBossBattle, events: Array[Dictionary]) -> void:
	if not events_of(events, &"surge").is_empty():
		_bag = 0
		return
	if ctx.exposed_this_round:
		return
	var taken := 0
	for event in events_of(events, &"damage"):
		if event["actor"] == ctx.boss_id() and event["target"] != ctx.boss_id():
			taken += int(event["amount"])
	_bag += taken
	var healed := ctx.heal_boss(taken / 2)
	if healed > 0:
		ctx.record(&"slurp", &"", healed)


func force(ctx: HllBossBattle, candidates: Array[HllBossMove]) -> HllBossMove:
	if _bag >= _cap(ctx) and not ctx.is_exposed():
		return HllBossMechanic.tagged(candidates, BURST_TAG)
	return null


func filter(_ctx: HllBossBattle, candidates: Array[HllBossMove]) -> Array[HllBossMove]:
	return HllBossMechanic.untagged(candidates, BURST_TAG)


func resolve(ctx: HllBossBattle, choice: HllBossMove) -> HllBossPlan:
	var plan := ctx.plan_for(choice)
	var hint := HllBossData.fill_named(ctx.line(&"bag_hint"), {"bag": "%d/%d" % [_bag, _cap(ctx)]})
	plan.label = "%s %s" % [plan.label, hint]
	return plan


func state() -> Dictionary:
	return {"bag": _bag}


func _cap(ctx: HllBossBattle) -> int:
	return HllBossScaling.count(
		int(ctx.param(&"bag_cap", 40.0)), ctx.size(), ctx.param(&"bag_cap_per_extra", 20.0)
	)
