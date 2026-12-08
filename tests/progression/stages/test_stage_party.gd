extends GdUnitTestSuite
## A party of friends at different life stages always gets a valid plan: the scene is the
## youngest stage's, peers keep their own verbs, mentors play down.

var catalogue: HllStageCatalogue
var rules: HllAgeRules


func before_test() -> void:
	catalogue = HllStageSamples.catalogue()
	rules = HllAgeRules.load_default()


func test_a_single_character_gets_their_own_stage() -> void:
	var party := HllStageParty.resolve(catalogue, rules, {&"ana": 2})
	assert_bool(party.ok()).is_true()
	assert_str(String(party.scene.id)).is_equal("kid")
	assert_array(party.members[&"ana"]["verbs"]).is_equal(catalogue.by_id(&"kid").verb_ids())
	assert_float(party.members[&"ana"]["power_scale"]).is_equal(1.0)


func test_peers_keep_their_own_verbs_and_share_the_scene() -> void:
	var party := HllStageParty.resolve(catalogue, rules, {&"a": 1, &"b": 2})
	assert_str(String(party.scene.id)).is_equal("toddler")
	assert_bool(party.can_use(&"b", &"scheme")).is_true()
	assert_bool(party.can_use(&"b", &"toddle")).is_true()
	assert_bool(party.can_use(&"a", &"toddle")).is_true()
	assert_bool(party.can_use(&"a", &"scheme")).is_false()
	assert_str(String(party.members[&"b"]["role"])).is_equal("peer")


func test_a_mentor_plays_down_to_the_scene() -> void:
	var party := HllStageParty.resolve(catalogue, rules, {&"baby": 0, &"teen": 3})
	assert_str(String(party.members[&"teen"]["role"])).is_equal("mentor")
	assert_float(party.members[&"teen"]["power_scale"]).is_equal(rules.mentor_power_scale)
	assert_float(party.members[&"baby"]["assist_bonus"]).is_equal(rules.minor_assist_bonus)
	assert_bool(party.can_use(&"teen", &"crawl")).is_true()
	assert_bool(party.can_use(&"teen", &"sigh")).is_false()
	assert_str(String(party.members[&"teen"]["stage"])).is_equal("teen")


func test_threats_and_fights_are_the_scene_stages() -> void:
	var party := HllStageParty.resolve(catalogue, rules, {&"baby": 0, &"adult": 4, &"kid": 2})
	assert_array(party.threats()).is_equal(catalogue.at(0).threat_ids())
	assert_array(party.fight_styles()).is_equal(catalogue.at(0).fight_style_ids())
	for id in party.threats():
		assert_bool(catalogue.at(4).threat_ids().has(id)).is_false()


func test_every_party_of_known_stages_is_valid() -> void:
	var rng := HllTestRng.new(157)
	for run in 80:
		var stages: Dictionary = {}
		for i in rng.int_in(1, HllMixedParty.MAX_PARTY):
			stages[StringName("friend_%d" % i)] = rng.int_in(0, 4)
		var party := HllStageParty.resolve(catalogue, rules, stages)
		assert_bool(party.ok()).is_true()
		var low := 99
		for actor: StringName in stages:
			low = mini(low, int(stages[actor]))
			assert_bool(party.members.has(actor)).is_true()
			for verb in catalogue.at(int(stages[actor])).verb_ids():
				if party.members[actor]["role"] == &"peer":
					assert_bool(party.can_use(actor, verb)).is_true()
		assert_int(party.scene.index).is_equal(low)
		for actor: StringName in stages:
			for verb in catalogue.at(low).verb_ids():
				assert_bool(party.can_use(actor, verb)).is_true()


func test_invalid_parties_are_refused_with_no_members() -> void:
	var empty := HllStageParty.resolve(catalogue, rules, {})
	assert_bool(empty.ok()).is_false()
	assert_dict(empty.members).is_empty()
	var too_many: Dictionary = {}
	for i in 7:
		too_many[StringName("f_%d" % i)] = 0
	assert_bool(HllStageParty.resolve(catalogue, rules, too_many).ok()).is_false()
	assert_bool(HllStageParty.resolve(catalogue, rules, {&"a": 9}).ok()).is_false()
	assert_bool(HllStageParty.resolve(catalogue, rules, {&"a": -1}).ok()).is_false()
	assert_bool(HllStageParty.resolve(catalogue, rules, {&"a": "kid"}).ok()).is_false()
	assert_array(HllStageParty.resolve(catalogue, rules, {&"a": 9}).threats()).is_empty()
	var broken := HllStageCatalogue.new()
	broken.problems.append("broken")
	assert_bool(HllStageParty.resolve(broken, rules, {&"a": 0}).ok()).is_false()


func test_the_party_result_does_not_change_its_input() -> void:
	var stages := {&"a": 0, &"b": 3}
	var copy := stages.duplicate()
	var first := HllStageParty.resolve(catalogue, rules, stages)
	var second := HllStageParty.resolve(catalogue, rules, stages)
	assert_dict(stages).is_equal(copy)
	assert_dict(first.members).is_equal(second.members)
