extends GdUnitTestSuite
## The shipped line packs, the pack rules and the localization keys of every fragment.

const MIN_AUTHORED_FRAGMENTS := 300

var _registry: HllRegistry
var _locale: HllLocale


func before() -> void:
	_registry = HllContent.load_all()
	var loaded := HllLocale.load_file(HllLocale.path_for(HllLocale.BASE_LANGUAGE))
	_locale = loaded.locale


func _frag(
	id: String, role: String, text: String, extra: Dictionary = {}, tone: String = "dry"
) -> Dictionary:
	return HllVarietyFixtures.fragment(id, role, text, extra, tone)


func _pack_with(list: Array[Dictionary]) -> HllLinePack:
	var made := HllVarietyFixtures.pack(&"test_pack", list)
	return made


func test_the_shipped_packs_are_consistent() -> void:
	assert_array(HllVarietyValidator.validate(_registry)).is_empty()
	assert_array(HllContent.check(_registry)).is_empty()


func test_every_speaker_and_the_lexicon_ship() -> void:
	for speaker in HllVariety.SPEAKERS:
		assert_bool(_registry.has(HllContent.KIND_LINE_PACK, speaker)).is_true()
	assert_bool(_registry.has(HllContent.KIND_LINE_PACK, HllVariety.LEXICON)).is_true()


func test_at_least_three_hundred_authored_fragments() -> void:
	var total := 0
	for speaker in HllVariety.SPEAKERS:
		var pack := _registry.get_resource(HllContent.KIND_LINE_PACK, speaker) as HllLinePack
		total += pack.fragments.size()
	assert_int(total).is_greater_equal(MIN_AUTHORED_FRAGMENTS)


func test_every_fragment_and_label_has_a_localization_key() -> void:
	var count := 0
	for id in _registry.ids(HllContent.KIND_LINE_PACK):
		var pack := _registry.get_resource(HllContent.KIND_LINE_PACK, id) as HllLinePack
		var label_key := HllRegistry.loc_key(HllContent.KIND_LINE_PACK, id, HllLinePack.LABEL_FIELD)
		assert_bool(_locale.has(label_key)).is_true()
		for fragment in pack.fragments:
			var key := HllRegistry.loc_key(HllContent.KIND_LINE_PACK, id, String(fragment["id"]))
			assert_bool(_locale.has(key)).override_failure_message("no key %s" % key).is_true()
			assert_str(_locale.text(key)).is_equal(String(fragment["text"]))
			count += 1
	assert_int(count).is_greater_equal(MIN_AUTHORED_FRAGMENTS)


func test_every_key_follows_the_catalogue_rules() -> void:
	var texts := _registry.source_texts()
	var regex := RegEx.create_from_string(HllLocale.KEY_PATTERN)
	for key: String in texts:
		if key.begins_with("linepack."):
			assert_bool(regex.search(key) != null).is_true()
			assert_int(key.length()).is_less_equal(HllLocale.MAX_KEY_LENGTH)
			assert_int(String(texts[key]).length()).is_less_equal(HllLocale.MAX_TEXT_LENGTH)


func test_every_tone_is_spoken_by_every_speaker() -> void:
	for speaker in HllVariety.SPEAKERS:
		var pack := _registry.get_resource(HllContent.KIND_LINE_PACK, speaker) as HllLinePack
		var tones: Dictionary = {}
		for fragment in pack.fragments:
			if fragment["role"] == HllLinePack.ROLE_CORE:
				tones[fragment["tone"]] = true
		for tone in HllLinePack.TONES:
			(
				assert_bool(tones.has(tone))
				. override_failure_message("%s lacks %s" % [speaker, tone])
				. is_true()
			)


func test_event_ids_name_real_storylets() -> void:
	var checked := 0
	for id in _registry.ids(HllContent.KIND_LINE_PACK):
		var pack := _registry.get_resource(HllContent.KIND_LINE_PACK, id) as HllLinePack
		for ref in pack.references():
			assert_bool(_registry.has(HllContent.KIND_STORYLET, ref["id"])).is_true()
			checked += 1
	assert_int(checked).is_greater(10)


func test_an_event_for_a_missing_storylet_is_reported() -> void:
	var made := _pack_with([_frag("c1", "core", "A line.", {"event": "no_such_storylet"})])
	made.label = "Test"
	var registry := HllContent.declare()
	registry.add(HllContent.KIND_LINE_PACK, made)
	var found := registry.validate()
	assert_int(found.size()).is_equal(1)
	assert_str(found[0]).contains("no_such_storylet")


