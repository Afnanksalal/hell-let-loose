# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## Keepsakes made from real memories: what makes one, the three uses, their limits and
## cooldowns, idempotence, heirlooms across a generation, and the saved section.

const STORY: StringName = &"story_ep1_day_sock_trail"
const FOE: StringName = &"foe_sock_monster"
const FRIEND: StringName = &"friend_dog"
const HABIT: StringName = &"sneak"
const SKILL: StringName = &"tantrum_wail"

const STATUS := HllSocialResult.Status

var w: HllSocialSamples.World
var ks: HllKeepsakes


func before_test() -> void:
	w = HllSocialSamples.rich_world()
	ks = w.social.keepsakes


func _item(memory_id: StringName) -> Dictionary:
	return ks.items[String(HllSocialSamples.keepsake_of(w, memory_id))]


func _restore(memory_id: StringName, event: String = "") -> HllSocialResult:
	var id := HllSocialSamples.keepsake_of(w, memory_id)
	var event_id := event if not event.is_empty() else HllSocialSamples.event_id()
	return ks.use_restore(id, memory_id, event_id, w.book, w.state)


func _bond_pair() -> void:
	w.social.trust.ensure(&"ana", &"baby", &"bo", &"baby", w.state.day_index)


func test_each_real_memory_makes_the_keepsake_its_anchor_or_kind_names() -> void:
	assert_str(_item(STORY)["kind"]).is_equal("photo")
	assert_str(_item(FRIEND)["kind"]).is_equal("photo")
	assert_str(_item(FOE)["kind"]).is_equal("toy")
	assert_str(_item(HABIT)["kind"]).is_equal("blanket")
	assert_str(_item(SKILL)["kind"]).is_equal("scribble")
	assert_int(ks.items.size()).is_equal(5)


func test_a_keepsake_starts_with_its_kinds_charges_and_remembers_its_memory() -> void:
	var item := _item(STORY)
	assert_int(item["charges"]).is_equal(3)
	assert_str(item["memory"]).is_equal(String(STORY))
	assert_str(item["memory_kind"]).is_equal("story")
	assert_int(item["generation"]).is_equal(1)
	assert_bool(item["heirloom"]).is_false()
	assert_int(item["uses"]).is_equal(0)


func test_a_memory_makes_only_one_keepsake_ever() -> void:
	var again := ks.make_from_memory(w.book, STORY, 1, 7)
	assert_int(again.status).is_equal(STATUS.DUPLICATE)
	assert_bool(again.duplicate).is_true()
	assert_array(ks.sync(w.book, 1, 7)).is_empty()
	assert_int(ks.items.size()).is_equal(5)


func test_an_unknown_memory_makes_nothing() -> void:
	assert_int(ks.make_from_memory(w.book, &"nothing_here", 1, 7).status).is_equal(STATUS.UNKNOWN)


func test_a_faint_memory_is_too_faint_to_keep() -> void:
	var faint := HllSocialSamples.world(3)
	var id := HllSocialSamples.story_memory(faint, "ep1_other")
	for i in 40:
		faint.state.day_index += 1
		faint.memory.end_day(faint.state)
		faint.book.end_day(faint.state)
		if faint.book.strength_of(id) < 0.3:
			break
	assert_float(faint.book.strength_of(id)).is_less(0.3)
	assert_float(faint.book.strength_of(id)).is_greater(0.0)
	var made := faint.social.keepsakes.make_from_memory(faint.book, id, 1, 3)
	assert_int(made.status).is_equal(STATUS.LOCKED)
	assert_dict(faint.social.keepsakes.items).is_empty()


func test_the_household_can_only_hold_so_many() -> void:
	var big := HllSocialSamples.world(5)
	for i in 30:
		HllSocialSamples.skill_memory(big, "move_%d" % i)
	var made := big.social.keepsakes.sync(big.book, 1, 5)
	assert_int(made.size()).is_equal(int(HllSocialSamples.data().keepsakes["limits"]["max_held"]))
	var more := big.social.keepsakes.make_from_memory(big.book, &"move_9", 1, 5)
	assert_int(more.status).is_equal(STATUS.LIMIT)


func test_a_nickname_is_deterministic_from_the_seed() -> void:
	var a := HllSocialSamples.rich_world(11)
	var b := HllSocialSamples.rich_world(11)
	var c := HllSocialSamples.rich_world(12)
	var id := HllSocialSamples.keepsake_of(a, STORY)
	assert_str(a.social.keepsakes.display_name(id)).is_equal(b.social.keepsakes.display_name(id))
	assert_str(a.social.keepsakes.display_name(id)).is_not_empty()
	var names: Dictionary = {}
	for seed_value in 20:
		var other := HllSocialSamples.rich_world(seed_value)
		names[other.social.keepsakes.display_name(HllSocialSamples.keepsake_of(other, STORY))] = true
	assert_int(names.size()).is_greater(4)
	assert_str(c.social.keepsakes.display_name(&"keepsake_999")).is_empty()


