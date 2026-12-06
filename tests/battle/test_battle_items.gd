extends GdUnitTestSuite
## The warm bottle: ledger first, then the engine wakes the baby.

const ANA: StringName = &"baby_0"
const BO: StringName = &"baby_1"


func _ledger() -> HllItemLedger:
	var ledger := HllBattleItems.new_ledger()
	var ids: Array[StringName] = [ANA, BO]
	assert_array(HllBattleItems.restock(ledger, ids, 0)).is_empty()
	return ledger


func _down(engine: HllBattleEngine, id: StringName) -> void:
	var member := engine.fighter(id)
	member.hp = 0
	member.downed = true


func test_restock_gives_each_baby_one_bottle() -> void:
	var ledger := _ledger()
	assert_str(String(HllBattleItems.bottle_of(ledger, ANA))).is_equal("bottle_baby_0_0")
	assert_str(String(HllBattleItems.bottle_of(ledger, BO))).is_equal("bottle_baby_1_0")
	assert_array(ledger.check_invariants()).is_empty()


## A bottle a reload put down (its baby is not seated in the household) is picked up again at
## the next restock instead of a new one being made, so reloading never adds a bottle.
func test_restock_picks_up_a_bottle_a_reload_put_down() -> void:
	var ledger := _ledger()
	ledger.add_spot(&"nursery_floor")
	assert_str(ledger.remove_actor(BO, &"nursery_floor")).is_empty()
	assert_str(String(ledger.holder_of(&"bottle_baby_1_0"))).is_empty()
	var ids: Array[StringName] = [ANA, BO]
	assert_array(HllBattleItems.restock(ledger, ids, 5)).is_empty()
	assert_str(String(HllBattleItems.bottle_of(ledger, BO))).is_equal("bottle_baby_1_0")
	assert_int(ledger.item_ids().size()).is_equal(2)
	assert_array(ledger.check_invariants()).is_empty()


## A used bottle is gone and is not picked up: the next day makes a new one.
func test_restock_does_not_pick_up_a_used_bottle() -> void:
	var ledger := _ledger()
	var engine := HllBattleFixture.engine(1, 2)
	_down(engine, BO)
	assert_str(HllBattleItems.revive(ledger, engine, ANA, BO, &"r1")).is_empty()
	var ids: Array[StringName] = [ANA, BO]
	assert_array(HllBattleItems.restock(ledger, ids, 2)).is_empty()
	assert_str(String(HllBattleItems.bottle_of(ledger, ANA))).is_equal("bottle_baby_0_2")
	assert_bool(ledger.is_gone(&"bottle_baby_0_0")).is_true()


func test_restock_twice_does_not_add_a_second_bottle() -> void:
	var ledger := _ledger()
	var ids: Array[StringName] = [ANA, BO]
	assert_array(HllBattleItems.restock(ledger, ids, 1)).is_empty()
	assert_int(ledger.held_by(ANA).size()).is_equal(1)
	assert_int(ledger.item_ids().size()).is_equal(2)


func test_restock_replaces_a_used_bottle_on_the_next_day() -> void:
	var ledger := _ledger()
	var engine := HllBattleFixture.engine(1, 2)
	_down(engine, BO)
	assert_str(HllBattleItems.revive(ledger, engine, ANA, BO, &"r1")).is_empty()
	assert_str(String(HllBattleItems.bottle_of(ledger, ANA))).is_empty()
	var ids: Array[StringName] = [ANA, BO]
	assert_array(HllBattleItems.restock(ledger, ids, 1)).is_empty()
	assert_str(String(HllBattleItems.bottle_of(ledger, ANA))).is_equal("bottle_baby_0_1")


func test_a_bottle_wakes_a_downed_friend_with_half_hp() -> void:
	var ledger := _ledger()
	var engine := HllBattleFixture.engine(2, 2)
	_down(engine, BO)
	assert_str(HllBattleItems.revive(ledger, engine, ANA, BO, &"r1")).is_empty()
	var bo := engine.fighter(BO)
	assert_bool(bo.downed).is_false()
	assert_int(bo.hp).is_equal(450)
	assert_bool(HllBattleFixture.has_event(engine, &"revived", &"bottle_baby_0_0")).is_true()
	assert_bool(ledger.is_gone(&"bottle_baby_0_0")).is_true()
	assert_array(engine.check_invariants()).is_empty()