func test_a_good_pack_has_no_problems() -> void:
	var made := _pack_with(
		[
			_frag("a", "core", "Hello {name}, {suspicion} and {day}."),
			_frag("b", "slot", "Pip", {"slot": "name"}),
			_frag("c", "core", "Gag one.", {"gag": "g", "stage": 0}),
			_frag("d", "core", "Gag two.", {"gag": "g", "stage": 1}),
		]
	)
	assert_array(made.problems()).is_empty()


func test_bad_fragments_are_reported() -> void:
	var cases: Array[Array] = [
		[_frag("a", "nonsense", "Hi.")],
		[_frag("a", "core", "Hi.", {}, "angry")],
		[_frag("a", "core", "")],
		[_frag("a", "core", "x".repeat(HllLinePack.MAX_TEXT + 1))],
		[_frag("a", "core", "Hi {nobody}.")],
		[_frag("a", "core", "Broken {name.")],
		[_frag("A", "core", "Hi.")],
		[_frag("label", "core", "Hi.")],
		[_frag("a", "core", "Hi."), _frag("a", "core", "Twice.")],
		[_frag("a", "slot", "Hi {name}", {"slot": "name"})],
		[_frag("a", "slot", "Hi", {"slot": "bogus"})],
		[_frag("a", "core", "Hi.", {"slot": "name"})],
		[_frag("a", "core", "Hi.", {"mystery": 1})],
		[_frag("a", "core", "Hi.", {"gag": "g", "stage": 1})],
		[_frag("a", "core", "Hi.", {"gag": "g"})],
		[_frag("a", "open", "Hi.", {"gag": "g", "stage": 0})],
		[_frag("a", "core", "Hi.", {"stage": 0})],
		[_frag("a", "core", "Hi.", {"event": "Not Snake"})],
		[_frag("a", "slot", "Hi", {"slot": "name", "topic": "x"})],
	]
	for list in cases:
		var typed: Array[Dictionary] = []
		for item in list:
			typed.append(item)
		assert_array(_pack_with(typed).problems()).is_not_empty()


func test_an_empty_pack_or_label_is_reported() -> void:
	var empty := _pack_with([])
	assert_array(empty.problems()).is_not_empty()
	var good: Array[Dictionary] = [_frag("a", "core", "Hi.")]
	var unlabeled := _pack_with(good)
	unlabeled.label = " "
	assert_array(unlabeled.problems()).is_not_empty()


func test_the_set_check_names_missing_speakers_and_words() -> void:
	var registry := HllVarietyFixtures.registry(
		[HllVarietyFixtures.plain_speaker(&"narrator", 8, 2)]
	)
	var found := HllVarietyValidator.validate(registry)
	(
		assert_bool(
			found.any(func(line: String) -> bool: return line.contains("'parents': is missing"))
		)
		. is_true()
	)
	(
		assert_bool(
			found.any(func(line: String) -> bool: return line.contains("'lexicon': is missing"))
		)
		. is_true()
	)


func test_a_slot_without_generic_words_is_reported() -> void:
	var list: Array[Dictionary] = []
	for i in 8:
		list.append(_frag("c%d" % i, "core", "I hold {item}."))
	for i in 2:
		list.append(_frag("o%d" % i, "open", "Open."))
		list.append(_frag("e%d" % i, "close", "Close."))
	var packs: Array[HllLinePack] = []
	for speaker in HllVariety.SPEAKERS:
		var made := HllVarietyFixtures.pack(speaker, list.duplicate())
		packs.append(made)
	var words: Array[Dictionary] = []
	for i in 2:
		words.append(_frag("w%d" % i, "slot", "a thing", {"slot": "item"}))
	words.append(_frag("k", "slot", "the lamp", {"slot": "item", "key": "lamp"}))
	packs.append(HllVarietyFixtures.pack(HllVariety.LEXICON, words))
	var found := HllVarietyValidator.validate(HllVarietyFixtures.registry(packs))
	(
		assert_bool(found.any(func(line: String) -> bool: return line.contains("slot 'item'")))
		. is_true()
	)


func test_a_thin_speaker_is_reported() -> void:
	var packs: Array[HllLinePack] = []
	for speaker in HllVariety.SPEAKERS:
		packs.append(HllVarietyFixtures.plain_speaker(speaker, 2, 1))
	packs.append(HllVarietyFixtures.lexicon(3))
	var found := HllVarietyValidator.validate(HllVarietyFixtures.registry(packs))
	(
		assert_bool(found.any(func(line: String) -> bool: return line.contains("core fragments")))
		. is_true()
	)
	(
		assert_bool(
			found.any(func(line: String) -> bool: return line.contains("openers and closers"))
		)
		. is_true()
	)


func test_placeholders_are_listed_once_in_order() -> void:
	assert_array(HllLinePack.slots_in("{name} met {item} and {name}.")).is_equal(["name", "item"])
	assert_array(HllLinePack.slots_in("plain")).is_empty()
