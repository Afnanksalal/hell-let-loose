class_name HllQuirks
extends RefCounted
## What a generated monster's quirk does at the end of each round. A quirk is a small
## extra rule on top of the monster's parts: it heals, rages, makes a mess, hides behind
## a shield, changes what it fears, or just brags.

const REGEN: StringName = &"regen"
const ENRAGE: StringName = &"enrage"
const MESS: StringName = &"mess"
const SHIELD_UP: StringName = &"shield_up"
const JITTER: StringName = &"jitter"
const BLUSTER: StringName = &"bluster"
const EFFECTS: Array[StringName] = [REGEN, ENRAGE, MESS, SHIELD_UP, JITTER, BLUSTER]
const ENRAGE_BELOW := 0.4
const SHIELD_STEP := 0.1
const MIN_SHIELD := 0.5
## The shared statuses a quirk uses.
const ENRAGED: StringName = &"hyped"
const MESSY: StringName = &"sticky"


static func apply(
	ctx: HllBossBattle, effect: StringName, strength: int, bark: String
) -> void:
	var round_no := ctx.engine.round_number
	var boss := ctx.boss()
	match effect:
		REGEN:
			var healed := ctx.heal_boss(strength)
			if healed > 0:
				ctx.record(&"quirk", REGEN, healed)
		ENRAGE:
			var share := float(boss.hp) / float(boss.max_hp)
			if share < ENRAGE_BELOW and not boss.statuses.has(ENRAGED):
				ctx.add_status(ctx.boss_id(), ENRAGED)
				ctx.record(&"quirk", ENRAGE, 0, bark)
		MESS:
			var every := maxi(1, strength)
			var living := ctx.living_party()
			if round_no % every == 0 and not living.is_empty():
				var target := living[ctx.rng.range_int(0, living.size() - 1)]
				ctx.add_status(target, MESSY)
				ctx.record(&"quirk", MESS, 0, bark)
		SHIELD_UP:
			var guard := maxf(MIN_SHIELD, 1.0 - SHIELD_STEP * float(strength))
			if ctx.enemy.guard_mult > guard:
				ctx.set_guard(guard)
				ctx.record(&"quirk", SHIELD_UP, 0, bark)
		JITTER:
			var pool: Array[StringName] = []
			for move_id in ctx.party_move_ids():
				var move := ctx.engine.move_data(move_id)
				if move != null and move.kind == HllMove.Kind.ATTACK:
					pool.append(move_id)
			if not pool.is_empty():
				ctx.set_weakness(pool[ctx.rng.range_int(0, pool.size() - 1)])
				ctx.record(&"quirk", JITTER, 0)
		BLUSTER:
			if round_no % maxi(1, strength) == 0:
				ctx.record(&"quirk", BLUSTER, 0, bark)