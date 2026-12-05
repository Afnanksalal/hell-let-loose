extends GdUnitTestSuite
## The five life stages are data: each has its own verbs, threats, fight styles, household rules
## and comedy tone, every household rule states its cause, duration and counterplay, and every
## text has a localization key that the base catalogue holds.

var catalogue: HllStageCatalogue


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()


func test_the_shipped_stages_are_valid_and_in_order() -> void:
	assert_array(catalogue.problems).is_empty()
	assert_int(catalogue.count()).is_equal(5)
	var ids: Array[String] = []
	for i in catalogue.count():
		ids.append(String(catalogue.at(i).id))
	assert_array(ids).is_equal(["baby", "toddler", "kid", "teen", "adult"])
	assert_int(catalogue.final_index()).is_equal(4)


func test_the_catalogue_matches_the_age_rules() -> void:
	assert_array(catalogue.problems_with(HllAgeRules.load_default())).is_empty()
	var short := (
		HllAgeRules
		. from_dict(
			{
				"version": 1,
				"trigger": {"boundary": "dawn", "min_days_between": 0},
				"stages":
				[
					{"id": "a", "min_age_days": 0, "milestones": 0, "committed": true},
					{"id": "b", "min_age_days": 1, "milestones": 0, "committed": true},
				],
				"party": {"max_peer_gap": 1, "mentor_power_scale": 0.5, "minor_assist_bonus": 0.1},
			}
		)
	)
	assert_int(catalogue.problems_with(short).size()).is_equal(1)


func test_each_stage_has_its_own_content() -> void:
	var tones: Dictionary = {}
	var verb_sets: Dictionary = {}
	for i in catalogue.count():
		var stage := catalogue.at(i)
		assert_int(stage.index).is_equal(i)
		assert_int(stage.verbs.size()).is_greater_equal(5)
		assert_int(stage.threats.size()).is_greater_equal(3)
		assert_int(stage.fight_styles.size()).is_greater_equal(3)
		assert_int(stage.household_rules.size()).is_greater_equal(4)
		tones[stage.tone_id] = true
		verb_sets[stage.verb_ids()] = true
	assert_int(tones.size()).is_equal(5)
	assert_int(verb_sets.size()).is_equal(5)


func test_every_household_rule_has_cause_duration_and_counterplay() -> void:
	for i in catalogue.count():
		for rule in catalogue.at(i).household_rules:
			assert_str(rule["cause"]).is_not_empty()
			assert_str(rule["counterplay"]).is_not_empty()
			assert_int(rule["duration_days"]).is_greater_equal(0)
			assert_int((rule["effect"] as Dictionary).size()).is_equal(2)


func test_the_baby_milk_rule_is_the_diaper_example() -> void:
	var rule := _rule(&"baby", &"milk_rush")
	assert_str(rule["cause"]).contains("bottles")
	assert_str(rule["text"]).contains("diaper")
	assert_str(rule["counterplay"]).contains("Burp")


func test_threats_are_unique_to_their_stage_in_at_least_one_entry() -> void:
	for i in catalogue.count():
		var stage := catalogue.at(i)
		var own := 0
		for threat in stage.threats:
			var shared := false
			for j in catalogue.count():
				if j != i and catalogue.at(j).threat_ids().has(StringName(threat["id"] as String)):
					shared = true
			if not shared:
				own += 1
		assert_int(own).is_greater_equal(2)


func test_teen_is_the_slow_burn() -> void:
	var teen := catalogue.by_id(&"teen")
	for id in [&"baby", &"toddler", &"kid"]:
		var other := catalogue.by_id(id)
		assert_int(teen.min_days).is_greater(other.min_days)
		assert_int(teen.soft_max_days).is_greater(other.soft_max_days)
		assert_float(teen.floor_need).is_greater(other.floor_need)
	assert_int(teen.arcs_required).is_greater_equal(3)
	assert_int(teen.arcs.size()).is_greater(teen.arcs_required - 1)
	assert_float(float(teen.weights[&"arcs"])).is_greater(float(teen.weights[&"story"]))


func test_every_stage_text_is_in_the_base_catalogue() -> void:
	assert_array(HllContent.check()).is_empty()
	var locale := HllContent.locale()
	for key: String in catalogue.texts():
		assert_bool(locale.has(key)).is_true()
		assert_str(locale.text(key)).is_equal(catalogue.texts()[key])


func test_lookups_and_unknown_ids() -> void:
	assert_object(catalogue.at(-1)).is_null()
	assert_object(catalogue.at(5)).is_null()
	assert_object(catalogue.by_id(&"senior")).is_null()
	assert_bool(catalogue.by_id(&"kid").has_verb(&"scheme")).is_true()
	assert_bool(catalogue.by_id(&"kid").has_verb(&"crawl")).is_false()
	assert_str(catalogue.verb_label(&"crawl", HllContent.locale())).is_equal("Crawl")
	assert_str(catalogue.verb_label(&"nope", HllContent.locale())).is_equal("nope")


func test_broken_stage_data_is_reported() -> void:
	var good := _raw(&"baby")
	var cases: Dictionary = {}
	var no_cause: Dictionary = good.duplicate(true)
	(no_cause["household_rules"][0] as Dictionary).erase("counterplay")
	cases["a rule without counterplay"] = no_cause
	var bad_trait: Dictionary = good.duplicate(true)
	bad_trait["verbs"][0]["trait"] = "swagger"
	cases["an unknown trait"] = bad_trait
	var rising: Dictionary = good.duplicate(true)
	rising["pacing"]["curve"] = [[10, 0.5], [20, 0.9]]
	cases["a rising curve"] = rising
	var dup: Dictionary = good.duplicate(true)
	dup["verbs"][1]["id"] = dup["verbs"][0]["id"]
	cases["a repeated verb"] = dup
	var floor_high: Dictionary = good.duplicate(true)
	floor_high["pacing"]["floor"] = 0.99
	cases["a floor above the curve"] = floor_high
	var too_many_arcs: Dictionary = good.duplicate(true)
	too_many_arcs["pacing"]["arcs_required"] = 2
	cases["arcs required but none listed"] = too_many_arcs
	var extra: Dictionary = good.duplicate(true)
	extra["surprise"] = true
	cases["an unknown field"] = extra
	for label: String in cases:
		var problems: Array[String] = []
		var profile := HllStageProfile.from_dict(cases[label], problems)
		assert_object(profile).override_failure_message(label).is_null()
		assert_array(problems).override_failure_message(label).is_not_empty()


func test_gaps_and_repeats_in_the_stage_list_are_refused() -> void:
	var a := _raw(&"baby")
	var b := _raw(&"toddler")
	b["index"] = 2
	assert_array(HllStageCatalogue.from_dicts([a, b]).problems).is_not_empty()
	var same := _raw(&"toddler")
	same["index"] = 0
	assert_array(HllStageCatalogue.from_dicts([a, same]).problems).is_not_empty()
	assert_array(HllStageCatalogue.from_dicts([a]).problems).is_not_empty()
	assert_array(HllStageCatalogue.from_dicts([]).problems).is_not_empty()


func _rule(stage: StringName, rule_id: StringName) -> Dictionary:
	for rule in catalogue.by_id(stage).household_rules:
		if StringName(rule["id"] as String) == rule_id:
			return rule
	return {}


func _raw(id: StringName) -> Dictionary:
	var text := FileAccess.get_file_as_string("%s/%s.json" % [HllStageCatalogue.DIR, id])
	return JSON.parse_string(text) as Dictionary
