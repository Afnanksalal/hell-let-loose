extends GdUnitTestSuite
## Fuzzes the save loader through HllFuzzSaveTarget. Untrusted file content must end in an
## empty result or a sane one, never a crash, a hang or a half-built object.
##
## Replay a failure with HLL_FUZZ_SEED=<seed from the message>. Run longer with
## HLL_FUZZ_ITERATIONS=5000.

const SEED: int = 20260501
const ITERATIONS: int = 150


func after_test() -> void:
	HllFuzzSaveTarget.cleanup()


func _expect_sane(bytes: PackedByteArray, context: String) -> void:
	var problem: String = HllFuzzSaveTarget.problem_with(HllFuzzSaveTarget.load_bytes(bytes))
	(
		assert_str(problem)
		. override_failure_message(
			"%s: %s\ninput: %s" % [context, problem, bytes.get_string_from_utf8().left(300)]
		)
		. is_empty()
	)


func test_valid_documents_load() -> void:
	for doc in HllFuzzSaveTarget.valid_documents():
		var result: Variant = HllFuzzSaveTarget.load_bytes(doc)
		assert_str(HllFuzzSaveTarget.problem_with(result)).is_empty()
		assert_bool(result is Dictionary and not (result as Dictionary).is_empty()).is_true()


func test_byte_damage_never_produces_a_bad_result() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED)
	var rng := HllTestRng.new(seed_value)
	var docs: Array[PackedByteArray] = HllFuzzSaveTarget.valid_documents()
	for i in HllFuzz.env_iterations(ITERATIONS):
		var doc: PackedByteArray = rng.pick(docs)
		_expect_sane(HllFuzz.mutate_bytes(rng, doc), "seed %d iteration %d" % [seed_value, i])


func test_wrong_types_inside_valid_json_never_produce_a_bad_result() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED + 1)
	var rng := HllTestRng.new(seed_value)
	var parsed: Array = []
	for doc in HllFuzzSaveTarget.valid_documents():
		parsed.append(JSON.parse_string(doc.get_string_from_utf8()))
	for i in HllFuzz.env_iterations(ITERATIONS):
		var mutated: Variant = HllFuzz.mutate_variant(rng, rng.pick(parsed), 0.2)
		var bytes: PackedByteArray = JSON.stringify(mutated).to_utf8_buffer()
		_expect_sane(bytes, "seed %d iteration %d" % [seed_value, i])


func test_arbitrary_json_roots_never_produce_a_bad_result() -> void:
	var seed_value: int = HllFuzz.env_seed(SEED + 2)
	var rng := HllTestRng.new(seed_value)
	for i in HllFuzz.env_iterations(ITERATIONS):
		var root: Variant = HllFuzz.random_variant(rng)
		_expect_sane(
			JSON.stringify(root).to_utf8_buffer(), "seed %d iteration %d" % [seed_value, i]
		)


func test_degenerate_files() -> void:
	var cases: Dictionary = {
		"empty": PackedByteArray(),
		"whitespace": "  \n\t ".to_utf8_buffer(),
		"not json": "hello".to_utf8_buffer(),
		"json null": "null".to_utf8_buffer(),
		"json number": "1".to_utf8_buffer(),
		"json string": '"version"'.to_utf8_buffer(),
		"empty object": "{}".to_utf8_buffer(),
		"version only": '{"version":1}'.to_utf8_buffer(),
		"future version": '{"version":999,"campaign":{}}'.to_utf8_buffer(),
		"negative version": '{"version":-1}'.to_utf8_buffer(),
		"string version": '{"version":"1","campaign":{}}'.to_utf8_buffer(),
		"truncated": '{"version":1,"campaign":{"day_ind'.to_utf8_buffer(),
		"nul bytes": PackedByteArray([0, 0, 0, 0]),
		"utf8 bom": PackedByteArray([0xEF, 0xBB, 0xBF]) + '{"version":1}'.to_utf8_buffer(),
		"invalid utf8": PackedByteArray([0x7B, 0xFF, 0xFE, 0x7D]),
		"nesting 200": HllFuzz.deeply_nested_json(200).to_utf8_buffer(),
		"nesting 5000": HllFuzz.deeply_nested_json(5000).to_utf8_buffer(),
	}
	for label: String in cases:
		_expect_sane(cases[label], label)


func test_oversized_file_is_handled() -> void:
	var padding: String = "a".repeat(4 * 1024 * 1024)
	var doc: String = '{"version":1,"campaign":{"qualities":{"pad":"%s"}}}' % padding
	_expect_sane(doc.to_utf8_buffer(), "4 MiB document")


func test_missing_file_gives_an_empty_result() -> void:
	HllFuzzSaveTarget.cleanup()
	assert_dict(HllSave.load_game(HllFuzzSaveTarget.PATH)).is_empty()
