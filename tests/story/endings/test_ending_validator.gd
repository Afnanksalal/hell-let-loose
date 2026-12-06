# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The ending content check: the shipped content is clean, and each kind of broken
## content is caught with a line that names it.

var _catalogue: HllEndingCatalogue


func before_test() -> void:
	_catalogue = HllEndingCatalogue.from_registry(HllContent.load_all())


func _problems_with(change: Callable) -> String:
	var copy := HllEndingCatalogue.from_registry(HllContent.load_all())
	change.call(copy)
	copy.by_trigger.clear()
	copy._index_triggers()
	return "\n".join(HllEndingValidator.validate_catalogue(copy))


func _copy_ending(catalogue: HllEndingCatalogue, id: StringName) -> HllEnding:
	var ending := catalogue.ending(id).duplicate(true) as HllEnding
	catalogue.endings[id] = ending
	return ending


func _copy_beat(catalogue: HllEndingCatalogue, id: StringName) -> HllEpilogueBeat:
	var beat := (catalogue.beats[id] as HllEpilogueBeat).duplicate(true) as HllEpilogueBeat
	catalogue.beats[id] = beat
	return beat


func test_the_shipped_content_is_clean() -> void:
	assert_array(HllEndingValidator.validate(HllContent.load_all())).is_empty()
	assert_array(HllContent.check()).is_empty()


func test_the_shipped_content_meets_the_size_floor() -> void:
	assert_int(_catalogue.ending_ids().size()).is_greater_equal(HllEndingValidator.MIN_ENDINGS)
	assert_int(_catalogue.axis_ids().size()).is_equal(6)
	for subject: int in HllEpilogueBeat.Subject.values():
		assert_int(_catalogue.beat_ids(subject).size()).is_greater_equal(
			HllEndingValidator.MIN_BEATS
		)


func test_two_fallbacks_are_refused() -> void:
	var text := _problems_with(
		func(c: HllEndingCatalogue) -> void: _copy_ending(c, &"the_blob").fallback = true
	)
	assert_str(text).contains("exactly one fallback, found 2")


func test_a_fallback_with_requirements_is_refused() -> void:
	var text := _problems_with(
		func(c: HllEndingCatalogue) -> void:
			_copy_ending(c, &"suspiciously_normal").requirements = [{"axis": "chaos", "min": 1}]
	)
	assert_str(text).contains("the fallback may not have requirements")


func test_bad_requirements_are_named() -> void:
	var cases: Array[Dictionary] = [
		{"cond": {"axis": "glitter", "min": 1}, "says": "unknown axis 'glitter'"},
		{"cond": {"tag": "nonsense", "min": 1}, "says": "no action carries the tag"},
		{"cond": {"fact": "weather", "min": 1}, "says": "unknown fact 'weather'"},
		{"cond": {"axis": "chaos"}, "says": "needs a min or a max"},
		{"cond": {"axis": "chaos", "tag": "dog", "min": 1}, "says": "exactly one of"},
		{"cond": {"axis": "chaos", "min": 5000}, "says": "outside"},
		{"cond": {"axis": "chaos", "min": 9, "max": 1}, "says": "min is above max"},
		{"cond": {"axis": "chaos", "min": 1.5}, "says": "whole number"},
		{"cond": {"axis": "chaos", "min": 1, "odd": 2}, "says": "unknown condition key"},
	]
	for case in cases:
		var cond: Dictionary = case["cond"]
		var text := _problems_with(
			func(c: HllEndingCatalogue) -> void: _copy_ending(c, &"the_blob").requirements = [cond]
		)
		assert_str(text).contains(String(case["says"]))


func test_an_ending_that_can_never_win_is_refused() -> void:
	var text := _problems_with(
		func(c: HllEndingCatalogue) -> void:
			var ending := _copy_ending(c, &"ghost_ninjas")
			ending.requirements = [{"axis": "chaos", "min": 300}]
			ending.affinity = {}
	)
	assert_str(text).contains("ending 'ghost_ninjas': loses to 'the_great_flood'")


func test_too_few_endings_are_refused() -> void:
	var text := _problems_with(
		func(c: HllEndingCatalogue) -> void:
			for id in c.ending_ids().slice(0, 6):
				if not c.ending(id).fallback:
					c.endings.erase(id)
	)
	assert_str(text).contains("at least 10")


func test_an_unknown_token_is_refused() -> void:
	var text := _problems_with(
		func(c: HllEndingCatalogue) -> void:
			_copy_ending(c, &"the_blob").core_a = "{baby} hugs {grandma}."
	)
	assert_str(text).contains("token {baby} is not available here")
	assert_str(text).contains("token {grandma} is not available here")


func test_a_subject_without_a_sure_beat_is_refused() -> void:
	var text := _problems_with(
		func(c: HllEndingCatalogue) -> void:
			for id in c.beat_ids(HllEpilogueBeat.Subject.DOG):
				_copy_beat(c, id).conditions = [{"tag": "dog", "min": 1}]
	)
	assert_str(text).contains("epilogue dog: no unconditional beat for ending")


func test_bad_beats_are_named() -> void:
	var text := _problems_with(
		func(c: HllEndingCatalogue) -> void:
			var beat := _copy_beat(c, &"dog_witness")
			beat.weight = 0
			beat.endings = [&"no_such_ending"]
			_copy_beat(c, &"boss_pen_pal").text = ""
	)
	assert_str(text).contains("epilogue_beat 'dog_witness': weight must be")
	assert_str(text).contains("epilogue_beat 'dog_witness': unknown ending 'no_such_ending'")
	assert_str(text).contains("epilogue_beat 'boss_pen_pal': needs 1..")


func test_bad_actions_are_named() -> void:
	var text := _problems_with(
		func(c: HllEndingCatalogue) -> void:
			var action := c.action(&"group_hug").duplicate(true) as HllReputationAction
			action.deltas = {"chaos": 99, "glitter": 1, "kindness": 0}
			action.daily_cap = 0
			action.memory = "the {dog} thing"
			action.triggers = [&"household.break_vase", &"Not Dotted"]
			action.tags = [&"Bad Tag"]
			c.actions[&"group_hug"] = action
	)
	assert_str(text).contains("change of 'chaos' must be")
	assert_str(text).contains("change of 'kindness' must be")
	assert_str(text).contains("unknown axis 'glitter'")
	assert_str(text).contains("daily_cap must be")
	assert_str(text).contains("memory may not hold tokens")
	assert_str(text).contains("trigger 'Not Dotted' is not a dotted")
	assert_str(text).contains("trigger 'household.break_vase' is also")
	assert_str(text).contains("tag 'Bad Tag' is not lower snake case")


func test_a_shared_trigger_belongs_to_no_action() -> void:
	var copy := HllEndingCatalogue.from_registry(HllContent.load_all())
	var action := copy.action(&"group_hug").duplicate(true) as HllReputationAction
	action.triggers = [&"household.hug", &"household.break_vase"]
	copy.actions[&"group_hug"] = action
	copy.by_trigger.clear()
	copy._index_triggers()
	assert_bool(copy.by_trigger.has(&"household.break_vase")).is_false()
	assert_str(String(copy.by_trigger[&"household.hug"])).is_equal("group_hug")


func test_an_empty_catalogue_reports_what_is_missing() -> void:
	var text := "\n".join(HllEndingValidator.validate_catalogue(HllEndingCatalogue.new()))
	assert_str(text).contains("there are no reputation axes")
	assert_str(text).contains("exactly one fallback, found 0")
	assert_str(text).contains("epilogue closing: has 0 beats")
