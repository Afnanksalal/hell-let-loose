# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The battle wiring (D200 to D205): boss sequence ids are real kinds, the enemy generator picks
## the night's foe, lent skills are legal in a boss fight, scenes count as activities, and the
## save version 5 sections (sequences, bosses, effects) load, migrate, fuzz and carry over.

const CAMPAIGN := HllSaveCodec.KIND_CAMPAIGN
const V4_FIXTURE: String = "res://tests/progression/fixtures/campaign_v4.json"
const PATH := "user://test_battle_wiring.json"


func after_test() -> void:
	HllSave.delete(PATH)


func _seats(size: int, extra: Array[StringName] = []) -> Array[HllBattleParticipant]:
	var out: Array[HllBattleParticipant] = []
	for i in size:
		var moves: Array[StringName] = [&"binky_blast", &"tantrum_wail", &"diaper_bomb"]
		moves.append_array(extra)
		out.append(HllBattleParticipant.make(StringName("baby_%d" % i), "Baby", 80, moves))
	return out


# --- boss sequences are real kinds --------------------------------------------------------


func test_every_boss_and_ability_names_a_registered_sequence_kind() -> void:
	for id in HllBossData.boss_ids():
		for phase in HllBossData.boss(id).phases:
			for kind in phase.sequence_ids:
				(
					assert_bool(HllSequenceRegistry.has(kind))
					. override_failure_message("%s: %s" % [id, kind])
					. is_true()
				)
	for item in HllBossData.parts_of(HllBossPart.Kind.ABILITY):
		assert_bool(HllSequenceRegistry.has(item.sequence_id)).is_true()


func test_every_kind_but_the_lanes_is_asked_for_by_some_boss() -> void:
	var asked: Dictionary = {}
	for id in HllBossData.boss_ids():
		for phase in HllBossData.boss(id).phases:
			for kind in phase.sequence_ids:
				asked[kind] = true
	for kind in HllSequenceRegistry.kinds():
		assert_bool(asked.has(kind)).override_failure_message(String(kind)).is_true()


func test_a_boss_naming_an_unknown_kind_is_a_content_problem() -> void:
	var def := HllBossData.boss(&"mismatched_sock_monster").duplicate(true) as HllBossDef
	def.phases[0].sequence_ids = [&"not_a_kind"]
	var problems := HllBossData.def_problems(def, HllContent.shared(), true)
	(
		assert_bool(problems.any(func(line: String) -> bool: return line.contains("not_a_kind")))
		. is_true()
	)


func test_the_live_adapter_knows_every_registered_kind() -> void:
	var memory := HllBossMemory.new()
	var live := HllBossSequences.live(memory, HllBossShared.novelty(memory))
	assert_array(live.known_ids).is_equal(HllSequenceRegistry.kinds())
	assert_str(String(live.resolve(&"simon"))).is_equal("simon")
	assert_str(String(live.resolve(&"nope"))).is_equal(String(HllBossSequences.FALLBACK))


func test_a_boss_plan_shapes_the_director_plan_and_keeps_its_seed() -> void:
	var setup := HllBossBattle.Setup.create(
		4,
		_seats(2),
		HllBossData.boss(&"mismatched_sock_monster"),
		HllBossMemory.new(),
		HllNovelty.new(),
		HllUnlocks.new()
	)
	var foe := HllFoe.start_boss(setup)
	assert_str(String(foe.error)).is_empty()
	var plan := HllSequenceDirector.plan_for_seat(5, 1, &"baby_0", 0)
	var shaped := foe.shape_plan(plan, 1)
	assert_str(String(shaped["kind"])).is_equal(String(foe.boss.plan.sequence_id))
	assert_int(int(shaped["seed"])).is_equal(int(plan["seed"]))
	assert_dict(foe.shape_plan(plan, 7)).is_equal(plan)


# --- the night's foe -----------------------------------------------------------------------


func test_the_first_night_is_a_minion_and_the_second_a_designed_boss() -> void:
	var arena := HllBattleSections.new()
	var first := HllFoeDesk.choose(
		arena, HllBossShared.novelty(arena.bosses), HllBossShared.unlocks(arena.bosses), 3, 0
	)
	assert_bool(first.def.tags.has(HllBossBattle.GENERATED_TAG)).is_true()
	var second := HllFoeDesk.choose(
		arena, HllBossShared.novelty(arena.bosses), HllBossShared.unlocks(arena.bosses), 3, 1
	)
	assert_bool(second.def.tags.has(HllBossBattle.GENERATED_TAG)).is_false()
	assert_object(second.variant).is_null()
	assert_str(String(second.def.unlock_id)).is_empty()


func test_the_choice_is_the_same_for_the_same_seed_day_and_history() -> void:
	for day in 6:
		var a := HllFoeDesk.choose(
			HllBattleSections.new(), HllNovelty.new(), HllUnlocks.new(), 41, day
		)
		var b := HllFoeDesk.choose(
			HllBattleSections.new(), HllNovelty.new(), HllUnlocks.new(), 41, day
		)
		assert_str(String(a.enemy_id())).is_equal(String(b.enemy_id()))


