# gdlint: disable=max-public-methods
extends GdUnitTestSuite
## The host's door for social requests: shape, sender, ownership, phase and rate checks, one
## answer per request id even after a reconnect, and a hostile link that duplicates, reorders
## and replays requests.

const STATUS := HllSocialResult.Status
const STORY: StringName = &"story_ep1_day_sock_trail"

var w: HllSocialSamples.World
var host: HllSocialHost
var party: Array[StringName] = [&"ana", &"bo"]


func before_test() -> void:
	w = HllSocialSamples.rich_world()
	host = HllSocialHost.new(w.social)
	w.social.trust.ensure(&"ana", &"baby", &"bo", &"baby", 1)


func _request(
	request_id: int, kind: String, id: String, use: String = "", arg: String = ""
) -> Dictionary:
	return {"request_id": request_id, "kind": kind, "id": id, "use": use, "arg": arg}


func _ask(
	request: Variant,
	phase: Phase.Id = Phase.Id.DAY,
	now: int = 0,
	player: int = 7,
	actor: StringName = &"ana"
) -> HllSocialResult:
	return host.handle(player, actor, request, phase, now, party, w.state, w.book)


func _photo() -> String:
	return String(HllSocialSamples.keepsake_of(w, STORY))


func _fund(amount: int) -> void:
	var n := 0
	while w.social.tokens.balance < amount:
		n += 1
		w.social.tokens.grant(1, "fund_%d" % n, 1)


func test_a_keepsake_request_runs_through_the_host() -> void:
	var result := _ask(_request(1, "use_keepsake", _photo(), "boost_bond", "ana|bo"))
	assert_bool(result.ok()).is_true()
	assert_int(w.social.trust.value_of(&"ana", &"bo")).is_equal(33)
	assert_str(result.line).is_not_empty()


func test_a_token_request_runs_through_the_host() -> void:
	_fund(1)
	var result := _ask(_request(1, "spend_token", "reroll", "", "offer_a"))
	assert_bool(result.ok()).is_true()
	assert_dict(w.social.tokens.peek_directive()).is_not_empty()


func test_a_mentor_request_runs_through_the_host() -> void:
	w.social.mentors.adopt(&"gran", 1, 80, 1, 5, &"grumpy_grandpa")
	assert_bool(_ask(_request(1, "ask_mentor", "gran", "teach", "sock_judo")).ok()).is_true()
	assert_bool(_ask(_request(2, "ask_mentor", "gran", "quest")).ok()).is_true()
	var assist := _ask(_request(3, "ask_mentor", "gran", "assist", "battle_1"), Phase.Id.NIGHT)
	assert_bool(assist.ok()).is_true()
	assert_int(w.state.get_q(&"lesson_sock_judo_ana")).is_equal(1)


func test_a_malformed_request_is_refused_before_anything_runs() -> void:
	var good := _request(1, "use_keepsake", _photo(), "boost_bond", "ana|bo")
	var cases: Array = [
		"hello",
		null,
		[],
		{},
		{"request_id": 1},
		_request(0, "use_keepsake", "keepsake_1"),
		_request(-4, "use_keepsake", "keepsake_1"),
		_request(2147483648, "use_keepsake", "keepsake_1"),
		_request(1, "claim_reward", "keepsake_1"),
		_request(1, "use_keepsake", "Bad Id"),
		_request(1, "use_keepsake", "x".repeat(65)),
		_request(1, "use_keepsake", "keepsake_1", "Use!", ""),
		_request(1, "use_keepsake", "keepsake_1", "", "A|B"),
		_request(1, "use_keepsake", "keepsake_1", "", "a".repeat(141)),
	]
	var extra := good.duplicate()
	extra["surprise"] = 1
	cases.append(extra)
	var text_id := good.duplicate()
	text_id["request_id"] = "1"
	cases.append(text_id)
	var float_id := good.duplicate()
	float_id["request_id"] = 1.5
	cases.append(float_id)
	var before := w.social.to_dict()
	for request: Variant in cases:
		assert_int(_ask(request).status).is_equal(STATUS.INVALID)
	assert_dict(w.social.to_dict()).is_equal(before)


func test_only_a_member_of_the_party_can_ask() -> void:
	var outsider := host.handle(
		7,
		&"zed",
		_request(1, "ask_mentor", "gran", "quest"),
		Phase.Id.DAY,
		0,
		party,
		w.state,
		w.book
	)
	assert_int(outsider.status).is_equal(STATUS.NOT_OWNER)


func test_a_bond_can_only_be_asked_by_one_of_the_two() -> void:
	w.social.trust.ensure(&"bo", &"baby", &"cy", &"baby", 1)
	var result := _ask(_request(1, "use_keepsake", _photo(), "boost_bond", "bo|cy"))
	assert_int(result.status).is_equal(STATUS.NOT_OWNER)
	assert_int(w.social.trust.value_of(&"bo", &"cy")).is_equal(25)


