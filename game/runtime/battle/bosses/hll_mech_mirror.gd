class_name HllMechMirror
extends HllBossMechanic
## Mirror Baby. Every other round it copies the last move the party used and throws it
## back. Its weakness is whichever move the party has used least, so a party that
## spams one move teaches it, and a party that rotates keeps it confused.

const COPY_TAG: StringName = &"copy"

var _copied: StringName = &""
var _least: StringName = &""


func id() -> StringName:
	return &"mirror"


func validate(def: HllBossDef) -> Array[String]:
	var out := HllBossMechanic.missing_tag(def, COPY_TAG)
	if not def.lines.has("copy_label"):
		out.append("mechanic needs the line 'copy_label'")
	return out


func on_round_end(ctx: HllBossBattle, events: Array[Dictionary]) -> void:
	for event in HllBossMechanic.events_of(events, &"move_used"):
		var move_id := StringName(event["ref"])
		if event["actor"] != ctx.boss_id() and ctx.engine.move_data(move_id) != null:
			_copied = move_id
	_least = _least_used(ctx)
	if _least != &"":
		ctx.set_weakness(_least)


func force(ctx: HllBossBattle, candidates: Array[HllBossMove]) -> HllBossMove:
	var every := maxi(1, int(ctx.param(&"copy_every", 2.0)))
	if _copied != &"" and ctx.engine.round_number % every == 0:
		return HllBossMechanic.tagged(candidates, COPY_TAG)
	return null


func filter(_ctx: HllBossBattle, candidates: Array[HllBossMove]) -> Array[HllBossMove]:
	return HllBossMechanic.untagged(candidates, COPY_TAG)


func resolve(ctx: HllBossBattle, choice: HllBossMove) -> HllBossPlan:
	if choice.tag != COPY_TAG or _copied == &"":
		return ctx.plan_for(choice)
	var copied := ctx.engine.move_data(_copied)
	var plan := ctx.plan_for_move(choice, copied)
	var aim := ctx.name_of(plan.target_id)
	plan.label = HllBossData.fill_named(
		ctx.line(&"copy_label"), {"move": copied.display_name, "target": aim}
	)
	return plan


func state() -> Dictionary:
	return {"copied": _copied, "least": _least}


func _least_used(ctx: HllBossBattle) -> StringName:
	var best: StringName = &""
	var best_uses := 1 << 30
	for move_id in ctx.party_move_ids():
		var move := ctx.engine.move_data(move_id)
		if move == null or move.kind != HllMove.Kind.ATTACK:
			continue
		var uses := int(ctx.fight_move_use.get(String(move_id), 0))
		if uses < best_uses:
			best_uses = uses
			best = move_id
	return best
