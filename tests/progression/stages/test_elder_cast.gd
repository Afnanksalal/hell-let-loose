extends GdUnitTestSuite
## The grown-ups of the next generation are made from what the old characters actually did:
## roles by how parent-like they were, personality from their verb history, memory from the
## chronicle. The result is deterministic and never changes its input.

var catalogue: HllStageCatalogue
var config: HllElderConfig


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()
	config = HllStageSamples.elders()


## An old stage book where `actor` has used `verb` `times` times as an adult.
func _history(entries: Dictionary) -> HllStageBook:
	var old := HllStageBook.new()
	var adult := catalogue.at(4)
	for actor: StringName in entries:
		var legacy := HllStageSamples.legacy_at(actor, 4, 0)
		for verb: StringName in entries[actor]:
			for i in int(entries[actor][verb]):
				assert_int(old.note_verb(catalogue, legacy, actor, verb)).is_equal(
					HllStageBook.Note.OK
				)
	assert_object(adult).is_not_null()
	return old


func _payload(actors: Array[StringName]) -> Dictionary:
	return HllStageSamples.finished_payload_with(actors)


func test_adults_become_elders_and_a_child_becomes_an_echo() -> void:
	var payload := _payload([&"bea", &"cy"])
	var legacy := HllLegacy.from_dict(payload["legacy"])
	legacy.stages[&"cy"] = {"stage": 2, "since_day": 3}
	payload["legacy"] = legacy.to_dict()
	var cast := HllElderCast.derive(
		HllSaveCodec.plain_data(payload), _history({}), catalogue, config
	)
	assert_int(cast.elders.size()).is_equal(3)
	assert_str(String(cast.elder(&"ana").role)).is_not_equal("echo")
	assert_str(String(cast.elder(&"bea").role)).is_not_equal("echo")
	assert_str(String(cast.elder(&"cy").role)).is_equal("echo")
	assert_float(cast.elder(&"cy").presence(config)).is_equal(0.0)
	assert_int(cast.elder(&"ana").origin_generation).is_equal(1)


func test_the_first_parents_are_the_most_parent_like() -> void:
	var actors: Array[StringName] = [&"ana", &"bea", &"cy", &"di"]
	var old := _history(
		{
			&"ana": {&"cook_dinner": 9, &"pay_bills": 6},
			&"bea": {&"prank_back": 12},
			&"cy": {&"fix_things": 7, &"cook_dinner": 4},
			&"di": {&"stand_guard": 3},
		}
	)
	var cast := HllElderCast.derive(
		HllSaveCodec.plain_data(_payload(actors)), old, catalogue, config
	)
	assert_str(String(cast.elder(&"ana").role)).is_equal("parent")
	assert_str(String(cast.elder(&"cy").role)).is_equal("parent")
	assert_str(String(cast.elder(&"bea").role)).is_equal("neighbour")
	assert_str(String(cast.elder(&"di").role)).is_equal("neighbour")


func test_personality_comes_from_what_they_did() -> void:
	var old := _history(
		{&"ana": {&"prank_back": 15, &"cook_dinner": 1}, &"bea": {&"stand_guard": 20}}
	)
	var cast := HllElderCast.derive(
		HllSaveCodec.plain_data(_payload([&"bea"])), old, catalogue, config
	)
	assert_str(String(cast.elder(&"ana").dominant_trait())).is_equal("mischief")
	assert_str(String(cast.elder(&"bea").dominant_trait())).is_equal("courage")
	assert_int(cast.elder(&"ana").traits[&"mischief"]).is_greater(
		cast.elder(&"ana").traits[&"warmth"]
	)
	for elder in cast.elder_list():
		for trait_id: StringName in elder.traits:
			assert_int(elder.traits[trait_id]).is_between(0, 100)


func test_known_for_lists_the_most_used_verbs_first() -> void:
	var old := _history(
		{&"ana": {&"tell_story": 2, &"fix_things": 9, &"swap_gossip": 5, &"cook_dinner": 1}}
	)
	var cast := HllElderCast.derive(HllSaveCodec.plain_data(_payload([])), old, catalogue, config)
	assert_array(cast.elder(&"ana").known_for).is_equal(
		[&"fix_things", &"swap_gossip", &"tell_story"]
	)


