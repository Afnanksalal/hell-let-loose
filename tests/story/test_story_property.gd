extends GdUnitTestSuite
## Seeded random play over the whole shipped story: random choices, random votes, random
## absences, interruptions, saves and reloads, for many days. Whatever the dice say, the
## campaign never holds contradictory state, a phase never leaves the party stuck, a refused
## request changes nothing, a save never changes the story and the journal never shows a
## clue the character does not have. A failure names the seed; replay it with
## HLL_FUZZ_SEED=<seed>.

const DAYS := 10
const CHARACTERS: Array[StringName] = [&"ana", &"ben", &"cara"]

var _registry: HllRegistry


func before() -> void:
	_registry = HllContent.load_all()


class Campaign:
	extends RefCounted
	var rng: HllTestRng
	var state: CampaignState
	var engine: HllStoryEngine
	var pipeline: HllNarrationPipeline
	var failures: Array[String] = []
	var storylets_played: int = 0
	var refusals_checked: int = 0
	var saves: int = 0
	var interruptions: int = 0
	var votes: int = 0


func _new_campaign(seed_value: int) -> Campaign:
	var run := Campaign.new()
	run.rng = HllTestRng.new(seed_value)
	run.state = CampaignState.new()
	run.state.rng_seed = seed_value
	run.engine = HllStoryEngine.new(_registry, run.state)
	run.pipeline = HllNarrationPipeline.new(_registry)
	return run


func _snapshot(run: Campaign) -> Dictionary:
	return {
		"state": HllSaveCodec.revive(HllSaveCodec.plain_data(run.state.to_dict())),
		"journal": HllSaveCodec.revive(HllSaveCodec.plain_data(run.engine.journal.to_dict())),
	}


func _fail(run: Campaign, message: String) -> void:
	run.failures.append("day %d: %s" % [run.state.day_index, message])


func _check_state(run: Campaign, context: String) -> void:
	for problem in run.engine.state_problems():
		_fail(run, "%s: %s" % [context, problem])


## Saves through the real codec and loads into a fresh engine; the story must be unchanged.
func _reload(run: Campaign) -> void:
	var before := _snapshot(run)
	var memory := HllMemory.new()
	var habits := HllMemory.new(HllLoopRules.habit_config())
	var payload := HllSave.payload_of(run.state, memory, habits, null, null, run.engine.journal)
	var codec := HllSaveCodec.new()
	var encoded := codec.encode(HllSaveCodec.KIND_CAMPAIGN, payload)
	if not encoded.ok():
		_fail(run, "save refused: %s" % encoded.error)
		return
	var loaded := codec.decode(encoded.text.to_utf8_buffer(), HllSaveCodec.KIND_CAMPAIGN)
	if not loaded.ok():
		_fail(run, "load refused: %s" % loaded.message)
		return
	var back := HllSave.from_payload(loaded.payload)
	run.state = back["campaign"]
	var was_interrupted := run.engine.interrupted
	run.engine = HllStoryEngine.new(_registry, run.state, back["story"])
	run.engine.interrupted = was_interrupted
	run.saves += 1
	var difference := _difference(before, _snapshot(run), "$")
	if not difference.is_empty():
		_fail(run, "a save and reload changed the story at %s" % difference)


## The path of the first difference between two plain values, or "" when they are equal.
func _difference(a: Variant, b: Variant, path: String) -> String:
	if a is Dictionary and b is Dictionary:
		return _dict_difference(a, b, path)
	if a is Array and b is Array:
		return _array_difference(a, b, path)
	if (a is float or a is int) and (b is float or b is int):
		# JSON keeps about 15 digits of a float.
		var close := absf(float(a) - float(b)) <= 1.0e-9 * maxf(1.0, absf(float(a)))
		return "" if close else "%s (%s, then %s)" % [path, a, b]
	return "" if HllStorylet.same_value(a, b) else "%s (%s, then %s)" % [path, a, b]


func _dict_difference(a: Dictionary, b: Dictionary, path: String) -> String:
	for key: Variant in a:
		if not b.has(key):
			return "%s.%s (missing after reload)" % [path, key]
		var inner := _difference(a[key], b[key], "%s.%s" % [path, key])
		if not inner.is_empty():
			return inner
	for key: Variant in b:
		if not a.has(key):
			return "%s.%s (new after reload)" % [path, key]
	return ""


