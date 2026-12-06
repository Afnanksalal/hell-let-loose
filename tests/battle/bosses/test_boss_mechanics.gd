# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## The eight boss mechanics, one rule each, played through the real engine.

const SMART := HllBossSim.Persona.SMART
const MASH := HllBossSim.Persona.MASH
const SLEEPY := HllBossSim.Persona.SLEEPY


func _fight(id: StringName, size: int = 2, seed_value: int = 3) -> HllBossBattle:
	return HllBossFixture.start(HllBossFixture.shipped(id), size, seed_value)


func _state(battle: HllBossBattle) -> Dictionary:
	return (battle.snapshot()["boss"] as Dictionary)["mechanic"]


func _act(
	battle: HllBossBattle, actor: StringName, move_id: StringName, target: StringName
) -> void:
	var when := HllBattleFixture.at(battle.engine, move_id)
	battle.engine.submit(actor, battle.engine.round_number, move_id, target, 1.0, 1.0, false, when)


func _logged(battle: HllBossBattle, type: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in battle.log:
		if entry["type"] == type:
			out.append(entry)
	return out


func _bubbled(battle: HllBossBattle) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in battle.engine.party_ids():
		if battle.has_status(id, &"bubbled"):
			out.append(id)
	return out


# --- pair_swap: Mismatched Sock Monster ---------------------------------------------


func test_pair_swap_alternates_what_the_sock_out_is_afraid_of() -> void:
	var battle := _fight(&"mismatched_sock_monster")
	var phase := battle.current_phase()
	var main := phase.weakness
	var alt := StringName(String(phase.params["alt_weakness"]))
	assert_str(String(battle.boss().weakness)).is_equal(String(main))
	HllBossSim.step(battle, SLEEPY)
	assert_str(String(battle.boss().weakness)).is_equal(String(alt))
	HllBossSim.step(battle, SLEEPY)
	assert_str(String(battle.boss().weakness)).is_equal(String(main))
	assert_int(_logged(battle, &"swap").size()).is_equal(2)


func test_pair_swap_tells_the_party_which_move_the_sock_out_fears() -> void:
	var battle := _fight(&"mismatched_sock_monster")
	var fear := battle.move_name(battle.boss().weakness)
	assert_str(battle.plan.label).contains(fear)
	HllBossSim.step(battle, SLEEPY)
	assert_str(battle.plan.label).contains(battle.move_name(battle.boss().weakness))
	assert_str(battle.plan.label).not_contains(fear)


func test_pair_swap_hitting_the_sock_out_chomps_harder() -> void:
	var right := _fight(&"mismatched_sock_monster", 2, 6)
	var wrong := _fight(&"mismatched_sock_monster", 2, 6)
	var good := right.boss().weakness
	var bad: StringName = &"teething_chomp" if good != &"teething_chomp" else &"diaper_bomb"
	_act(right, &"baby_0", good, right.boss_id())
	_act(wrong, &"baby_0", bad, wrong.boss_id())
	right.tick(right.engine.round_deadline_msec)
	wrong.tick(wrong.engine.round_deadline_msec)
	assert_bool(HllBattleFixture.has_event(right.engine, &"weakness")).is_true()
	assert_bool(HllBattleFixture.has_event(wrong.engine, &"weakness")).is_false()


# --- suction: Vacuum Wraith ---------------------------------------------------------


func test_suction_fills_its_bag_with_damage_and_heals_half_of_it_back() -> void:
	var battle := _fight(&"vacuum_wraith")
	battle.boss().hp -= 100
	var before := battle.boss().hp
	HllBossSim.step(battle, SLEEPY)
	var taken := 0
	for event in battle.engine.event_log:
		if event["type"] == &"damage" and event["actor"] == battle.boss_id():
			taken += int(event["amount"])
	assert_int(taken).is_greater(0)
	assert_int(int(_state(battle)["bag"])).is_equal(taken)
	assert_int(battle.boss().hp - before).is_equal(taken / 2)
	assert_int(_logged(battle, &"slurp").size()).is_equal(1)


func test_suction_a_full_bag_bursts_as_a_surge() -> void:
	var battle := _fight(&"vacuum_wraith")
	var steps := 0
	while battle.plan.tag != &"bag_burst" and steps < 10:
		steps += 1
		HllBossSim.step(battle, SLEEPY)
	assert_str(String(battle.plan.tag)).is_equal("bag_burst")
	assert_bool(battle.plan.surge).is_true()
	HllBossSim.step(battle, SLEEPY)
	assert_int(int(_state(battle)["bag"])).is_equal(0)


func test_suction_a_burst_is_never_chosen_before_the_bag_is_full() -> void:
	var battle := _fight(&"vacuum_wraith", 2, 5)
	assert_str(String(battle.plan.tag)).is_not_equal("bag_burst")
	assert_int(int(_state(battle)["bag"])).is_equal(0)


func test_suction_popping_the_weak_point_empties_the_bag() -> void:
	var battle := _fight(&"vacuum_wraith")
	HllBossSim.step(battle, SLEEPY)
	assert_int(int(_state(battle)["bag"])).is_greater(0)
	HllBossSim.step(battle, SMART)
	assert_int(int(_state(battle)["bag"])).is_equal(0)
	assert_int(_logged(battle, &"bag_emptied").size()).is_equal(1)


func test_suction_a_bigger_party_has_a_bigger_bag() -> void:
	var small_cap := HllBossScaling.count(36, 1, 18.0)
	var large_cap := HllBossScaling.count(36, 6, 18.0)
	assert_int(small_cap).is_equal(36)
	assert_int(large_cap).is_equal(126)


# --- bubble_bath: Bathtime Kraken ---------------------------------------------------


func test_bubble_bath_wraps_a_baby_in_a_bubble_each_round() -> void:
	var battle := _fight(&"bathtime_kraken", 3)
	assert_array(_bubbled(battle)).is_empty()
	HllBossSim.step(battle, SLEEPY)
	assert_int(_bubbled(battle).size()).is_equal(1)
	assert_int(_logged(battle, &"bubbled").size()).is_equal(1)


func test_bubble_bath_big_parties_get_two_bubbles() -> void:
	var battle := _fight(&"bathtime_kraken", 5)
	HllBossSim.step(battle, SLEEPY)
	assert_int(_bubbled(battle).size()).is_equal(2)


func test_bubble_bath_names_who_is_in_a_bubble() -> void:
	var battle := _fight(&"bathtime_kraken", 3)
	HllBossSim.step(battle, SLEEPY)
	var who := battle.name_of(_bubbled(battle)[0])
	assert_str(battle.plan.label).contains(who)


func test_bubble_bath_a_bubble_cuts_the_babys_damage() -> void:
	var battle := _fight(&"bathtime_kraken", 2, 4)
	HllBossSim.step(battle, SLEEPY)
	var bound := _bubbled(battle)[0]
	var free: StringName = &"baby_1" if bound == &"baby_0" else &"baby_0"
	_act(battle, bound, &"binky_blast", battle.boss_id())
	_act(battle, free, &"binky_blast", battle.boss_id())
	battle.tick(battle.engine.round_deadline_msec)
	var by_baby: Dictionary = {}
	for event in battle.engine.event_log:
		if (
			int(event["round"]) == 2
			and event["type"] == &"damage"
			and event["ref"] == &"binky_blast"
		):
			by_baby[event["actor"]] = int(event["amount"])
	assert_int(int(by_baby[free])).is_greater(int(by_baby[bound]))


func test_bubble_bath_a_friends_cuddle_pops_the_bubble() -> void:
	var battle := _fight(&"bathtime_kraken", 2, 4)
	HllBossSim.step(battle, SLEEPY)
	var bound := _bubbled(battle)[0]
	var friend: StringName = &"baby_1" if bound == &"baby_0" else &"baby_0"
	_act(battle, friend, &"cuddle_heal", bound)
	battle.engine.submit(
		bound,
		2,
		&"nap_shield",
		bound,
		1.0,
		1.0,
		false,
		HllBattleFixture.at(battle.engine, &"nap_shield")
	)
	battle.tick(battle.engine.round_deadline_msec)
	assert_bool(HllBattleFixture.has_event(battle.engine, &"status_removed", &"bubbled")).is_true()


func test_bubble_bath_the_duet_pops_every_bubble() -> void:
	var battle := _fight(&"bathtime_kraken", 4)
	HllBossSim.step(battle, SLEEPY)
	assert_int(_bubbled(battle).size()).is_greater(0)
	HllBossSim.step(battle, SMART)
	assert_int(_logged(battle, &"bubbles_popped").size()).is_equal(1)
	assert_array(_bubbled(battle)).is_empty()


# --- phylactery: Broccoli Lich ------------------------------------------------------


func test_phylactery_florets_heal_the_lich_every_round() -> void:
	var battle := _fight(&"broccoli_lich")
	assert_int(int(_state(battle)["florets"])).is_equal(3)
	battle.boss().hp -= 100
	var before := battle.boss().hp
	HllBossSim.step(battle, SLEEPY)
	assert_int(battle.boss().hp - before).is_equal(15)
	assert_int(_logged(battle, &"photosynthesis").size()).is_equal(1)


func test_phylactery_hitting_its_weak_move_chomps_a_floret() -> void:
	var battle := _fight(&"broccoli_lich")
	battle.boss().hp -= 100
	var weak := battle.boss().weakness
	_act(battle, &"baby_0", weak, battle.boss_id())
	battle.tick(battle.engine.round_deadline_msec)
	assert_int(int(_state(battle)["florets"])).is_equal(2)


func test_phylactery_the_duet_clears_the_whole_plate() -> void:
	var battle := _fight(&"broccoli_lich")
	HllBossSim.step(battle, SMART)
	assert_int(int(_state(battle)["florets"])).is_equal(0)
	assert_int(_logged(battle, &"plate_cleared").size()).is_equal(1)


func test_phylactery_florets_grow_back_but_never_past_the_limit() -> void:
	var battle := _fight(&"broccoli_lich")
	for _i in 12:
		HllBossSim.step(battle, SLEEPY)
		assert_int(int(_state(battle)["florets"])).is_less_equal(5)
		assert_int(int(_state(battle)["florets"])).is_greater_equal(0)


# --- sleep_song: Lullaby Banshee ----------------------------------------------------


func test_sleep_song_grows_a_verse_for_each_quiet_round() -> void:
	var battle := _fight(&"lullaby_banshee")
	assert_int(int(_state(battle)["verse"])).is_equal(0)
	HllBossSim.step(battle, SLEEPY)
	assert_int(int(_state(battle)["verse"])).is_equal(1)
	HllBossSim.step(battle, SLEEPY)
	assert_int(int(_state(battle)["verse"])).is_equal(2)
	assert_str(battle.plan.label).contains("Verse 2")


func test_sleep_song_the_last_verse_sings_everyone_drowsy() -> void:
	var battle := _fight(&"lullaby_banshee", 3)
	var steps := 0
	while battle.plan.tag != &"lullaby" and steps < 8:
		steps += 1
		HllBossSim.step(battle, SLEEPY)
	assert_str(String(battle.plan.tag)).is_equal("lullaby")
	HllBossSim.step(battle, SLEEPY)
	for id in battle.living_party():
		assert_bool(battle.has_status(id, &"drowsy")).is_true()
	assert_int(int(_state(battle)["verse"])).is_equal(0)
	assert_int(_logged(battle, &"lullaby_sung").size()).is_equal(1)


func test_sleep_song_a_loud_duet_rewinds_the_song() -> void:
	var battle := _fight(&"lullaby_banshee")
	for _i in 6:
		HllBossSim.step(battle, SMART)
		if battle.is_finished():
			break
		assert_int(int(_state(battle)["verse"])).is_less(3)
		assert_str(String(battle.plan.tag)).is_not_equal("lullaby")


func test_sleep_song_a_staggered_lullaby_never_makes_anyone_drowsy() -> void:
	var battle := _fight(&"lullaby_banshee", 2, 8)
	var steps := 0
	while battle.plan.tag != &"lullaby" and steps < 8:
		steps += 1
		HllBossSim.step(battle, SLEEPY)
	HllBossSim.step(battle, SMART)
	for id in battle.living_party():
		assert_bool(battle.has_status(id, &"drowsy")).is_false()
	assert_int(int(_state(battle)["verse"])).is_equal(0)


# --- swarm: Dust Bunny Swarm Queen --------------------------------------------------


func test_swarm_starts_with_bunnies_that_scale_with_the_party() -> void:
	assert_int(int(_state(_fight(&"dust_bunny_queen", 1))["bunnies"])).is_equal(4)
	assert_int(int(_state(_fight(&"dust_bunny_queen", 3))["bunnies"])).is_equal(5)
	assert_int(int(_state(_fight(&"dust_bunny_queen", 6))["bunnies"])).is_equal(6)


func test_swarm_grows_every_round_and_thickens_the_guard() -> void:
	var battle := _fight(&"dust_bunny_queen")
	var bunnies := int(_state(battle)["bunnies"])
	var guard := battle.enemy.guard_mult
	HllBossSim.step(battle, SLEEPY)
	assert_int(int(_state(battle)["bunnies"])).is_equal(bunnies + 2)
	assert_float(battle.enemy.guard_mult).is_less(guard)
	assert_float(battle.enemy.guard_mult).is_greater_equal(HllMechSwarm.MIN_GUARD)


func test_swarm_never_grows_past_its_cap() -> void:
	var battle := _fight(&"dust_bunny_queen")
	for _i in 12:
		HllBossSim.step(battle, SLEEPY)
		assert_int(int(_state(battle)["bunnies"])).is_less_equal(10)
		assert_float(battle.enemy.guard_mult).is_greater_equal(HllMechSwarm.MIN_GUARD)


func test_swarm_bunnies_sneeze_on_the_babies() -> void:
	var battle := _fight(&"dust_bunny_queen")
	HllBossSim.step(battle, SLEEPY)
	var sneezing := 0
	for id in battle.engine.party_ids():
		sneezing += 1 if battle.has_status(id, &"sneezing") else 0
	assert_int(sneezing).is_equal(1)
	assert_int(_logged(battle, &"sneeze").size()).is_equal(1)


func test_swarm_the_duet_blows_half_the_bunnies_away() -> void:
	var battle := _fight(&"dust_bunny_queen")
	HllBossSim.step(battle, SMART)
	assert_int(_logged(battle, &"bunnies_blown").size()).is_equal(1)
	assert_int(int(_state(battle)["bunnies"])).is_equal(2)


func test_swarm_hitting_the_weak_move_scatters_a_bunny() -> void:
	var battle := _fight(&"dust_bunny_queen")
	_act(battle, &"baby_0", battle.boss().weakness, battle.boss_id())
	battle.tick(battle.engine.round_deadline_msec)
	assert_int(int(_state(battle)["bunnies"])).is_equal(4 - 1 + 2)


# --- mirror: Mirror Baby ------------------------------------------------------------


func test_mirror_remembers_the_last_move_the_party_used() -> void:
	var battle := _fight(&"mirror_baby")
	assert_str(String(_state(battle)["copied"])).is_empty()
	HllBossSim.step(battle, MASH)
	assert_str(String(_state(battle)["copied"])).is_equal("diaper_bomb")


func test_mirror_fears_the_move_the_party_has_used_least() -> void:
	var battle := _fight(&"mirror_baby")
	HllBossSim.step(battle, MASH)
	assert_str(String(battle.boss().weakness)).is_not_equal("diaper_bomb")
	assert_str(String(battle.boss().weakness)).is_equal("binky_blast")
	assert_str(String(_state(battle)["least"])).is_equal("binky_blast")


func test_mirror_throws_the_copied_move_back_on_its_copy_rounds() -> void:
	var battle := _fight(&"mirror_baby")
	HllBossSim.step(battle, MASH)
	HllBossSim.step(battle, MASH)
	assert_int(battle.engine.round_number).is_equal(3)
	assert_str(String(battle.plan.tag)).is_equal("copy")
	assert_str(String(battle.plan.move_id)).is_equal("diaper_bomb")
	assert_str(battle.plan.label).contains("Diaper Bomb")
	var round_no := battle.engine.round_number
	HllBossSim.step(battle, MASH)
	var thrown := false
	for event in battle.engine.event_log:
		if (
			int(event["round"]) == round_no
			and event["type"] == &"move_used"
			and event["actor"] == battle.boss_id()
		):
			thrown = event["ref"] == &"diaper_bomb"
	assert_bool(thrown).is_true()


func test_mirror_a_party_that_rotates_its_moves_keeps_it_guessing() -> void:
	var battle := _fight(&"mirror_baby", 2, 3)
	var least: Dictionary = {}
	for move_id: StringName in [&"binky_blast", &"diaper_bomb", &"spit_up_splash"]:
		for id in battle.engine.party_ids():
			_act(battle, id, move_id, battle.boss_id())
		battle.tick(battle.engine.round_deadline_msec)
		least[_state(battle)["least"]] = true
	assert_int(least.size()).is_equal(3)


func test_mirror_never_copies_before_the_party_has_acted() -> void:
	var battle := _fight(&"mirror_baby")
	assert_str(String(battle.plan.tag)).is_not_equal("copy")


# --- lamp_cycle: Dentist Phantom ----------------------------------------------------


func test_lamp_cycle_switches_between_a_heavy_guard_and_an_open_one() -> void:
	var battle := _fight(&"dentist_phantom")
	assert_bool(bool(_state(battle)["lamp_on"])).is_true()
	assert_float(battle.enemy.guard_mult).is_equal(0.35)
	HllBossSim.step(battle, SLEEPY)
	assert_bool(bool(_state(battle)["lamp_on"])).is_false()
	assert_float(battle.enemy.guard_mult).is_equal(1.0)
	HllBossSim.step(battle, SLEEPY)
	assert_bool(bool(_state(battle)["lamp_on"])).is_true()
	assert_float(battle.enemy.guard_mult).is_equal(0.35)


func test_lamp_cycle_only_uses_moves_for_the_lamp_state() -> void:
	var battle := _fight(&"dentist_phantom")
	for _i in 6:
		var wanted := &"lamp_on" if bool(_state(battle)["lamp_on"]) else &"lamp_off"
		assert_str(String(battle.plan.tag)).is_equal(String(wanted))
		assert_str(battle.plan.label).contains("lamp is")
		HllBossSim.step(battle, SLEEPY)
		if battle.is_finished():
			break


func test_lamp_cycle_the_duet_smashes_the_lamp_for_a_round() -> void:
	var battle := _fight(&"dentist_phantom")
	HllBossSim.step(battle, SLEEPY)
	HllBossSim.step(battle, SMART)
	assert_int(_logged(battle, &"lamp_smashed").size()).is_equal(1)
	assert_bool(bool(_state(battle)["lamp_on"])).is_false()
	assert_float(battle.enemy.guard_mult).is_equal(1.0)


func test_lamp_cycle_damage_is_lower_in_the_glare() -> void:
	var glare := _fight(&"dentist_phantom", 2, 9)
	var dark := _fight(&"dentist_phantom", 2, 9)
	HllBossSim.step(dark, SLEEPY)
	for battle in [glare, dark]:
		_act(battle, &"baby_0", &"binky_blast", battle.boss_id())
		battle.tick(battle.engine.round_deadline_msec)
	var lost_glare := glare.boss().max_hp - glare.boss().hp
	var lost_dark := dark.boss().max_hp - dark.boss().hp
	assert_int(lost_dark).is_greater(lost_glare)


# --- every boss ---------------------------------------------------------------------


func test_every_mechanic_state_is_plain_data_a_screen_can_show() -> void:
	for id in HllBossData.boss_ids():
		var battle := _fight(id, 3)
		for _i in 3:
			HllBossSim.step(battle, SMART)
			var state := _state(battle)
			assert_str(JSON.stringify(state)).is_not_empty()
			if battle.is_finished():
				break


func test_every_boss_phase_two_and_three_change_what_the_boss_does() -> void:
	for id in HllBossData.boss_ids():
		var def := HllBossFixture.shipped(id)
		var ids: Dictionary = {}
		for phase in def.phases:
			for boss_move in phase.moves:
				ids[boss_move.id] = true
		var total := 0
		for phase in def.phases:
			total += phase.moves.size()
		assert_int(ids.size()).is_equal(total)
		assert_int(total).is_greater_equal(7)
