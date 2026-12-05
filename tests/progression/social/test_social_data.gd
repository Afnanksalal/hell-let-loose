# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The shipped social data is valid and complete, and broken variants are refused with a
## reason. Also the catalogue of texts (localization keys) it calls for.

const FILES: Array[String] = ["keepsakes", "trust", "mentors", "tokens", "texts"]


func _raw() -> Dictionary:
	var raw: Dictionary = {}
	for name in FILES:
		var text := FileAccess.get_file_as_string("res://game/data/social/%s.json" % name)
		raw[name] = HllSaveCodec.revive(JSON.parse_string(text))
	return raw


## The data with one value of one file changed. `path` walks down from the file's top.
func _with(file: String, path: Array, value: Variant) -> HllSocialData:
	var raw := _raw()
	var node: Variant = raw[file]
	for i in path.size() - 1:
		node = node[path[i]]
	node[path[path.size() - 1]] = value
	return HllSocialData.from_dicts(raw)


func _without(file: String, path: Array) -> HllSocialData:
	var raw := _raw()
	var node: Variant = raw[file]
	for i in path.size() - 1:
		node = node[path[i]]
	node.erase(path[path.size() - 1])
	return HllSocialData.from_dicts(raw)


func _assert_refused(data: HllSocialData, needle: String) -> void:
	assert_bool(data.is_valid()).is_false()
	assert_str(" | ".join(data.problems)).contains(needle)


func test_the_shipped_data_is_valid() -> void:
	var data := HllSocialData.load_default()
	assert_array(data.problems).is_empty()
	assert_bool(data.is_valid()).is_true()


func test_the_shipped_data_fits_the_memory_rules() -> void:
	var data := HllSocialData.load_default()
	assert_array(data.problems_with(HllMemoryRules.load_default())).is_empty()


func test_an_unknown_memory_kind_is_found_against_the_rules() -> void:
	var data := _with("keepsakes", ["kinds", "photo", "memory_kinds"], ["friend", "ghost"])
	assert_bool(data.is_valid()).is_true()
	assert_array(data.problems_with(HllMemoryRules.load_default())).has_size(1)


func test_every_text_has_a_key_and_the_catalogue_matches_the_locale() -> void:
	var data := HllSocialData.load_default()
	var catalogue := data.catalogue()
	assert_int(catalogue.size()).is_greater(300)
	var loaded := HllLocale.load_file(HllLocale.path_for(HllLocale.BASE_LANGUAGE))
	assert_bool(loaded.ok()).is_true()
	for key: String in catalogue:
		assert_bool(key.begins_with("social.")).is_true()
		assert_bool(loaded.locale.has(key)).is_true()
		assert_str(loaded.locale.text(key)).is_equal(catalogue[key])


func test_the_shipped_content_check_includes_the_social_texts() -> void:
	assert_array(HllContent.check()).is_empty()


func test_the_text_of_a_key_reads_the_locale_and_falls_back_to_the_source() -> void:
	var data := HllSocialData.load_default()
	assert_str(data.text("social.keepsake.photo.name")).is_equal("Photo")
	assert_str(data.text("social.not.a.key")).is_equal("social.not.a.key")
	var need := data.fill("social.trust.phrase.need_min", {"need": 5, "now": 2, "more": 3})
	assert_str(need).is_equal("needs trust 5 (now 2, 3 to go)")


func test_a_missing_file_is_a_problem_not_a_crash() -> void:
	var raw := _raw()
	raw.erase("tokens")
	var data := HllSocialData.from_dicts(raw)
	assert_bool(data.is_valid()).is_false()
	assert_str(data.problems[0]).contains("tokens")


func test_a_keepsake_use_that_nothing_can_do_is_refused() -> void:
	var data := _with("keepsakes", ["kinds", "photo", "uses"], ["restore_memory", "juggle"])
	_assert_refused(data, "juggle")


func test_an_heirloom_cannot_have_a_use_its_kind_lacks() -> void:
	var data := _with("keepsakes", ["kinds", "blanket", "heirloom", "uses"], ["restore_memory"])
	_assert_refused(data, "heirloom use")


func test_an_heirloom_cannot_hold_more_than_its_kind() -> void:
	_assert_refused(
		_with("keepsakes", ["kinds", "toy", "heirloom", "charges"], 9), "heirloom charges"
	)


func test_a_callback_for_an_unknown_kind_is_refused() -> void:
	_assert_refused(
		_with("keepsakes", ["callbacks", 0, "kinds"], ["sock"]), "unknown keepsake kind"
	)


func test_a_callback_listed_twice_is_refused() -> void:
	var raw := _raw()
	raw["keepsakes"]["callbacks"].append(raw["keepsakes"]["callbacks"][0].duplicate(true))
	_assert_refused(HllSocialData.from_dicts(raw), "listed twice")


