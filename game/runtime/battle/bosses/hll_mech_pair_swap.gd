class_name HllMechPairSwap
extends HllBossMechanic
## Sock Monster, Mismatched. It is two socks in a trench coat and only one is out at a
## time. The sock that is out has its own weakness, and they swap every round, so the
## party must read the hint and change moves instead of spamming one.

var _alt_out: bool = false


func id() -> StringName:
	return &"pair_swap"


func validate(def: HllBossDef) -> Array[String]:
	var out: Array[String] = []
	for phase in def.phases:
		var alt := StringName(String(phase.params.get("alt_weakness", "")))
		if alt == &"" or alt == phase.weakness:
			out.append("mechanic needs a different alt_weakness in phase '%s'" % phase.id)
	if not def.lines.has("swap_hint"):
		out.append("mechanic needs the line 'swap_hint'")
	return out


func on_phase(ctx: HllBossBattle) -> void:
	_alt_out = false
	_apply(ctx)


func on_round_end(ctx: HllBossBattle, _events: Array[Dictionary]) -> void:
	_alt_out = not _alt_out
	_apply(ctx)
	ctx.record(&"swap", _weakness(ctx), 0)


func resolve(ctx: HllBossBattle, choice: HllBossMove) -> HllBossPlan:
	var plan := ctx.plan_for(choice)
	var hint := HllBossData.fill_named(
		ctx.line(&"swap_hint"), {"move": ctx.move_name(_weakness(ctx))}
	)
	plan.label = "%s %s" % [plan.label, hint]
	return plan


func state() -> Dictionary:
	return {"alt_out": _alt_out}


func _weakness(ctx: HllBossBattle) -> StringName:
	var phase := ctx.current_phase()
	if _alt_out:
		return StringName(String(phase.params["alt_weakness"]))
	return phase.weakness


func _apply(ctx: HllBossBattle) -> void:
	ctx.set_weakness(_weakness(ctx))
