class_name HllBossFixture
extends RefCounted
## Builders shared by the boss tests.


## A small valid boss on invented data: one attack, one surge, two phases, no mechanic.
static func simple_def(id: StringName = &"test_boss") -> HllBossDef:
	var def := HllBossDef.new()
	def.id = id
	def.display_name = "Test Boss"
	def.look = &"sock"
	def.base_hp = 200
	def.mechanic = &"plain"
	def.statuses = [HllBossData.exposed_status()]
	def.barks = {
		"open": ["Hello.", "Hi."],
		"exposed": ["Ouch.", "Oof."],
		"hurt": ["Hmm.", "Ugh."],
		"defeat": ["Bye.", "Gone."],
		"victory": ["Yay.", "Hooray."],
	}
	def.phases = [_phase(&"one", 1.0, &"diaper_bomb"), _phase(&"two", 0.5, &"binky_blast")]
	return def


static func _phase(id: StringName, enter: float, weakness: StringName) -> HllBossPhase:
	var phase := HllBossPhase.new()
	phase.id = id
	phase.display_name = String(id).capitalize()
	phase.enter_below = enter
	phase.weakness = weakness
	phase.weak_combos = [&"wail_and_bomb"]
	phase.sequence_ids = [&"rhythm_lanes"]
	var hit := HllBossMove.new()
	hit.id = StringName("%s_hit" % id)
	hit.move = HllBattleFixture.make_move(
		StringName("%s_hit_move" % id), HllMove.Kind.ATTACK, 10, HllMove.Target.ENEMY
	)
	hit.telegraph = "A hit is coming for %s!"
	var big := HllBossMove.new()
	big.id = StringName("%s_big" % id)
	big.kind = HllBossMove.Kind.SURGE
	big.surge_power = 12
	big.surge_name = "Big One"
	big.telegraph = "Everyone is about to get hit."
	phase.moves = [hit, big]
	return phase


static func memory_with_fights(count: int) -> HllBossMemory:
	var memory := HllBossMemory.new()
	for _i in count:
		memory.record_fight(&"mismatched_sock_monster", true, 6)
	return memory


static func shipped(id: StringName) -> HllBossDef:
	return HllBossData.boss(id)


static func start(
	def: HllBossDef, size: int = 2, seed_value: int = 1, memory: HllBossMemory = null
) -> HllBossBattle:
	var mem := memory if memory != null else HllBossMemory.new()
	return HllBossBattle.start(HllBossSim.setup_for(seed_value, def, size, mem))