func test_a_kind_that_unlocks_callbacks_needs_a_scene() -> void:
	var raw := _raw()
	var kept: Array = []
	for entry: Dictionary in raw["keepsakes"]["callbacks"]:
		if not (entry["kinds"] as Array).has("toy"):
			kept.append(entry)
	raw["keepsakes"]["callbacks"] = kept
	_assert_refused(HllSocialData.from_dicts(raw), "none lists it")


func test_trust_data_is_checked() -> void:
	_assert_refused(_with("trust", ["causes", "shared_snack", "delta"], 0), "changes nothing")
	_assert_refused(
		_with("trust", ["causes", "shared_snack", "types"], ["baby_baby", "baby_ghost"]),
		"unknown type"
	)
	_assert_refused(_with("trust", ["types", "baby_dog", "tiers", 1, "min"], 0), "tiers must rise")
	_assert_refused(
		_without("trust", ["types", "baby_dog", "gates", 0, "min"]), "needs a min or a max"
	)
	_assert_refused(
		_with("trust", ["types", "baby_dog", "gates", 0, "id"], "snack_swap"), "used twice"
	)


func test_a_pair_needs_known_sorted_roles() -> void:
	_assert_refused(_with("trust", ["pairs", "baby_parent"], ["parent", "baby"]), "sorted")
	_assert_refused(_with("trust", ["pairs", "baby_dog"], ["baby", "cat"]), "is not known")


func test_a_cause_cap_below_one_change_is_refused() -> void:
	_assert_refused(_with("trust", ["causes", "stinky_surprise", "daily_cap"], 3), "daily cap")


func test_a_relationship_type_nothing_can_change_is_refused() -> void:
	var raw := _raw()
	for id: String in raw["trust"]["causes"]:
		var types: Array = raw["trust"]["causes"][id]["types"]
		types.erase("parent_neighbour")
	_assert_refused(HllSocialData.from_dicts(raw), "no cause can change parent_neighbour")


func test_mentor_data_is_checked() -> void:
	_assert_refused(
		_with("mentors", ["archetypes", "sneaky_aunt", "teaches"], ["juggling"]), "unknown lesson"
	)
	_assert_refused(
		_with("mentors", ["archetypes", "sneaky_aunt", "assist", "kind"], "explode"), "assist kind"
	)
	_assert_refused(_with("mentors", ["quest_goals", "win", "event"], "nap"), "unknown event")
	_assert_refused(_with("mentors", ["quest_goals", "win", "text"], "Win fights"), "must show {n}")
	_assert_refused(_with("mentors", ["quest_rewards", "tokens"], [3, 1]), "reversed")


func test_token_data_is_checked() -> void:
	_assert_refused(_with("tokens", ["spend", "reroll", "effect"], "teleport"), "unknown effect")
	_assert_refused(_without("tokens", ["spend", "call_mentor"]), "no spend has the effect")
	_assert_refused(_with("tokens", ["spend", "reroll", "phases"], ["teatime"]), "unknown phase")
	_assert_refused(
		_with("tokens", ["earn", "secret_found", "amount"], 9), "more than the daily cap"
	)
	_assert_refused(_with("tokens", ["daily_earn_cap"], 20), "above the balance cap")


func test_every_spend_states_its_use() -> void:
	var data := HllSocialData.load_default()
	var spend: Dictionary = data.tokens["spend"]
	assert_array(spend.keys()).contains_exactly_in_any_order(
		["force_storylet", "reroll", "call_mentor"]
	)
	for id: String in spend:
		assert_str(data.text("social.token.%s.use" % id)).is_not_empty()
		assert_str(data.text("social.token.%s.name" % id)).is_not_empty()


func test_line_data_is_checked() -> void:
	_assert_refused(
		_with("texts", ["situations", "refused", "templates", 0], "Nope {nonsense}."),
		"unknown {nonsense}"
	)
	_assert_refused(_without("texts", ["situations", "token_call"]), "token_call is missing")
	_assert_refused(_with("texts", ["situations", "refused", "args"], []), "must take")
	_assert_refused(
		_with("texts", ["situations", "token_reroll", "slots", "unused"], ["a"]), "never used"
	)
	var raw := _raw()
	raw["texts"]["situations"]["spare"] = raw["texts"]["situations"]["token_reroll"].duplicate(true)
	_assert_refused(HllSocialData.from_dicts(raw), "not used by the game")


func test_a_wrongly_shaped_file_is_refused_with_its_path() -> void:
	_assert_refused(_with("keepsakes", ["limits", "max_held"], "many"), "max_held")
	_assert_refused(_with("tokens", ["surprise"], true), "is not allowed")
