extends GdUnitTestSuite
## HllUnlocks: the interface other workers gate content by, and its saved form.

const SEED: int = 20261206
const ITERATIONS: int = 200

var unlocks: HllUnlocks


func before_test() -> void:
	unlocks = HllUnlocks.new()


func test_nothing_is_open_at_first() -> void:
	assert_bool(unlocks.is_unlocked(&"room_attic")).is_false()
	assert_int(unlocks.count()).is_equal(0)


func test_grant_opens_and_remembers_the_cause() -> void:
	unlocks.day = 4
	assert_bool(unlocks.grant(&"room_attic", "the party found a ladder")).is_true()
	assert_bool(unlocks.is_unlocked(&"room_attic")).is_true()
	assert_str(unlocks.cause_of(&"room_attic")).is_equal("the party found a ladder")
	assert_int(unlocks.day_of(&"room_attic")).is_equal(4)


func test_granting_twice_keeps_the_first_cause() -> void:
	unlocks.grant(&"verb_throw", "first")
	assert_bool(unlocks.grant(&"verb_throw", "second")).is_false()
	assert_str(unlocks.cause_of(&"verb_throw")).is_equal("first")
	assert_str(unlocks.try_grant(&"verb_throw", "third")).is_equal("already unlocked")
	assert_int(unlocks.count()).is_equal(1)


func test_invalid_requests_change_nothing() -> void:
	assert_bool(unlocks.grant(&"Room Attic", "cause")).is_false()
	assert_bool(unlocks.grant(&"", "cause")).is_false()
	assert_bool(unlocks.grant(&"room_attic", "")).is_false()
	assert_bool(unlocks.grant(&"room_attic", "   ")).is_false()
	assert_bool(unlocks.grant(&"room_attic", "x".repeat(HllUnlocks.MAX_CAUSE + 1))).is_false()
	assert_int(unlocks.count()).is_equal(0)
	assert_bool(unlocks.grant(&"room_attic", "x".repeat(HllUnlocks.MAX_CAUSE))).is_true()


func test_the_list_has_a_cap_and_recovers_after_it() -> void:
	for i in HllUnlocks.MAX_UNLOCKS:
		assert_bool(unlocks.grant(StringName("thing_%d" % i), "because")).is_true()
	assert_bool(unlocks.grant(&"one_too_many", "because")).is_false()
	assert_bool(unlocks.is_unlocked(&"one_too_many")).is_false()
	assert_bool(unlocks.is_unlocked(&"thing_0")).is_true()
	unlocks.clear()
	assert_bool(unlocks.grant(&"one_too_many", "because")).is_true()


func test_ids_are_sorted_and_in_order_follows_the_grants() -> void:
	unlocks.grant(&"verb_b", "x")
	unlocks.grant(&"verb_a", "x")
	unlocks.grant(&"verb_c", "x")
	assert_array(unlocks.ids()).is_equal([&"verb_a", &"verb_b", &"verb_c"])
	assert_array(unlocks.in_order()).is_equal([&"verb_b", &"verb_a", &"verb_c"])


func test_round_trip_through_save_text() -> void:
	unlocks.day = 2
	unlocks.grant(&"room_attic", "found the ladder")
	unlocks.day = 9
	unlocks.grant(&"boss_vacuum", "hid from it")
	var data := HllWorldFixtures.through_save_text(unlocks.to_dict())
	var other := HllUnlocks.new()
	assert_str(other.load_dict(data)).is_empty()
	assert_array(other.in_order()).is_equal([&"room_attic", &"boss_vacuum"])
	assert_str(other.cause_of(&"boss_vacuum")).is_equal("hid from it")
	assert_int(other.day_of(&"boss_vacuum")).is_equal(9)
	assert_bool(other.grant(&"verb_new", "x")).is_true()
	assert_array(other.in_order()).is_equal([&"room_attic", &"boss_vacuum", &"verb_new"])


func test_default_dict_loads_as_empty() -> void:
	unlocks.grant(&"room_attic", "x")
	assert_str(unlocks.load_dict(HllUnlocks.default_dict())).is_empty()
	assert_int(unlocks.count()).is_equal(0)


func test_bad_data_is_refused_and_the_list_survives() -> void:
	unlocks.grant(&"room_attic", "kept")
	var bad: Array[Variant] = [
		null,
		[],
		{},
		{"entries": {}, "next_seq": 0},
		{"entries": {"Bad Id": {"cause": "x", "day": 0, "seq": 1}}, "next_seq": 2},
		{"entries": {"ok_id": {"cause": "x", "day": 0, "seq": 5}}, "next_seq": 2},
		{"entries": {"ok_id": {"cause": "", "day": 0, "seq": 1}}, "next_seq": 2},
		{"entries": {"ok_id": {"cause": "x", "day": -1, "seq": 1}}, "next_seq": 2},
		{
			"entries":
			{
				"a_id": {"cause": "x", "day": 0, "seq": 1},
				"b_id": {"cause": "x", "day": 0, "seq": 1},
			},
			"next_seq": 3,
		},
		{"entries": {"ok_id": {"cause": "x", "day": 0, "seq": 1, "extra": 1}}, "next_seq": 2},
		{"entries": {}, "next_seq": 2, "extra": true},
	]
	for data: Variant in bad:
		assert_str(unlocks.load_dict(data)).is_not_empty()
		assert_bool(unlocks.is_unlocked(&"room_attic")).is_true()
		assert_str(unlocks.cause_of(&"room_attic")).is_equal("kept")


func test_random_data_never_loads_a_bad_list() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED)
	var rng := HllTestRng.new(seed_value)
	var valid := HllUnlocks.new()
	valid.grant(&"room_attic", "x")
	valid.grant(&"verb_throw", "y")
	for i in HllFuzz.env_iterations(ITERATIONS):
		var data: Variant = HllFuzz.mutate_variant(rng, valid.to_dict(), 0.3)
		if i % 4 == 0:
			data = HllFuzz.random_variant(rng)
		var target := HllUnlocks.new()
		var problem := target.load_dict(data)
		if problem.is_empty():
			# Whatever loaded must be usable and must save again.
			assert_str(HllSchema.validate(target.to_dict(), HllUnlocks.schema())).is_empty()
			assert_bool(target.grant(&"verb_next", "ok")).is_true()
		else:
			assert_int(target.count()).is_equal(0)