func test_bosses_rotate_and_gated_ones_wait_for_their_discovery() -> void:
	var arena := HllBattleSections.new()
	var met: Dictionary = {}
	for day in range(1, 12):
		var plan := HllFoeDesk.choose(
			arena, HllBossShared.novelty(arena.bosses), HllBossShared.unlocks(arena.bosses), 8, day
		)
		if not plan.def.tags.has(HllBossBattle.GENERATED_TAG):
			met[plan.def.id] = true
			assert_str(String(plan.def.unlock_id)).is_empty()
	assert_dict(met).contains_keys([&"mismatched_sock_monster", &"dust_bunny_queen"])
	HllBossShared.unlocks(arena.bosses).grant(&"room_kitchen", &"entered_room")
	assert_array(HllBossData.unlocked_boss_ids(HllBossShared.unlocks(arena.bosses))).contains(
		[&"broccoli_lich"]
	)


func test_every_foe_the_desk_makes_starts_a_fight_with_a_lent_skill() -> void:
	var arena := HllBattleSections.new()
	for day in 10:
		var plan := HllFoeDesk.choose(
			arena, HllBossShared.novelty(arena.bosses), HllBossShared.unlocks(arena.bosses), 17, day
		)
		var setup := plan.setup(day, _seats(2, [&"diaper_barrage"]))
		var foe := HllFoe.start_boss(setup)
		assert_str(String(foe.error)).override_failure_message(String(plan.enemy_id())).is_empty()
		assert_array(foe.engine.legal_moves(&"baby_0")).contains([&"diaper_barrage"])


func test_a_boss_fight_without_the_arsenal_refuses_a_lent_skill() -> void:
	var setup := HllBossBattle.Setup.create(
		1,
		_seats(1, [&"diaper_barrage"]),
		HllBossData.boss(&"dust_bunny_queen"),
		HllBossMemory.new(),
		HllNovelty.new(),
		HllUnlocks.new()
	)
	assert_str(String(HllBossBattle.start(setup).error)).is_not_empty()


func test_a_seeded_boss_night_driven_through_the_foe_ends() -> void:
	for seed_value in 20:
		var plan := HllFoeDesk.choose(
			HllBattleSections.new(), HllNovelty.new(), HllUnlocks.new(), seed_value, 1
		)
		var foe := HllFoe.start_boss(plan.setup(seed_value, _seats(2)))
		var now := 0
		var rounds := 0
		while foe.engine.phase == HllBattleEngine.Phase.PLANNING and rounds < 200:
			for id in foe.engine.expected_ids():
				foe.engine.submit(
					id, foe.engine.round_number, &"binky_blast", foe.enemy.id, 1.0, 1.0, false, now
				)
			now += 1000
			foe.tick(now)
			rounds += 1
		assert_int(foe.engine.phase).is_equal(HllBattleEngine.Phase.FINISHED)
		assert_bool(foe.boss.is_finished()).is_true()


# --- scenes count as activities --------------------------------------------------------


func test_the_scene_table_names_only_known_verbless_activities() -> void:
	assert_array(HllSceneActivities.problems(HllEffectsCatalogue.shared())).is_empty()


func test_a_scene_counts_once_a_day_and_never_without_body_states() -> void:
	var engine := HllHouseholdEngine.new()
	var babies: Array[StringName] = [&"ana"]
	assert_str(engine.setup(1, HllHouseholdTuning.load_default(), babies)).is_empty()
	engine.note_scene(&"ana", &"room_kitchen")
	assert_object(engine.effects).is_null()
	assert_str(engine.enable_effects()).is_empty()
	engine.note_scene(&"ana", &"room_kitchen")
	engine.note_scene(&"ana", &"room_kitchen")
	engine.note_scene(&"nobody", &"room_kitchen")
	engine.note_scene(&"ana", &"room_bedroom")
	var tally: Dictionary = engine.effects.data.actors[&"ana"].tally
	assert_dict(tally).is_equal({&"ate_mashed_peas": 1.0})


func test_walking_into_a_room_counts_it_and_tells_the_game() -> void:
	var engine := HllHouseholdEngine.new()
	var babies: Array[StringName] = [&"ana"]
	engine.setup(1, HllHouseholdTuning.load_default(), babies)
	engine.enable_effects()
	var rooms: Array[StringName] = []
	engine.room_entered.connect(func(_a: StringName, room: StringName) -> void: rooms.append(room))
	engine.report_room(&"ana", &"hall")
	engine.report_room(&"ana", &"attic")
	assert_array(rooms).is_equal([&"hall"])
	assert_dict(engine.effects.data.actors[&"ana"].tally).contains_keys([&"played_in_mud"])


# --- save version 5 ----------------------------------------------------------------------