func _array_difference(a: Array, b: Array, path: String) -> String:
	if a.size() != b.size():
		return "%s (length %d, then %d)" % [path, a.size(), b.size()]
	for i in a.size():
		var inner := _difference(a[i], b[i], "%s[%d]" % [path, i])
		if not inner.is_empty():
			return inner
	return ""


func _random_externals(run: Campaign) -> void:
	var rng := run.rng
	for flag in [&"vase_broken", &"has_flashlight", &"dog_friend"]:
		if rng.chance(0.2):
			run.state.set_q(flag, true)
	for who in [&"dog", &"mom", &"dad"]:
		if rng.chance(0.25):
			run.engine.set_away(who, rng.chance(0.6))
	run.state.set_q(
		&"suspicion",
		clampf(float(run.state.get_q(&"suspicion", 0.0)) + rng.float_in(-15.0, 25.0), 0.0, 100.0)
	)
	if rng.chance(0.3):
		run.state.add_q(&"cookies_eaten", 1.0)


func _try_bad_requests(run: Campaign, offer: HllStoryEngine.Offer) -> void:
	var before := _snapshot(run)
	var bad: Array[int] = [-1, offer.storylet.choices.size(), 1000000, -1000000]
	for index in bad:
		var outcome := run.engine.choose(index, [CHARACTERS[0]], offer.serial)
		if outcome.status != HllStoryEngine.ChoiceStatus.NOT_AVAILABLE:
			_fail(
				run,
				"index %d on %s was not refused (%d)" % [index, offer.storylet.id, outcome.status]
			)
	var stale := run.engine.choose(offer.choices[0], [CHARACTERS[0]], offer.serial + 17)
	if stale.status != HllStoryEngine.ChoiceStatus.STALE:
		_fail(run, "a stale serial was not refused")
	for index in offer.storylet.choices.size():
		if not offer.choices.has(index):
			var hidden := run.engine.choose(index, [CHARACTERS[0]], offer.serial)
			if hidden.status != HllStoryEngine.ChoiceStatus.NOT_AVAILABLE:
				_fail(run, "hidden choice %d on %s was accepted" % [index, offer.storylet.id])
	run.refusals_checked += 1
	if _snapshot(run) != before:
		_fail(run, "refused requests changed the story")


func _answer(run: Campaign, first_offer: HllStoryEngine.Offer) -> void:
	var offer := first_offer
	while offer != null and offer.has_story():
		run.storylets_played += 1
		if offer.choices.is_empty():
			_fail(run, "%s offered no choice (soft lock)" % offer.storylet.id)
			return
		if run.rng.chance(0.3):
			_try_bad_requests(run, offer)
		var outcome: HllStoryEngine.Outcome
		if run.rng.chance(0.4):
			var ballots: Dictionary = {}
			for who in CHARACTERS:
				if run.rng.chance(0.8):
					ballots[who] = run.rng.int_in(-1, offer.storylet.choices.size())
			run.votes += 1
			outcome = run.engine.choose_by_vote(ballots, offer.serial)
		else:
			var who: Array[StringName] = [StringName(run.rng.pick(CHARACTERS))]
			outcome = run.engine.choose(int(run.rng.pick(offer.choices)), who, offer.serial)
		if not outcome.applied():
			_fail(
				run,
				(
					"%s refused a valid choice (%d: %s)"
					% [offer.storylet.id, outcome.status, outcome.problems]
				)
			)
			return
		_check_state(run, "after %s" % offer.storylet.id)
		offer = outcome.offer


## Interrupts with a story waiting, optionally through a save, and resumes it.
func _interrupt_during(
	run: Campaign, phase: Phase.Id, offer: HllStoryEngine.Offer
) -> HllStoryEngine.Offer:
	run.interruptions += 1
	run.engine.interrupt("random")
	if run.engine.begin_phase(phase).status != HllStoryEngine.OfferStatus.INTERRUPTED:
		_fail(run, "an interrupted engine offered a phase")
	if (
		run.engine.choose(offer.choices[0], [CHARACTERS[0]]).status
		!= HllStoryEngine.ChoiceStatus.INTERRUPTED
	):
		_fail(run, "an interrupted engine took a choice")
	if run.rng.chance(0.5):
		_reload(run)
	var resumed := run.engine.resume()
	if resumed.storylet == null or resumed.storylet.id != offer.storylet.id:
		_fail(run, "resume lost the waiting storylet %s" % offer.storylet.id)
		return offer
	return resumed