func test_restoring_a_faded_memory_brings_it_back_and_costs_a_charge() -> void:
	assert_bool(HllSocialSamples.fade_until_restorable(w, STORY)).is_true()
	var result := _restore(STORY)
	assert_int(result.status).is_equal(STATUS.OK)
	assert_float(w.book.strength_of(STORY)).is_equal(w.rules.recovery_to)
	assert_int(_item(STORY)["charges"]).is_equal(2)
	assert_int(_item(STORY)["uses"]).is_equal(1)
	assert_str(result.data["memory"]).is_equal(String(STORY))
	assert_bool(result.data["spent"]).is_false()


func test_a_strong_memory_is_not_restored_and_nothing_is_spent() -> void:
	var result := _restore(STORY)
	assert_int(result.status).is_equal(STATUS.NOT_ALLOWED)
	assert_str(result.reason).contains("still remembered")
	assert_int(_item(STORY)["charges"]).is_equal(3)
	assert_int(_item(STORY)["uses"]).is_equal(0)


func test_restoring_twice_with_one_event_id_counts_once() -> void:
	HllSocialSamples.fade_until_restorable(w, STORY)
	var first := _restore(STORY, "t_retry_1")
	var again := _restore(STORY, "t_retry_1")
	assert_bool(first.ok()).is_true()
	assert_int(again.status).is_equal(STATUS.DUPLICATE)
	assert_bool(again.duplicate).is_true()
	assert_int(_item(STORY)["charges"]).is_equal(2)


func test_a_keepsake_cannot_restore_another_memory() -> void:
	HllSocialSamples.fade_until_restorable(w, FOE)
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	var result := ks.use_restore(photo, FOE, HllSocialSamples.event_id(), w.book, w.state)
	assert_int(result.status).is_equal(STATUS.NOT_ALLOWED)
	assert_str(result.reason).contains("not its memory")


func test_a_kind_without_the_restore_use_cannot_restore() -> void:
	var blanket := HllSocialSamples.keepsake_of(w, HABIT)
	var result := ks.use_restore(blanket, HABIT, HllSocialSamples.event_id(), w.book, w.state)
	assert_int(result.status).is_equal(STATUS.NOT_ALLOWED)
	assert_str(result.reason).contains("cannot do that")


func test_a_keepsake_must_rest_between_uses() -> void:
	_bond_pair()
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	var first := ks.use_bond(photo, &"ana", &"bo", HllSocialSamples.event_id(), w.social.trust, 1)
	assert_bool(first.ok()).is_true()
	var soon := ks.use_bond(photo, &"ana", &"bo", HllSocialSamples.event_id(), w.social.trust, 2)
	assert_int(soon.status).is_equal(STATUS.TOO_SOON)
	var later := ks.use_bond(photo, &"ana", &"bo", HllSocialSamples.event_id(), w.social.trust, 3)
	assert_bool(later.ok()).is_true()


func test_a_keepsake_runs_out_of_charges_and_is_retired_at_the_end_of_the_day() -> void:
	_bond_pair()
	var toy := HllSocialSamples.keepsake_of(w, SKILL)
	var day := 1
	for i in 2:
		var used := ks.use_bond(
			toy, &"ana", &"bo", HllSocialSamples.event_id(), w.social.trust, day
		)
		assert_bool(used.ok()).is_true()
		day += 2
	var empty := ks.use_bond(toy, &"ana", &"bo", HllSocialSamples.event_id(), w.social.trust, day)
	assert_int(empty.status).is_equal(STATUS.EMPTY)
	assert_array(ks.uses_of(toy)).is_empty()
	assert_array(ks.end_day(day)).contains_exactly([String(toy)])
	assert_bool(ks.items.has(String(toy))).is_false()
	assert_int(ks.make_from_memory(w.book, SKILL, day, 1).status).is_equal(STATUS.DUPLICATE)


