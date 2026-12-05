class_name HllMechBubbleBath
extends HllBossMechanic
## Bathtime Kraken. Each round it wraps a baby in a bubble that cuts its damage. A baby
## in a bubble needs a cuddle or a nap shield from a friend, so a healer must pay
## attention. A team combo on the weak point pops every bubble at once.

const BUBBLED: StringName = &"bubbled"


func id() -> StringName:
	return &"bubble_bath"


func validate(def: HllBossDef) -> Array[String]:
	var out := HllBossMechanic.missing_statuses(def, [BUBBLED])
	if not def.lines.has("bubble_hint"):
		out.append("mechanic needs the line 'bubble_hint'")
	return out


func on_exposed(ctx: HllBossBattle) -> void:
	for id in ctx.living_party():
		ctx.clear_status(id, BUBBLED)
	ctx.record(&"bubbles_popped", &"", 0)


func on_round_end(ctx: HllBossBattle, _events: Array[Dictionary]) -> void:
	if ctx.exposed_this_round:
		return
	var wanted := 1 + int(ctx.param(&"extra_bubbles", 0.0)) + (1 if ctx.size() >= 4 else 0)
	var free: Array[StringName] = []
	for id in ctx.living_party():
		if not ctx.has_status(id, BUBBLED):
			free.append(id)
	for _i in mini(wanted, free.size()):
		var pick := ctx.rng.range_int(0, free.size() - 1)
		var target: StringName = free.pop_at(pick)
		ctx.add_status(target, BUBBLED)
		ctx.record(&"bubbled", target, 0)


func resolve(ctx: HllBossBattle, choice: HllBossMove) -> HllBossPlan:
	var plan := ctx.plan_for(choice)
	var names: Array[String] = []
	for id in bound(ctx):
		names.append(ctx.name_of(id))
	if not names.is_empty():
		var hint := HllBossData.fill_named(ctx.line(&"bubble_hint"), {"names": ", ".join(names)})
		plan.label = "%s %s" % [plan.label, hint]
	return plan


func bound(ctx: HllBossBattle) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in ctx.living_party():
		if ctx.has_status(id, BUBBLED):
			out.append(id)
	return out


func state() -> Dictionary:
	return {}