func _phase(run: Campaign, phase: Phase.Id) -> void:
	for cue in run.pipeline.play(phase, run.state, run.engine.journal):
		if cue.text.is_empty() or cue.seconds <= 0.0:
			_fail(run, "narration cue %s is empty" % cue.line_id)
	var offer := run.engine.begin_phase(phase)
	if offer.status == HllStoryEngine.OfferStatus.INTERRUPTED:
		_fail(run, "an engine that was not interrupted said it was")
	if offer.has_story():
		if run.rng.chance(0.15):
			offer = _interrupt_during(run, phase, offer)
		if run.rng.chance(0.25):
			var swapped := run.engine.set_away(&"dog", true)
			if swapped != null:
				offer = swapped
		_answer(run, offer)
	elif offer.status != HllStoryEngine.OfferStatus.UNAVAILABLE:
		_fail(run, "%s offered nothing (%d)" % [Phase.label(phase), offer.status])
	if run.engine.has_pending():
		_fail(run, "a storylet is still waiting after %s" % Phase.label(phase))
	_check_state(run, Phase.label(phase))


func _day(run: Campaign) -> void:
	_random_externals(run)
	_phase(run, Phase.Id.DAY)
	_phase(run, Phase.Id.SUNSET)
	var caught := run.rng.chance(0.25)
	run.state.set_q(&"bedtime_caught", caught)
	if not caught:
		_phase(run, Phase.Id.NIGHT)
		var won := run.rng.chance(0.5)
		run.state.set_q(&"night_won", won)
		run.state.set_q(&"night_lost", not won)
	_phase(run, Phase.Id.DAWN)
	_check_state(run, "the end of the day")
	if run.rng.chance(0.5):
		_reload(run)
	run.state.day_index += 1


func _views_are_honest(run: Campaign) -> void:
	for who in CHARACTERS:
		for objective in run.engine.view(who):
			for clue: Dictionary in objective["clues"]:
				if not run.engine.journal.has_clue(clue["id"], who):
					_fail(run, "%s sees clue %s they never found" % [who, clue["id"]])
	for objective in run.engine.view(&"outsider"):
		for clue: Dictionary in objective["clues"]:
			if not clue["shared"]:
				_fail(run, "an outsider sees the personal clue %s" % clue["id"])


func test_random_campaigns_never_break_the_story() -> void:
	var base_seed := HllFuzz.env_seed(2026)
	var campaigns := HllFuzz.env_iterations(25)
	var finished := 0
	for i in campaigns:
		var seed_value := base_seed + i
		var run := _new_campaign(seed_value)
		run.state.day_index = 1 if run.rng.chance(0.7) else 0
		for _day_number in DAYS:
			_day(run)
		_views_are_honest(run)
		(
			assert_array(run.failures)
			. override_failure_message("seed %d: %s" % [seed_value, run.failures])
			. is_empty()
		)
		assert_int(run.storylets_played).is_greater(DAYS)
		if run.state.has_flag(&"ep1_done"):
			finished += 1
			var objective := run.engine.journal.objective_state(&"ep1_find_source")
			(
				assert_bool(objective == "done" or objective == "failed")
				. override_failure_message("seed %d: objective is %s" % [seed_value, objective])
				. is_true()
			)
	# Over ten days nearly every campaign reaches the episode and finishes it.
	assert_int(finished).is_greater(campaigns * 8 / 10)


func test_campaigns_with_the_same_seed_tell_the_same_story() -> void:
	var tellings: Array = []
	for _round in 2:
		var run := _new_campaign(777)
		run.state.day_index = 1
		for _day_number in 6:
			_day(run)
		tellings.append(_snapshot(run))
	assert_dict(tellings[0]).is_equal(tellings[1])


func test_random_play_exercises_the_hard_cases() -> void:
	var totals := {"refusals": 0, "saves": 0, "interruptions": 0, "votes": 0}
	for i in 12:
		var run := _new_campaign(900 + i)
		run.state.day_index = 1
		for _day_number in DAYS:
			_day(run)
		(
			assert_array(run.failures)
			. override_failure_message("seed %d: %s" % [900 + i, run.failures])
			. is_empty()
		)
		totals["refusals"] += run.refusals_checked
		totals["saves"] += run.saves
		totals["interruptions"] += run.interruptions
		totals["votes"] += run.votes
	for key: String in totals:
		assert_int(totals[key]).override_failure_message("never exercised: " + key).is_greater(0)