func test_the_v4_fixture_migrates_with_the_three_defaults_and_keeps_the_rest() -> void:
	var bytes := FileAccess.get_file_as_bytes(V4_FIXTURE)
	var loaded := HllSaveCodec.new().decode(bytes, CAMPAIGN)
	assert_int(loaded.status).is_equal(HllSaveCodec.Status.OK)
	assert_int(loaded.version).is_equal(4)
	assert_bool(loaded.migrated).is_true()
	for name: String in HllBattleSections.required_names():
		assert_that(loaded.payload[name]).is_equal(HllBattleSections.defaults()[name])
	assert_int(loaded.payload["campaign"]["day_index"]).is_equal(6)
	var back: HllBattleSections = HllSave.from_payload(loaded.payload)["arena"]
	assert_array(back.sequences.seen).is_empty()
	assert_dict(back.bosses.fights).is_empty()


func test_the_sections_round_trip_through_a_file() -> void:
	var arena := HllBattleSections.new()
	arena.sequences.mark_key(12345)
	arena.sequences.note_kind(&"simon")
	arena.bosses.record_fight(&"dust_bunny_queen", true, 7)
	var engine := HllHouseholdEngine.new()
	var babies: Array[StringName] = [&"ana"]
	engine.setup(2, HllHouseholdTuning.load_default(), babies)
	arena.attach_effects(engine)
	engine.effects.record(&"ana", &"ate_mashed_peas")
	engine.effects.settle(2, 0)
	arena.capture_effects(engine)
	var state := HllSaveSamples.campaign()
	var error := HllSave.save_game(
		state,
		HllSaveSamples.memory(state),
		HllSaveSamples.habits(state),
		PATH,
		null,
		engine,
		null,
		null,
		null,
		null,
		{},
		arena
	)
	assert_int(error).is_equal(OK)
	var back: HllBattleSections = HllSave.load_game(PATH)["arena"]
	assert_bool(back.sequences.has_seen(12345)).is_true()
	assert_int(int(back.bosses.fights["dust_bunny_queen"]["won"])).is_equal(1)
	assert_dict(back.effects).is_equal(HllSaveCodec.revive(HllSaveCodec.plain_data(arena.effects)))
	var again := HllHouseholdEngine.new()
	again.setup(2, HllHouseholdTuning.load_default(), babies)
	assert_str(back.attach_effects(again)).is_empty()
	assert_array(again.effects.active(&"ana")).is_equal(engine.effects.active(&"ana"))


func test_a_v5_save_missing_a_section_is_invalid() -> void:
	for name: String in HllBattleSections.required_names():
		var body := HllSaveSamples.payload()
		body.erase(name)
		assert_bool(HllSaveCodec.new().encode(CAMPAIGN, body).ok()).is_false()


func test_a_damaged_section_falls_back_to_its_default() -> void:
	var payload := HllSaveSamples.payload()
	payload["bosses"] = {"version": 99}
	payload["effects"] = {"bad": true}
	payload["sequences"] = "nope"
	var problems: Array = []
	var arena := HllBattleSections.from_payload(payload, problems)
	assert_int(problems.size()).is_equal(3)
	assert_dict(arena.bosses.to_dict()).is_equal(HllBossMemory.new().to_dict())
	assert_dict(arena.effects).is_equal(HllEffectsData.default_section())


func test_seeded_fuzz_of_the_sections_never_breaks_loading() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var junk: Array = [null, 1, -3, 2.5, "x", [], {}, {"version": 1}, [1, "a"], true]
	for i in 300:
		var payload := HllBattleSections.defaults()
		var name: String = HllBattleSections.required_names()[rng.randi_range(0, 2)]
		var section: Variant = payload[name]
		if section is Dictionary and rng.randf() < 0.7 and not (section as Dictionary).is_empty():
			var keys: Array = (section as Dictionary).keys()
			(section as Dictionary)[keys[rng.randi_range(0, keys.size() - 1)]] = junk[
				rng.randi_range(0, junk.size() - 1)
			]
		else:
			payload[name] = junk[rng.randi_range(0, junk.size() - 1)]
		var arena := HllBattleSections.from_payload(payload)
		assert_str(HllSchema.validate(arena.state(), HllBattleSections.state_spec())).is_empty()
		var state := HllBattleSections.from_state(arena.state())
		assert_dict(state.state()).is_equal(arena.state())


func test_the_next_generation_keeps_patterns_and_bosses_but_not_body_states() -> void:
	var old := HllSaveSamples.payload()
	old["sequences"] = {"version": 1, "seen": [7, 8], "recent": ["mash"]}
	old["effects"]["settles"] = 4
	var next := HllBattleSections.inherit(old)
	assert_dict(next["sequences"]).is_equal(old["sequences"])
	assert_dict(next["bosses"]).is_equal(old["bosses"])
	assert_dict(next["effects"]).is_equal(HllEffectsData.default_section())


func test_a_checkpoint_carries_the_sections_and_an_old_one_gets_defaults() -> void:
	var spec: Dictionary = HllCheckpoint.schema()["fields"]
	assert_bool(spec.has("arena")).is_true()
	assert_dict(HllCheckpoint.arena_of({})).is_equal(HllBattleSections.empty_state())
	var arena := HllBattleSections.new()
	arena.sequences.mark_key(99)
	var kept := HllCheckpoint.arena_of({"arena": arena.state()})
	assert_bool(HllBattleSections.from_state(kept).sequences.has_seen(99)).is_true()