func test_a_request_in_the_wrong_phase_is_refused_and_remembered() -> void:
	var request := _request(1, "use_keepsake", _photo(), "boost_bond", "ana|bo")
	var result := _ask(request, Phase.Id.NIGHT)
	assert_int(result.status).is_equal(STATUS.WRONG_PHASE)
	var again := _ask(request, Phase.Id.DAY)
	assert_int(again.status).is_equal(STATUS.WRONG_PHASE)
	assert_bool(again.duplicate).is_true()
	assert_bool(_ask(_request(2, "use_keepsake", _photo(), "boost_bond", "ana|bo")).ok()).is_true()


func test_teaching_waits_for_the_day_and_help_waits_for_a_fight() -> void:
	w.social.mentors.adopt(&"gran", 1, 80, 1, 5, &"grumpy_grandpa")
	(
		assert_int(
			_ask(_request(1, "ask_mentor", "gran", "teach", "sock_judo"), Phase.Id.NIGHT).status
		)
		. is_equal(STATUS.WRONG_PHASE)
	)
	(
		assert_int(_ask(_request(2, "ask_mentor", "gran", "assist", "b1"), Phase.Id.SUNSET).status)
		. is_equal(STATUS.WRONG_PHASE)
	)
	assert_int(_ask(_request(3, "ask_mentor", "gran", "dance")).status).is_equal(STATUS.UNKNOWN)


func test_a_retried_request_gets_the_stored_answer_and_runs_once() -> void:
	var request := _request(5, "use_keepsake", _photo(), "boost_bond", "ana|bo")
	var first := _ask(request)
	var value := w.social.trust.value_of(&"ana", &"bo")
	var again := _ask(request)
	assert_bool(first.ok()).is_true()
	assert_bool(again.duplicate).is_true()
	assert_int(again.status).is_equal(first.status)
	assert_str(again.line).is_equal(first.line)
	assert_int(w.social.trust.value_of(&"ana", &"bo")).is_equal(value)


func test_the_stored_answer_survives_a_reconnect_with_a_new_peer() -> void:
	var request := _request(5, "use_keepsake", _photo(), "boost_bond", "ana|bo")
	_ask(request, Phase.Id.DAY, 0, 7)
	var value := w.social.trust.value_of(&"ana", &"bo")
	var again := _ask(request, Phase.Id.DAY, 9000, 7)
	assert_bool(again.duplicate).is_true()
	assert_int(w.social.trust.value_of(&"ana", &"bo")).is_equal(value)


func test_two_players_may_use_the_same_request_id() -> void:
	_fund(2)
	var a := _ask(_request(1, "spend_token", "reroll", "", "offer_a"), Phase.Id.DAY, 0, 7)
	var b := _ask(_request(1, "spend_token", "reroll", "", "offer_b"), Phase.Id.DAY, 0, 8, &"bo")
	assert_bool(a.ok()).is_true()
	assert_bool(b.duplicate).is_false()
	assert_int(b.status).is_equal(STATUS.NOTHING_TO_DO)


func test_a_flood_of_requests_is_rate_limited_and_recovers() -> void:
	var limited := 0
	for i in 12:
		var result := _ask(
			_request(i + 1, "spend_token", "reroll", "", "offer_%d" % i), Phase.Id.DAY, 0
		)
		if result.status == STATUS.RATE_LIMITED:
			limited += 1
	assert_int(limited).is_equal(6)
	var later := _ask(_request(100, "spend_token", "reroll", "", "offer_x"), Phase.Id.DAY, 10000)
	assert_int(later.status).is_not_equal(STATUS.RATE_LIMITED)


func test_a_player_cannot_report_events_or_set_trust_through_the_host() -> void:
	var before := w.social.to_dict()
	for kind in ["report_event", "apply_trust", "earn_token", "grant_tokens"]:
		assert_int(_ask(_request(1, kind, "shared_snack", "", "ana|bo")).status).is_equal(
			STATUS.INVALID
		)
	assert_dict(w.social.to_dict()).is_equal(before)


func test_a_hostile_link_that_duplicates_and_replays_changes_nothing_extra() -> void:
	var requests: Array[Dictionary] = []
	for i in 6:
		var mode := "quest" if i == 0 else "teach"
		requests.append(_request(i + 1, "ask_mentor", "gran", mode, "sock_judo"))
	var clean_world := HllSocialSamples.rich_world()
	clean_world.social.mentors.adopt(&"gran", 1, 80, 1, 5, &"grumpy_grandpa")
	var clean := HllSocialHost.new(clean_world.social)
	for request in requests:
		clean.handle(
			7, &"ana", request, Phase.Id.DAY, 0, party, clean_world.state, clean_world.book
		)
	w.social.mentors.adopt(&"gran", 1, 80, 1, 5, &"grumpy_grandpa")
	var rng := HllTestRng.new(12)
	var noisy: Array = requests.duplicate()
	noisy.append_array(rng.shuffled(requests))
	noisy.append_array(rng.shuffled(requests))
	var now := 0
	for request: Dictionary in noisy:
		now += 5000
		_ask(request, Phase.Id.DAY, now)
	assert_dict(w.social.to_dict()["mentors"]).is_equal(clean_world.social.to_dict()["mentors"])
	assert_dict(w.social.lines.novelty.to_dict()).is_equal(
		clean_world.social.lines.novelty.to_dict()
	)