func test_only_so_many_keepsakes_may_be_used_in_a_day() -> void:
	var pairs: Array[Array] = [[&"ana", &"bo"], [&"ana", &"cy"], [&"bo", &"cy"], [&"ana", &"di"]]
	var results: Array[HllSocialResult] = []
	var memories: Array[StringName] = [STORY, FRIEND, FOE, HABIT]
	for i in 4:
		var a: StringName = pairs[i][0]
		var b: StringName = pairs[i][1]
		w.social.trust.ensure(a, &"baby", b, &"baby", 1)
		var id := HllSocialSamples.keepsake_of(w, memories[i])
		results.append(ks.use_bond(id, a, b, HllSocialSamples.event_id(), w.social.trust, 1))
	for i in 3:
		assert_bool(results[i].ok()).is_true()
	assert_int(results[3].status).is_equal(STATUS.LIMIT)
	assert_int(ks.uses_count).is_equal(3)
	var next_day := ks.use_bond(
		HllSocialSamples.keepsake_of(w, HABIT),
		&"ana",
		&"di",
		HllSocialSamples.event_id(),
		w.social.trust,
		2
	)
	assert_bool(next_day.ok()).is_true()
	assert_int(ks.uses_count).is_equal(1)


func test_a_callback_scene_opens_once_and_names_its_unlock() -> void:
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	var result := ks.use_callback(photo, &"sock_reunion", HllSocialSamples.event_id(), 1)
	assert_bool(result.ok()).is_true()
	assert_str(result.data["unlock"]).is_equal("callback_sock_reunion")
	assert_array(ks.callbacks_done).contains_exactly(["sock_reunion"])
	var friend := HllSocialSamples.keepsake_of(w, FRIEND)
	var twice := ks.use_callback(friend, &"sock_reunion", HllSocialSamples.event_id(), 1)
	assert_int(twice.status).is_equal(STATUS.NOT_ALLOWED)
	assert_int(_item(FRIEND)["charges"]).is_equal(3)


func test_a_callback_must_fit_the_keepsake_and_its_memory() -> void:
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	var wrong_kind := ks.use_callback(photo, &"monster_rematch", HllSocialSamples.event_id(), 1)
	assert_int(wrong_kind.status).is_equal(STATUS.NOT_ALLOWED)
	var unknown := ks.use_callback(photo, &"made_up_scene", HllSocialSamples.event_id(), 1)
	assert_int(unknown.status).is_equal(STATUS.UNKNOWN)
	assert_array(ks.callbacks_for(photo)).contains_exactly_in_any_order(
		[&"sock_reunion", &"granny_gossip", &"midnight_snack_flashback"]
	)


func test_a_bond_keepsake_raises_trust_by_its_amount() -> void:
	_bond_pair()
	var before := w.social.trust.value_of(&"ana", &"bo")
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	var result := ks.use_bond(photo, &"ana", &"bo", HllSocialSamples.event_id(), w.social.trust, 1)
	assert_bool(result.ok()).is_true()
	assert_int(result.data["delta"]).is_equal(8)
	assert_int(w.social.trust.value_of(&"ana", &"bo")).is_equal(before + 8)
	assert_int(ks.bond_amount(photo)).is_equal(8)


func test_a_bond_needs_a_relationship_and_a_failed_bond_costs_nothing() -> void:
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	var result := ks.use_bond(photo, &"ana", &"bo", HllSocialSamples.event_id(), w.social.trust, 1)
	assert_int(result.status).is_equal(STATUS.UNKNOWN)
	assert_int(_item(STORY)["charges"]).is_equal(3)
	assert_int(ks.uses_count).is_equal(0)


func test_bad_input_is_refused_and_changes_nothing() -> void:
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	var before := ks.to_dict()
	assert_int(ks.use_callback(photo, &"sock_reunion", "BAD ID", 1).status).is_equal(STATUS.INVALID)
	assert_int(ks.use_callback(photo, &"sock_reunion", "t_ok_1", -1).status).is_equal(
		STATUS.INVALID
	)
	assert_int(ks.use_callback(&"keepsake_77", &"sock_reunion", "t_ok_2", 1).status).is_equal(
		STATUS.UNKNOWN
	)
	assert_dict(ks.to_dict()).is_equal(before)


func test_a_generation_change_keeps_the_best_loved_as_heirlooms() -> void:
	_bond_pair()
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	ks.use_bond(photo, &"ana", &"bo", HllSocialSamples.event_id(), w.social.trust, 1)
	ks.use_callback(photo, &"sock_reunion", HllSocialSamples.event_id(), 3)
	var strengths: Dictionary = {}
	for id: StringName in w.book.records:
		strengths[String(id)] = w.book.strength_of(id)
	var carried := ks.next_generation(strengths, 2)
	assert_int((carried["kept"] as Array).size()).is_equal(3)
	assert_int((carried["dropped"] as Array).size()).is_equal(2)
	assert_array(carried["kept"]).contains(String(photo))
	assert_int(ks.generation).is_equal(2)
	assert_array(ks.callbacks_done).is_empty()
	for id: String in carried["kept"]:
		assert_bool(ks.items[id]["heirloom"]).is_true()
	for id: String in carried["dropped"]:
		assert_bool(ks.items.has(id)).is_false()