func test_a_character_with_no_history_still_has_a_personality_and_a_known_verb() -> void:
	var cast := HllElderCast.derive(
		HllSaveCodec.plain_data(_payload([])), _history({}), catalogue, config
	)
	var elder := cast.elder(&"ana")
	assert_int(elder.known_for.size()).is_equal(1)
	assert_bool(catalogue.by_id(&"adult").has_verb(elder.known_for[0])).is_true()
	assert_bool(HllStageProfile.TRAITS.has(elder.dominant_trait())).is_true()


func test_no_book_at_all_also_works() -> void:
	var cast := HllElderCast.derive(HllSaveCodec.plain_data(_payload([])), null, catalogue, config)
	assert_int(cast.elders.size()).is_equal(1)


func test_memory_of_the_chronicle_is_kept_strongest_and_most_fitting_first() -> void:
	var cast := HllElderCast.derive(HllSaveCodec.plain_data(_payload([])), null, catalogue, config)
	var remembered := cast.elder(&"ana").remembered
	assert_array(remembered).contains(["friend_biscuit"])
	assert_int(remembered.size()).is_less_equal(config.remembered_per_elder)
	for id in remembered:
		(
			assert_bool(
				(
					(_payload([])["chronicle"]["records"] as Dictionary).has(StringName(id))
					or (_payload([])["chronicle"]["records"] as Dictionary).has(id)
				)
			)
			. is_true()
		)


func test_the_cast_is_deterministic_and_leaves_its_input_alone() -> void:
	var payload := HllSaveCodec.plain_data(_payload([&"bea", &"cy"])) as Dictionary
	var old := _history({&"ana": {&"cook_dinner": 3}})
	var snapshot := payload.duplicate(true)
	var old_snapshot := old.to_dict()
	var a := HllElderCast.derive(payload, old, catalogue, config).to_dict()
	var b := HllElderCast.derive(payload, old, catalogue, config).to_dict()
	assert_dict(a).is_equal(b)
	assert_dict(payload).is_equal(snapshot)
	assert_dict(old.to_dict()).is_equal(old_snapshot)


func test_the_caps_on_parents_and_neighbours_hold() -> void:
	var actors: Array[StringName] = []
	for i in 10:
		actors.append(StringName("adult_%d" % i))
	var cast := HllElderCast.derive(
		HllSaveCodec.plain_data(_payload(actors)), null, catalogue, config
	)
	var parents := 0
	var neighbours := 0
	var echoes := 0
	for elder in cast.elder_list():
		match elder.role:
			&"parent":
				parents += 1
			&"neighbour":
				neighbours += 1
			_:
				echoes += 1
	assert_int(parents).is_equal(config.max_parents)
	assert_int(neighbours).is_equal(config.max_neighbours)
	assert_int(echoes).is_equal(cast.elders.size() - parents - neighbours)
	assert_int(cast.elders.size()).is_less_equal(HllStageBook.MAX_ELDERS)


func test_the_derived_book_fits_the_section_schema() -> void:
	var old := _history({&"ana": {&"cook_dinner": 3}, &"bea": {&"prank_back": 2}})
	var cast := HllElderCast.derive(
		HllSaveCodec.plain_data(_payload([&"bea"])), old, catalogue, config
	)
	assert_str(HllStageBook.problem_with(HllSaveCodec.plain_data(cast.to_dict()))).is_empty()
	assert_int(cast.last_season).is_equal(0)
	assert_dict(cast.history).is_empty()
	assert_dict(cast.baselines).is_empty()
	assert_dict(cast.seen).is_empty()


func test_seeded_random_histories_always_give_a_valid_cast() -> void:
	var rng := HllTestRng.new(151)
	var adult_verbs := catalogue.at(4).verb_ids()
	for run in 25:
		var entries: Dictionary = {}
		var actors: Array[StringName] = []
		for i in rng.int_in(1, 6):
			var actor := StringName("pal_%d" % i)
			actors.append(actor)
			var verbs: Dictionary = {}
			for j in rng.int_in(0, 4):
				verbs[rng.pick(adult_verbs)] = rng.int_in(1, 8)
			entries[actor] = verbs
		var cast := HllElderCast.derive(
			HllSaveCodec.plain_data(_payload(actors)), _history(entries), catalogue, config
		)
		assert_str(HllStageBook.problem_with(HllSaveCodec.plain_data(cast.to_dict()))).is_empty()
		var parents := 0
		for elder in cast.elder_list():
			if elder.role == HllElderConfig.ROLE_PARENT:
				parents += 1
		assert_int(parents).is_less_equal(config.max_parents)
		assert_int(parents).is_greater(0)
