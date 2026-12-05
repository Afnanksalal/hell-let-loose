class_name HllMechLampCycle
extends HllBossMechanic
## Dentist Phantom. His exam lamp switches on and off. While it is on its glare makes his
## guard heavy and he drills. While it is off he flosses and the guard is down, so the
## party should wait out the glare and strike in the dark. A team combo on the weak
## point smashes the lamp for a round.

const ON_TAG: StringName = &"lamp_on"
const OFF_TAG: StringName = &"lamp_off"

var _lamp_on: bool = true
var _broken_rounds: int = 0


func id() -> StringName:
	return &"lamp_cycle"


func validate(def: HllBossDef) -> Array[String]:
	var out := HllBossMechanic.missing_tag(def, ON_TAG)
	out.append_array(HllBossMechanic.missing_tag(def, OFF_TAG))
	out.append_array(HllBossMechanic.missing_params(def, [&"lamp_guard"]))
	if not def.lines.has("lamp_on") or not def.lines.has("lamp_off"):
		out.append("mechanic needs the lines 'lamp_on' and 'lamp_off'")
	return out


func on_start(ctx: HllBossBattle) -> void:
	_apply_lamp(ctx)


func on_phase(ctx: HllBossBattle) -> void:
	_apply_lamp(ctx)


func on_exposed(ctx: HllBossBattle) -> void:
	_broken_rounds = 1
	ctx.record(&"lamp_smashed", &"", 0)


func on_round_end(ctx: HllBossBattle, _events: Array[Dictionary]) -> void:
	if _broken_rounds > 0 and not ctx.exposed_this_round:
		_broken_rounds -= 1
	_apply_lamp(ctx)


func filter(_ctx: HllBossBattle, candidates: Array[HllBossMove]) -> Array[HllBossMove]:
	var wanted := ON_TAG if _lamp_on else OFF_TAG
	var out: Array[HllBossMove] = []
	for boss_move in candidates:
		if boss_move.tag == wanted:
			out.append(boss_move)
	return out if not out.is_empty() else candidates


func resolve(ctx: HllBossBattle, choice: HllBossMove) -> HllBossPlan:
	var plan := ctx.plan_for(choice)
	plan.label = "%s %s" % [plan.label, ctx.line(&"lamp_on" if _lamp_on else &"lamp_off")]
	return plan


func state() -> Dictionary:
	return {"lamp_on": _lamp_on, "broken": _broken_rounds}


func _apply_lamp(ctx: HllBossBattle) -> void:
	var on_rounds := maxi(1, int(ctx.param(&"on_rounds", 1.0)))
	var off_rounds := maxi(1, int(ctx.param(&"off_rounds", 1.0)))
	var position := (ctx.engine.round_number - 1) % (on_rounds + off_rounds)
	_lamp_on = position < on_rounds and _broken_rounds == 0
	ctx.set_guard(ctx.param(&"lamp_guard", 0.3) if _lamp_on else 1.0)
