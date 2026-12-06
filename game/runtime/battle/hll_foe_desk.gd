class_name HllFoeDesk
extends RefCounted
## Chooses the foe of a night (D202). The enemy generator decides, from the night's seed, the
## day and what the save has already met (the `bosses` section), so two nights rarely give the
## same fight. A night is one of three kinds:
##
## - a hand-designed boss, the one the party has met least among the bosses it has unlocked;
## - a variant of such a boss, with a new name, more or less hp, an extra move and a quirk;
## - a generated minion built from parts, from the third night on and tougher as days pass.
##
## A campaign eases in: the first night is a tier 1 minion (one phase, a few hundred hp at most),
## the second a hand-designed boss, and from the third night on the roll decides. The choice
## reads nothing but its arguments, so the host can make it once and tell the others the id.

## The night a hand-designed boss first comes; the nights before it are warm-up minions.
const BOSS_FROM_DAY: int = 1
## The first night the roll decides between minion, variant and boss.
const ROLL_FROM_DAY: int = 2
## One night in this many is decided by the roll: below `MINION_SHARE` a minion, below
## `VARIANT_SHARE` a variant, otherwise a plain boss.
const ROLL_SIZE: int = 6
const MINION_SHARE: int = 2
const VARIANT_SHARE: int = 4
const TIER_EVERY_DAYS: int = 6
const MAX_TIER: int = 5
const SEED_SALT: int = 0x2545F491


## What was chosen: a boss definition, maybe a variant of it, and the id that names it.
class Plan:
	extends RefCounted
	var def: HllBossDef = null
	var variant: HllBossVariant = null
	var registry: HllRegistry = null
	var arena: HllBattleSections = null
	var novelty: HllNovelty = null
	var unlocks: HllUnlocks = null

	## The enemy id every peer is told. A variant keeps its boss's id.
	func enemy_id() -> StringName:
		return def.id if def != null else &""

	## The setup of the fight for `seats`. The caller may still set the clock and the equipment.
	func setup(seed_value: int, seats: Array[HllBattleParticipant]) -> HllBossBattle.Setup:
		var made := HllBossBattle.Setup.create(
			seed_value, seats, def, arena.bosses, novelty, unlocks, registry
		)
		made.variant = variant
		return made


## The foe of night `day`, or null when no boss can be built (an empty registry). The choice
## is marked in the campaign's shared novelty history, so the next night prefers something new;
## `unlocks` is the world's list, which opens the gated bosses (D231).
static func choose(
	arena: HllBattleSections,
	novelty: HllNovelty,
	unlocks: HllUnlocks,
	seed_value: int,
	day: int,
	registry: HllRegistry = null
) -> Plan:
	var source := registry if registry != null else HllContent.shared()
	var generator := HllEnemyGenerator.create(novelty, unlocks, source)
	var night_seed := seed_value * 31 + day * 7919 + SEED_SALT
	var roll := HllFightSequence.hash_text("%d|%d" % [seed_value, day]) % ROLL_SIZE
	var plan := Plan.new()
	plan.registry = source
	plan.arena = arena
	plan.novelty = novelty
	plan.unlocks = unlocks
	var minion_night := day < BOSS_FROM_DAY or (day >= ROLL_FROM_DAY and roll < MINION_SHARE)
	if minion_night:
		var tier := clampi(1 + day / TIER_EVERY_DAYS, 1, MAX_TIER)
		plan.def = generator.generate_minion(night_seed, tier)
	if plan.def == null:
		plan.def = generator.pick_boss(night_seed)
		var variant_night := day >= ROLL_FROM_DAY and roll >= MINION_SHARE and roll < VARIANT_SHARE
		if plan.def != null and variant_night:
			plan.variant = generator.generate_variant(plan.def, night_seed)
	return plan if plan.def != null else null
