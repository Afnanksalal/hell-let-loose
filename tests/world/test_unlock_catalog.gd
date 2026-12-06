extends GdUnitTestSuite
## The one list of unlock ids (D232): every id the content needs can be opened by something,
## the rooms of the house open their ids, and the bosses that need rooms can be met.


func test_every_unlock_the_shipped_content_needs_can_be_granted() -> void:
	assert_array(HllUnlockCatalog.problems()).is_empty()


func test_every_boss_and_item_gate_is_in_the_grantable_list() -> void:
	var can := HllUnlockCatalog.grantable()
	for id: Variant in HllUnlockCatalog.referenced():
		assert_bool(can.has(id)).override_failure_message(String(id)).is_true()
	for id in HllItemCatalog.shared().unlock_ids():
		assert_bool(can.has(id)).override_failure_message(String(id)).is_true()


func test_a_gate_nothing_can_open_is_reported() -> void:
	var registry := HllContent.load_all()
	var def := HllBossData.boss(&"vacuum_wraith", registry)
	var kept := def.unlock_id
	def.unlock_id = &"room_moon_base"
	var problems := HllUnlockCatalog.problems(registry)
	def.unlock_id = kept
	assert_int(problems.size()).is_equal(1)
	assert_str(problems[0]).contains("room_moon_base")
	assert_str(problems[0]).contains("vacuum_wraith")


func test_rooms_open_their_ids_and_the_bedroom_is_the_parents() -> void:
	assert_str(String(HllUnlockCatalog.room_unlock(&"closet"))).is_equal("room_closet")
	assert_str(String(HllUnlockCatalog.room_unlock(&"bathroom"))).is_equal("room_bathroom")
	assert_str(String(HllUnlockCatalog.room_unlock(&"bedroom"))).is_equal("room_parents_bedroom")
	assert_str(String(HllUnlockCatalog.boss_unlock(&"vacuum_wraith"))).is_equal(
		"beat_vacuum_wraith"
	)
	var can := HllUnlockCatalog.grantable()
	for room in HllHouseLayout.FLOOR_ROOMS:
		assert_bool(can.has(HllUnlockCatalog.room_unlock(room))).is_true()


func test_every_room_of_the_household_is_on_the_floor_plan() -> void:
	for room in HllHouseholdTuning.ROOMS:
		assert_bool(HllHouseLayout.FLOOR_ROOMS.has(room)).override_failure_message(room).is_true()
		var anchor := HllHouseLayout.room_anchor(room)
		assert_str(String(HllHouseLayout.room_at(anchor))).is_equal(String(room))
		assert_int(HllParentRoutine.hops(&"nursery", room)).is_greater_equal(0)


func test_every_boss_can_be_reached_by_walking_the_house_and_winning() -> void:
	var unlocks := HllUnlocks.new()
	var open := func() -> Array[StringName]: return HllBossData.unlocked_boss_ids(unlocks)
	var reachable: Dictionary = {}
	for id in open.call():
		reachable[id] = true
	for room in HllHouseLayout.FLOOR_ROOMS:
		unlocks.grant(HllUnlockCatalog.room_unlock(room), HllUnlockCatalog.ROOM_CAUSE)
	for _round in HllBossData.boss_ids().size():
		for id: StringName in open.call():
			reachable[id] = true
			unlocks.grant(HllUnlockCatalog.boss_unlock(id), "boss_defeated")
	for id in HllBossData.boss_ids():
		assert_bool(reachable.has(id)).override_failure_message(String(id)).is_true()


func test_walking_into_a_room_opens_it_in_the_world_list_and_its_boss() -> void:
	var front := HllBattleFront.new()
	var unlocks := HllUnlocks.new()
	front.unlocks = unlocks
	assert_array(HllBossData.unlocked_boss_ids(unlocks)).not_contains([&"vacuum_wraith"])
	front.on_room_entered(&"closet")
	front.on_room_entered(&"closet")
	assert_bool(unlocks.is_unlocked(&"room_closet")).is_true()
	assert_str(unlocks.cause_of(&"room_closet")).is_equal(HllUnlockCatalog.ROOM_CAUSE)
	assert_int(unlocks.count()).is_equal(1)
	assert_array(HllBossData.unlocked_boss_ids(unlocks)).contains([&"vacuum_wraith"])
	front.on_room_entered(&"bedroom")
	assert_array(HllBossData.unlocked_boss_ids(unlocks)).contains([&"mirror_baby"])


func test_the_foe_desk_marks_the_shared_history() -> void:
	var novelty := HllNovelty.new()
	var plan := HllFoeDesk.choose(HllBattleSections.new(), novelty, HllUnlocks.new(), 5, 1)
	assert_object(plan).is_not_null()
	var key := String(plan.enemy_id())
	assert_int(novelty.seen_count(HllEnemyGenerator.NOVELTY_BOSS, key)).is_equal(1)
