extends GdUnitTestSuite
## The reputation campaign section: round trip, default, refusal of damaged data and a
## seeded fuzz of the saved form.

var _catalogue: HllEndingCatalogue


func before_test() -> void:
	_catalogue = HllEndingCatalogue.from_registry(HllContent.load_all())


func _played() -> HllReputation:
	var rep := HllReputation.new(_catalogue)
	rep.record(&"vase_toppled", &"pip", 1, "k:1")
	rep.record(&"group_hug", &"bo", 2)
	rep.record(&"boss_defeated", &"bo", 2, "k:2")
	return rep


func _through_json(data: Dictionary) -> Variant:
	return JSON.parse_string(JSON.stringify(data))


func test_the_section_survives_a_round_trip_through_json() -> void:
	var rep := _played()
	var loaded := HllReputation.new(_catalogue)
	assert_str(loaded.restore(_through_json(rep.to_dict()))).is_empty()
	assert_dict(loaded.to_dict()).is_equal(rep.to_dict())
	assert_int(loaded.actor_axis(&"bo", &"bravery")).is_equal(30)
	var dup := loaded.observe(&"battle.boss.defeated", &"bo", 2, "k:2")
	assert_int(dup.status).is_equal(HllReputation.Status.DUPLICATE)


func test_the_default_fits_the_schema() -> void:
	var data := HllReputation.default_dict()
	assert_str(HllSchema.validate(data, HllReputation.schema())).is_empty()
	assert_str(HllReputation.new(_catalogue).restore(data)).is_empty()


func test_the_final_record_round_trips() -> void:
	var rep := _played()
	rep.final = {"ending": "the_blob", "generation": 2, "lines": ["One.", "Two."]}
	var loaded := HllReputation.from_dict(_through_json(rep.to_dict()), _catalogue)
	assert_str(String(loaded.final["ending"])).is_equal("the_blob")
	assert_int(int(loaded.final["generation"])).is_equal(2)
	assert_int((loaded.final["lines"] as Array).size()).is_equal(2)


func test_damaged_data_is_refused_and_changes_nothing() -> void:
	var rep := _played()
	var before := rep.to_dict()
	var good := rep.to_dict()
	var damaged: Array = [
		null,
		[],
		"reputation",
		{},
		_with(good, "version", 99),
		_with(good, "day", -3),
		_with(good, "keys", ["NOT VALID"]),
		_with(good, "actors", {"Bad Id": {"axes": {}, "tags": {}, "done": {}}}),
		_with(good, "actors", {"pip": {"axes": {"chaos": 5000}, "tags": {}, "done": {}}}),
		_with(good, "final", {"ending": "the_blob"}),
		_with(good, "final", {"ending": "x", "generation": 1, "lines": [], "more": 1}),
		_with(good, "surprise", true),
	]
	for data: Variant in damaged:
		assert_str(rep.restore(data)).is_not_empty()
		assert_dict(rep.to_dict()).is_equal(before)
	assert_int(HllReputation.from_dict(null, _catalogue).recorded).is_equal(0)


func _with(source: Dictionary, key: String, value: Variant) -> Dictionary:
	var out := source.duplicate(true)
	out[key] = value
	return out


func test_fuzzed_saves_are_refused_or_load_cleanly() -> void:
	var seed_value := HllFuzz.env_seed(7107)
	var rng := HllTestRng.new(seed_value)
	var source: Variant = _through_json(_played().to_dict())
	for i in HllFuzz.env_iterations(300):
		var mutated: Variant = HllFuzz.mutate_variant(rng, source, 0.2)
		var rep := HllReputation.new(_catalogue)
		var problem := rep.restore(mutated)
		if problem.is_empty():
			var again := HllReputation.new(_catalogue)
			(
				assert_str(again.restore(_through_json(rep.to_dict())))
				. override_failure_message("seed %d iteration %d" % [seed_value, i])
				. is_empty()
			)
			rep.record(&"group_hug", &"pip", rep.day)
		else:
			assert_int(rep.recorded).is_equal(0)
