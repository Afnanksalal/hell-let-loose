class_name HllMechPhylactery
extends HllBossMechanic
## Broccoli Lich. Its soul is hidden in florets on a dinner plate. Each floret heals the
## lich every round. A baby that hits its weak move chomps one floret. A team combo on
## the weak point clears the whole plate.

var _florets: int = 0


func id() -> StringName:
	return &"phylactery"


func validate(def: HllBossDef) -> Array[String]:
	return HllBossMechanic.missing_params(def, [&"florets", &"heal_per_floret"])


func on_start(ctx: HllBossBattle) -> void:
	_florets = _start(ctx)


func on_exposed(ctx: HllBossBattle) -> void:
	_florets = 0
	ctx.record(&"plate_cleared", &"", 0)


func on_round_end(ctx: HllBossBattle, events: Array[Dictionary]) -> void:
	if ctx.exposed_this_round:
		return
	var chomped := HllBossMechanic.events_of(events, &"weakness").size()
	_florets = maxi(0, _florets - chomped)
	var regrow := maxi(1, int(ctx.param(&"regrow_every", 3.0)))
	if ctx.engine.round_number % regrow == 0:
		_florets = mini(_start(ctx) + 2, _florets + 1)
	var healed := ctx.heal_boss(_florets * int(ctx.param(&"heal_per_floret", 6.0)))
	if healed > 0:
		ctx.record(&"photosynthesis", &"", healed)


func state() -> Dictionary:
	return {"florets": _florets}


func _start(ctx: HllBossBattle) -> int:
	return HllBossScaling.count(
		int(ctx.param(&"florets", 3.0)), ctx.size(), ctx.param(&"florets_per_extra", 0.5)
	)
