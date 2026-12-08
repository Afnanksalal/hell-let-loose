extends GdUnitTestSuite
## An earned ending starts the generation handoff through the host API adapter, and a
## refused handoff leaves the reputation as it was.

var _catalogue: HllEndingCatalogue
var _calls: Array[Dictionary] = []


## Shaped like HllGenerationTransition.Result.
class FakeResult:
	extends RefCounted
	var status: int = 0
	var message: String = ""
	var payload: Dictionary = {}
	var good: bool = true

	func ok() -> bool:
		return good


## Shaped like HllGenerationTransition: `begin(path, payload, ending) -> Result`.
class FakeTransition:
	extends RefCounted
	var allow: bool = true
	var seen: Array[Dictionary] = []

	func begin(path: String, payload: Dictionary, ending: StringName) -> FakeResult:
		seen.append({"path": path, "payload": payload, "ending": ending})
		var result := FakeResult.new()
		result.good = allow
		result.status = 0 if allow else 1
		result.message = "" if allow else "the finale is not complete"
		result.payload = {"legacy": {"generation": 2, "ending": String(ending)}} if allow else {}
		return result


func before_test() -> void:
	_catalogue = HllEndingCatalogue.from_registry(HllContent.load_all())
	_calls.clear()


func _earned() -> Dictionary:
	var cast := HllEndingFixtures.cast(2, 1)
	var rep := HllReputation.new(_catalogue)
	for day in 20:
		rep.record(&"group_hug", &"baby_0", day)
		rep.record(&"group_hug", &"baby_1", day)
	var facts := HllEndingFixtures.facts(cast, 20)
	var verdict := HllEndingJudge.judge_party(_catalogue, rep, facts)
	var epilogue := HllEndingComposer.compose(_catalogue, verdict, rep, cast, facts, 9)
	return {"rep": rep, "verdict": verdict, "epilogue": epilogue}


func _record(path: String, payload: Dictionary, ending: StringName) -> Dictionary:
	_calls.append({"path": path, "payload": payload, "ending": ending})
	return {"ok": true, "status": 0, "message": "", "payload": {"next": true}}


func _finish(earned: Dictionary, transition: HllEndingTransition) -> HllEndingHandoff.Result:
	return HllEndingHandoff.finish(
		"user://w7_handoff.save",
		{"campaign": {"day_index": 20}},
		earned["rep"],
		earned["verdict"],
		earned["epilogue"],
		1,
		transition
	)


func test_an_earned_ending_begins_the_handoff_with_its_id() -> void:
	var earned := _earned()
	assert_str(String((earned["verdict"] as HllEndingJudge.Verdict).ending)).is_equal("the_blob")
	var result := _finish(earned, HllEndingTransition.from_callable(_record))
	assert_bool(result.ok()).is_true()
	assert_int(_calls.size()).is_equal(1)
	assert_str(String(_calls[0]["ending"])).is_equal("the_blob")
	var sent: Dictionary = _calls[0]["payload"]
	assert_int(int(sent["campaign"]["day_index"])).is_equal(20)
	var section: Dictionary = sent[HllReputation.SECTION]
	assert_str(String(section["final"]["ending"])).is_equal("the_blob")
	(
		assert_str(HllSchema.validate(HllSaveCodec.plain_data(section), HllReputation.schema()))
		. is_empty()
	)
	assert_dict(result.payload).is_equal({"next": true})
	var rep: HllReputation = earned["rep"]
	assert_int(rep.record(&"group_hug", &"baby_0", 30).status).is_equal(HllReputation.Status.CLOSED)


func test_the_bridge_reads_the_host_result_object() -> void:
	var host := FakeTransition.new()
	var result := _finish(_earned(), HllEndingTransition.bridge(host))
	assert_bool(result.ok()).is_true()
	assert_int(host.seen.size()).is_equal(1)
	assert_int(int(result.payload["legacy"]["generation"])).is_equal(2)


func test_a_refused_handoff_takes_the_ending_back() -> void:
	var earned := _earned()
	var rep: HllReputation = earned["rep"]
	var before := rep.to_dict()
	var host := FakeTransition.new()
	host.allow = false
	var result := _finish(earned, HllEndingTransition.bridge(host))
	assert_int(result.status).is_equal(HllEndingHandoff.Status.TRANSITION_REFUSED)
	assert_str(result.message).is_equal("the finale is not complete")
	assert_int(result.transition_status).is_equal(1)
	assert_dict(rep.to_dict()).is_equal(before)
	host.allow = true
	assert_bool(_finish(earned, HllEndingTransition.bridge(host)).ok()).is_true()


func test_an_unwired_adapter_refuses_and_changes_nothing() -> void:
	var earned := _earned()
	var rep: HllReputation = earned["rep"]
	var result := _finish(earned, HllEndingTransition.new())
	assert_int(result.status).is_equal(HllEndingHandoff.Status.TRANSITION_REFUSED)
	assert_int(result.transition_status).is_equal(HllEndingTransition.NOT_WIRED)
	assert_bool(rep.final.is_empty()).is_true()
	assert_bool(HllEndingTransition.bridge(RefCounted.new()).is_wired()).is_false()


func test_it_cannot_end_twice_or_with_a_mismatched_epilogue() -> void:
	var earned := _earned()
	var wired := HllEndingTransition.from_callable(_record)
	assert_bool(_finish(earned, wired).ok()).is_true()
	assert_int(_finish(earned, wired).status).is_equal(HllEndingHandoff.Status.ALREADY_ENDED)
	var other := _earned()
	(other["epilogue"] as HllEndingComposer.Epilogue).ending = &"the_great_flood"
	assert_int(_finish(other, wired).status).is_equal(HllEndingHandoff.Status.BAD_EPILOGUE)
	var none := _earned()
	none["verdict"] = HllEndingJudge.Verdict.new()
	assert_int(_finish(none, wired).status).is_equal(HllEndingHandoff.Status.NO_VERDICT)
	var bad_gen := _earned()
	var refused := HllEndingHandoff.finish(
		"p", {}, bad_gen["rep"], bad_gen["verdict"], bad_gen["epilogue"], 0, wired
	)
	assert_int(refused.status).is_equal(HllEndingHandoff.Status.BAD_GENERATION)
	assert_int(_calls.size()).is_equal(1)


func test_unreadable_host_answers_are_refusals() -> void:
	var answers: Array = [
		null,
		42,
		"yes",
		{"ok": "true"},
		{"ok": 1, "status": 0},
		RefCounted.new(),
	]
	for raw: Variant in answers:
		var answer := HllEndingTransition.read_answer(raw)
		assert_bool(bool(answer["ok"])).is_false()
	var good := HllEndingTransition.read_answer({"ok": true, "status": 3, "payload": []})
	assert_bool(bool(good["ok"])).is_true()
	assert_dict(good["payload"]).is_empty()