func test_the_bottle_is_spent_once() -> void:
	var ledger := _ledger()
	var engine := HllBattleFixture.engine(3, 3)
	_down(engine, BO)
	_down(engine, &"baby_2")
	assert_str(HllBattleItems.revive(ledger, engine, ANA, BO, &"r1")).is_empty()
	assert_str(HllBattleItems.revive(ledger, engine, ANA, &"baby_2", &"r2")).is_equal("no bottle")
	assert_bool(engine.fighter(&"baby_2").downed).is_true()


func test_a_refused_revive_keeps_the_bottle() -> void:
	var ledger := _ledger()
	var engine := HllBattleFixture.engine(4, 2)
	assert_str(HllBattleItems.revive(ledger, engine, ANA, BO, &"r1")).is_equal("bad_target")
	assert_str(HllBattleItems.revive(ledger, engine, ANA, &"nobody", &"r2")).is_equal("bad_target")
	assert_str(HllBattleItems.revive(ledger, engine, ANA, engine.enemy_id, &"r3")).is_equal(
		"bad_target"
	)
	assert_str(String(HllBattleItems.bottle_of(ledger, ANA))).is_equal("bottle_baby_0_0")


func test_a_downed_baby_cannot_use_a_bottle() -> void:
	var ledger := _ledger()
	var engine := HllBattleFixture.engine(5, 2)
	_down(engine, ANA)
	assert_str(HllBattleItems.revive(ledger, engine, ANA, BO, &"r1")).is_equal("downed")
	assert_str(String(HllBattleItems.bottle_of(ledger, ANA))).is_not_empty()


func test_a_baby_without_a_bottle_cannot_revive() -> void:
	var ledger := HllBattleItems.new_ledger()
	var engine := HllBattleFixture.engine(6, 2)
	_down(engine, BO)
	assert_str(HllBattleItems.revive(ledger, engine, ANA, BO, &"r1")).is_equal("no bottle")


func test_nothing_can_be_revived_after_the_battle() -> void:
	var ledger := _ledger()
	var engine := HllBattleFixture.engine(7, 2)
	_down(engine, BO)
	engine.fighter(engine.enemy_id).hp = 0
	HllBattleFixture.expire(engine)
	assert_int(engine.phase).is_equal(HllBattleEngine.Phase.FINISHED)
	assert_str(HllBattleItems.revive(ledger, engine, ANA, BO, &"r1")).is_equal("wrong_phase")
	assert_str(String(HllBattleItems.bottle_of(ledger, ANA))).is_not_empty()


func test_a_revived_baby_acts_in_the_same_round() -> void:
	var ledger := _ledger()
	var engine := HllBattleFixture.engine(8, 2)
	_down(engine, BO)
	assert_str(HllBattleItems.revive(ledger, engine, ANA, BO, &"r1")).is_empty()
	assert_array(engine.expected_ids()).is_equal([ANA, BO])
	assert_bool(HllBattleFixture.act(engine, BO, &"binky_blast").accepted).is_true()


func test_the_engine_refuses_to_revive_without_the_ledger_step_being_legal() -> void:
	var engine := HllBattleFixture.engine(9, 2)
	var receipt := engine.revive_with_item(ANA, BO, &"bottle_x")
	assert_bool(receipt.accepted).is_false()
	assert_str(String(receipt.reason)).is_equal("bad_target")
	assert_bool(HllBattleFixture.has_event(engine, &"revived")).is_false()


func test_the_saved_ledger_keeps_a_bottle_across_a_restore() -> void:
	var ledger := _ledger()
	var copy := HllBattleItems.new_ledger()
	assert_str(copy.restore(ledger.to_dict())).is_empty()
	var ids: Array[StringName] = [ANA, BO]
	assert_array(HllBattleItems.restock(copy, ids, 0)).is_empty()
	assert_str(String(HllBattleItems.bottle_of(copy, ANA))).is_equal("bottle_baby_0_0")