func test_an_heirloom_has_fewer_uses_fewer_charges_and_a_weaker_effect() -> void:
	var strengths: Dictionary = {}
	for id: StringName in w.book.records:
		strengths[String(id)] = w.book.strength_of(id)
	ks.next_generation(strengths, 2)
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	assert_bool(ks.items.has(String(photo))).is_true()
	assert_int(_item(STORY)["charges"]).is_equal(2)
	assert_array(ks.uses_of(photo)).contains_exactly_in_any_order(
		[&"unlock_callback", &"boost_bond"]
	)
	assert_int(ks.bond_amount(photo)).is_equal(4)
	var fresh := HllSocialSamples.world(1)
	fresh.social.trust.ensure(&"ana", &"baby", &"bo", &"baby", 5)
	var restore := ks.use_restore(
		photo, STORY, HllSocialSamples.event_id(), fresh.book, fresh.state
	)
	assert_int(restore.status).is_equal(STATUS.NOT_ALLOWED)
	var bond := ks.use_bond(
		photo, &"ana", &"bo", HllSocialSamples.event_id(), fresh.social.trust, 5
	)
	assert_int(bond.data["delta"]).is_equal(4)
	assert_bool(bond.data["heirloom"]).is_true()


func test_an_heirloom_stays_an_heirloom_and_old_ones_make_room_for_new_ones() -> void:
	var strengths: Dictionary = {}
	for id: StringName in w.book.records:
		strengths[String(id)] = w.book.strength_of(id)
	ks.next_generation(strengths, 2)
	var first_round := ks.heirlooms()
	assert_int(first_round.size()).is_equal(3)
	ks.next_generation(strengths, 3)
	assert_int(ks.heirlooms().size()).is_less_equal(
		int(HllSocialSamples.data().keepsakes["limits"]["max_heirlooms"])
	)
	assert_array(ks.heirlooms()).is_equal(first_round)
	assert_int(ks.generation).is_equal(3)


func test_the_section_saves_validates_and_loads_the_same() -> void:
	_bond_pair()
	var photo := HllSocialSamples.keepsake_of(w, STORY)
	ks.use_callback(photo, &"sock_reunion", HllSocialSamples.event_id(), 1)
	var saved := ks.to_dict()
	assert_str(HllKeepsakes.problem_with(saved, HllSocialSamples.data())).is_empty()
	var loaded := HllKeepsakes.from_dict(saved, HllSocialSamples.data())
	assert_dict(loaded.to_dict()).is_equal(saved)
	(
		assert_str(HllKeepsakes.problem_with(HllKeepsakes.empty_dict(), HllSocialSamples.data()))
		. is_empty()
	)


func test_a_damaged_section_is_refused_with_a_reason() -> void:
	var good := ks.to_dict()
	var data := HllSocialSamples.data()
	var key := String(HllSocialSamples.keepsake_of(w, STORY))
	var cases: Array[Array] = [
		[["items", key, "charges"], 99, "charges"],
		[["items", key, "kind"], "sock", "unknown kind"],
		[["items", key, "id"], "keepsake_42", "wrong id"],
		[["items", key, "nick"], [0], "nick"],
		[["items", key, "nick"], [0, 99], "nick"],
		[["items", key, "generation"], 5, "later generation"],
		[["serial"], 0, "newer than the counter"],
		[["callbacks_done"], ["not_a_scene"], "unknown callback"],
		[["generation"], 0, "generation"],
		[["unknown_field"], 1, "not allowed"],
	]
	for entry in cases:
		var broken := good.duplicate(true)
		var node: Variant = broken
		var path: Array = entry[0]
		for i in path.size() - 1:
			node = node[path[i]]
		node[path[path.size() - 1]] = entry[1]
		assert_str(HllKeepsakes.problem_with(broken, data)).contains(entry[2])


func test_fuzzed_sections_never_load_unless_valid() -> void:
	var rng := HllTestRng.new(41)
	var good := ks.to_dict()
	for i in 200:
		var broken := good.duplicate(true)
		var keys: Array = broken.keys()
		var key: String = rng.pick(keys)
		broken[key] = HllFuzz.random_variant(rng, 2)
		var problem := HllKeepsakes.problem_with(broken, HllSocialSamples.data())
		if problem.is_empty():
			var loaded := HllKeepsakes.from_dict(broken, HllSocialSamples.data())
			(
				assert_str(HllKeepsakes.problem_with(loaded.to_dict(), HllSocialSamples.data()))
				. is_empty()
			)
