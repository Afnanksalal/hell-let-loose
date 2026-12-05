class_name HllMechSwarm
extends HllBossMechanic
## Dust Bunny Swarm Queen. A swarm of bunnies grows around her every round and thickens
## her guard. Bunnies sneeze on the babies. Hitting her weak move scatters one bunny and
## a team combo on the weak point blows half of them away.

const SNEEZING: StringName = &"sneezing"
const MIN_GUARD := 0.3
const MAX_GUARD := 0.95

var _bunnies: int = 0


func id() -> StringName:
	return &"swarm"


func validate(def: HllBossDef) -> Array[String]:
	var out := HllBossMechanic.missing_statuses(def, [SNEEZING])
	out.append_array(HllBossMechanic.missing_params(def, [&"bunnies", &"cap"]))
	if not def.lines.has("swarm_hint"):
		out.append("mechanic needs the line 'swarm_hint'")
	return out


func on_start(ctx: HllBossBattle) -> void:
	_bunnies = HllBossScaling.count(
		int(ctx.param(&"bunnies", 4.0)), ctx.size(), ctx.param(&"bunnies_per_extra", 0.5)
	)
	_guard(ctx)


func on_phase(ctx: HllBossBattle) -> void:
	_guard(ctx)


func on_exposed(ctx: HllBossBattle) -> void:
	_bunnies = _bunnies / 2
	ctx.record(&"bunnies_blown", &"", _bunnies)


func on_round_end(ctx: HllBossBattle, events: Array[Dictionary]) -> void:
	_bunnies = maxi(0, _bunnies - HllBossMechanic.events_of(events, &"weakness").size())
	if not ctx.exposed_this_round:
		_bunnies = mini(int(ctx.param(&"cap", 10.0)), _bunnies + int(ctx.param(&"spawn", 2.0)))
		if _bunnies >= int(ctx.param(&"sneeze_at", 4.0)):
			var living := ctx.living_party()
			if not living.is_empty():
				var target := living[ctx.rng.range_int(0, living.size() - 1)]
				ctx.add_status(target, SNEEZING)
				ctx.record(&"sneeze", target, _bunnies)
	_guard(ctx)


func resolve(ctx: HllBossBattle, choice: HllBossMove) -> HllBossPlan:
	var plan := ctx.plan_for(choice)
	var hint := HllBossData.fill_named(ctx.line(&"swarm_hint"), {"count": str(_bunnies)})
	plan.label = "%s %s" % [plan.label, hint]
	return plan


func state() -> Dictionary:
	return {"bunnies": _bunnies}


func _guard(ctx: HllBossBattle) -> void:
	var step := ctx.param(&"guard_step", 0.08)
	ctx.set_guard(
		clampf(ctx.current_phase().guard_mult - step * float(_bunnies), MIN_GUARD, MAX_GUARD)
	)
