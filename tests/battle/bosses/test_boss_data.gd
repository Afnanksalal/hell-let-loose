# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The shipped bosses and parts are well formed, and bad bosses are refused before a
## night can start with them.

const COMBOS: Array[StringName] = [&"wail_and_bomb", &"wet_chomp"]


## A registry with the shipped moves, statuses and combos but no bosses or parts.
func _battle_registry() -> HllRegistry:
	var source := HllContent.shared()
	var out := HllContent.declare()
	for kind in [HllContent.KIND_MOVE, HllContent.KIND_STATUS, HllContent.KIND_COMBO]:
		for id in source.ids(kind):
			out.add(kind, source.get_resource(kind, id), source.get_entry(kind, id).path)
	return out


func _problems(def: HllBossDef, authored: bool = false) -> String:
	return "\n".join(HllBossData.def_problems(def, HllContent.shared(), authored))


func test_the_shipped_bosses_and_parts_have_no_problems() -> void:
	assert_array(HllBossData.check()).is_empty()
	assert_array(HllBossData.coverage_problems()).is_empty()
	assert_array(HllContent.check()).is_empty()


func test_there_are_at_least_eight_bosses_each_with_phases_and_its_own_mechanic() -> void:
	var ids := HllBossData.boss_ids()
	assert_int(ids.size()).is_greater_equal(8)
	var mechanics: Dictionary = {}
	for id in ids:
		var def := HllBossData.boss(id)
		assert_int(def.phases.size()).is_greater_equal(3)
		assert_bool(mechanics.has(def.mechanic)).is_false()
		mechanics[def.mechanic] = true
		assert_str(def.mechanic_text).is_not_empty()
		assert_str(def.weak_point_text).is_not_empty()
		assert_object(HllBossMechanics.create(def.mechanic)).is_not_null()


func test_the_named_bosses_exist() -> void:
	for id: StringName in [
		&"mismatched_sock_monster",
		&"vacuum_wraith",
		&"bathtime_kraken",
		&"broccoli_lich",
		&"lullaby_banshee",
		&"dust_bunny_queen",
		&"mirror_baby",
		&"dentist_phantom",
	]:
		assert_object(HllBossData.boss(id)).is_not_null()


func test_every_phase_has_a_weak_point_telegraphs_and_sequences() -> void:
	for id in HllBossData.boss_ids():
		var def := HllBossData.boss(id)
		var previous := 2.0
		for phase in def.phases:
			assert_float(phase.enter_below).is_less(previous)
			previous = phase.enter_below
			assert_array(phase.weak_combos).is_not_empty()
			assert_array(phase.sequence_ids).is_not_empty()
			var attacks := 0
			for boss_move in phase.moves:
				assert_str(boss_move.telegraph).is_not_empty()
				attacks += 1 if boss_move.kind == HllBossMove.Kind.ATTACK else 0
			assert_int(attacks).is_greater(0)


func test_every_boss_has_barks_for_the_moments_that_matter() -> void:
	for id in HllBossData.boss_ids():
		var def := HllBossData.boss(id)
		for trigger in HllBossData.REQUIRED_BARKS:
			var lines: Array = def.barks.get(String(trigger), [])
			assert_int(lines.size()).is_greater_equal(HllBossData.MIN_BARKS_PER_TRIGGER)


func test_bosses_are_gated_by_discovery_and_the_first_ones_are_open() -> void:
	var memory := HllBossMemory.new()
	var unlocks := HllBossShared.unlocks(memory)
	var open := HllBossData.unlocked_boss_ids(unlocks)
	assert_array(open).contains([&"mismatched_sock_monster", &"dust_bunny_queen"])
	assert_array(open).not_contains([&"vacuum_wraith", &"dentist_phantom"])
	unlocks.grant(&"room_closet", &"test")
	assert_array(HllBossData.unlocked_boss_ids(unlocks)).contains([&"vacuum_wraith"])


func test_loading_order_does_not_matter() -> void:
	var source := HllContent.shared()
	var forward := HllContent.declare()
	var backward := HllContent.declare()
	for kind in [HllBossData.KIND_BOSS, HllBossData.KIND_PART]:
		var ids := source.ids(kind)
		for id in ids:
			forward.add(kind, source.get_resource(kind, id), source.get_entry(kind, id).path)
		ids.reverse()
		for id in ids:
			backward.add(kind, source.get_resource(kind, id), source.get_entry(kind, id).path)
	assert_array(backward.ids(HllBossData.KIND_BOSS)).is_equal(forward.ids(HllBossData.KIND_BOSS))
	assert_array(backward.ids(HllBossData.KIND_PART)).is_equal(forward.ids(HllBossData.KIND_PART))


func test_the_texts_are_in_the_catalogue_with_stable_keys() -> void:
	var registry := HllContent.shared()
	var texts := registry.source_texts()
	assert_bool(texts.has("boss.vacuum_wraith.name")).is_true()
	assert_bool(texts.has("boss.vacuum_wraith.bark_open_0")).is_true()
	assert_bool(texts.has("boss.vacuum_wraith.phase_0_move_0_telegraph")).is_true()
	assert_bool(texts.has("boss_part.trait_soggy.word")).is_true()
	assert_bool(texts.has("boss.vacuum_wraith.line_bag_hint")).is_true()


# --- refused bosses --------------------------------------------------------------


func test_a_valid_hand_made_boss_has_no_problems() -> void:
	assert_str(_problems(HllBossFixture.simple_def())).is_empty()


func test_a_boss_without_the_exposed_status_is_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.statuses = []
	assert_str(_problems(def)).contains("'exposed' status")


func test_an_exposed_status_that_does_not_raise_damage_is_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.statuses[0].damage_in_mult = 1.0
	assert_str(_problems(def)).contains("'exposed' status")


func test_a_boss_with_an_unknown_mechanic_is_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.mechanic = &"nope"
	assert_str(_problems(def)).contains("unknown mechanic")


func test_a_boss_with_no_phases_is_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.phases = []
	assert_str(_problems(def)).contains("too few phases")


func test_phases_must_start_at_one_and_fall() -> void:
	var def := HllBossFixture.simple_def()
	def.phases[1].enter_below = 1.0
	assert_str(_problems(def)).contains("enter_below")
	var low := HllBossFixture.simple_def()
	low.phases[0].enter_below = 0.9
	assert_str(_problems(low)).contains("enter_below")


func test_a_weakness_must_be_a_baby_attack() -> void:
	for bad: StringName in [&"cuddle_heal", &"nap_shield", &"no_such_move", &"sock_slam", &""]:
		var def := HllBossFixture.simple_def()
		def.phases[0].weakness = bad
		assert_str(_problems(def)).contains("weakness must be a baby attack move")


func test_weak_combos_must_exist_and_break_the_guard() -> void:
	var def := HllBossFixture.simple_def()
	def.phases[0].weak_combos = [&"snuggle_pile"]
	assert_str(_problems(def)).contains("must exist and break the guard")
	var missing := HllBossFixture.simple_def()
	missing.phases[0].weak_combos = []
	assert_str(_problems(missing)).contains("at least one weak combo")


func test_a_telegraph_needs_exactly_one_target_slot() -> void:
	var def := HllBossFixture.simple_def()
	def.phases[0].moves[0].telegraph = "No slot here."
	assert_str(_problems(def)).contains("one %s")
	var two := HllBossFixture.simple_def()
	two.phases[0].moves[0].telegraph = "%s and %s"
	assert_str(_problems(two)).contains("one %s")


func test_a_surge_needs_power_a_name_and_a_plain_telegraph() -> void:
	var def := HllBossFixture.simple_def()
	def.phases[0].moves[1].surge_power = 0
	assert_str(_problems(def)).contains("surge")
	var named := HllBossFixture.simple_def()
	named.phases[0].moves[1].telegraph = "50% off %s"
	assert_str(_problems(named)).contains("surge")


func test_a_phase_with_only_a_surge_is_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.phases[0].moves = [def.phases[0].moves[1]]
	assert_str(_problems(def)).contains("needs an attack that works for one baby")


func test_a_move_that_reuses_a_registry_move_id_is_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.phases[0].moves[0].move.id = &"binky_blast"
	assert_str(_problems(def)).contains("collides with a registry move")


func test_a_move_id_used_twice_is_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.phases[1].moves[0].id = def.phases[0].moves[0].id
	assert_str(_problems(def)).contains("used twice")


func test_a_move_with_an_unknown_status_is_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.phases[0].moves[0].move.status_id = &"no_such_status"
	assert_str(_problems(def)).contains("unknown status")


func test_a_status_that_repeats_or_takes_a_shared_id_is_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.statuses.append(HllBossData.exposed_status())
	assert_str(_problems(def)).contains("repeated")
	var shared := HllBossFixture.simple_def()
	var copy := HllBossData.exposed_status()
	copy.id = &"spooked"
	shared.statuses.append(copy)
	assert_str(_problems(shared)).contains("shared status")


func test_barks_with_an_unknown_trigger_or_an_empty_line_are_refused() -> void:
	var def := HllBossFixture.simple_def()
	def.barks["nonsense"] = ["x"]
	assert_str(_problems(def)).contains("unknown bark trigger")
	var empty := HllBossFixture.simple_def()
	empty.barks["open"] = ["", "Hi."]
	assert_str(_problems(empty)).contains("empty or non-text")


func test_a_hand_designed_boss_needs_its_barks_texts_and_phases() -> void:
	var def := HllBossFixture.simple_def()
	var text := _problems(def, true)
	assert_str(text).contains("needs mechanic_text and weak_point_text")
	def.barks["open"] = ["Only one."]
	assert_str(_problems(def, true)).contains("needs 2 barks for 'open'")


func test_hp_and_names_are_bounded() -> void:
	var def := HllBossFixture.simple_def()
	def.base_hp = 0
	assert_str(_problems(def)).contains("base_hp")
	def.base_hp = HllBossData.MAX_BASE_HP + 1
	assert_str(_problems(def)).contains("base_hp")
	def.base_hp = 100
	def.display_name = "  "
	assert_str(_problems(def)).contains("has no name")


func test_each_mechanic_names_the_data_it_needs() -> void:
	var needs := {
		&"pair_swap": "alt_weakness",
		&"suction": "bag_cap",
		&"bubble_bath": "bubbled",
		&"phylactery": "florets",
		&"sleep_song": "drowsy",
		&"swarm": "sneezing",
		&"mirror": "copy",
		&"lamp_cycle": "lamp_on",
	}
	for mechanic_id: StringName in needs:
		var def := HllBossFixture.simple_def()
		def.mechanic = mechanic_id
		assert_str(_problems(def)).contains(String(needs[mechanic_id]))


func test_two_bosses_cannot_share_a_mechanic_in_one_registry() -> void:
	var registry := _battle_registry()
	registry.add(HllBossData.KIND_BOSS, HllBossFixture.simple_def(&"dup_a"))
	registry.add(HllBossData.KIND_BOSS, HllBossFixture.simple_def(&"dup_b"))
	assert_str("\n".join(HllBossData.check(registry))).contains(
		"mechanic 'plain' is shared with 'dup_a'"
	)


func test_parts_are_checked() -> void:
	var registry := HllContent.shared()
	var bad := HllBossPart.new()
	bad.id = &"bad_ability"
	bad.kind = HllBossPart.Kind.ABILITY
	bad.word = "Bad"
	assert_str("\n".join(HllBossData.part_problems(bad, registry))).contains("an ability needs")
	var quirk := HllBossPart.new()
	quirk.id = &"bad_quirk"
	quirk.kind = HllBossPart.Kind.QUIRK
	quirk.word = "Odd"
	quirk.effect = &"explode"
	quirk.bark = "Boom"
	assert_str("\n".join(HllBossData.part_problems(quirk, registry))).contains("known effect")
	var weak := HllBossPart.new()
	weak.id = &"bad_weak"
	weak.kind = HllBossPart.Kind.WEAKNESS
	weak.word = "Soft"
	weak.weakness_move = &"cuddle_heal"
	assert_str("\n".join(HllBossData.part_problems(weak, registry))).contains("baby attack move")
	var body := HllBossPart.new()
	body.id = &"bad_body"
	body.kind = HllBossPart.Kind.BODY
	body.word = "Blob"
	assert_str("\n".join(HllBossData.part_problems(body, registry))).contains("a body needs")


func test_fill_helpers() -> void:
	assert_str(HllBossData.fill("Hit %s now", "Ana")).is_equal("Hit Ana now")
	assert_str(HllBossData.fill("No slot", "Ana")).is_equal("No slot")
	assert_str(HllBossData.fill_named("{a} and {b}", {"a": 1, "b": "two"})).is_equal("1 and two")
	assert_str(HllBossData.fill_named("{missing}", {})).is_equal("{missing}")
