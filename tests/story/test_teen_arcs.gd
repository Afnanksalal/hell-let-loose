extends GdUnitTestSuite
## The four teen arcs are branching chains of storylets that only a teen sees. They set the
## `arc_*` flags the stage rules read, the validator and explorer prove each can be finished,
## and playing the real engine finishes them, whichever choices are taken.

const DAY := Phase.Id.DAY
const TEEN := 3
const ARC_DAYS: int = 80
const CHARACTER: StringName = &"ana"

var fx := HllStoryFixtures


func _problems(extra: Array) -> Array[String]:
	var all: Array = HllStoryFixtures.floor_storylets()
	all.append_array(extra)
	return HllStoryValidator.validate(HllStoryFixtures.registry(all, [], [], []))


func _flagged(problems: Array[String], needle: String) -> void:
	(
		assert_bool(HllStoryFixtures.has_problem(problems, needle))
		. override_failure_message("expected '%s' in %s" % [needle, problems])
		. is_true()
	)


func _milestone() -> Dictionary:
	return fx.set_flag(&"milestone_arc_first_crush")


## A teen's storylet: it needs the youngest stage to be a teen's.
func _teen_step(id: StringName, conditions: Array, effects: Array) -> HllStorylet:
	var gate := [fx.cond(&"scene_stage", "==", TEEN)]
	gate.append_array(conditions)
	var out := fx.storylet(id, DAY, [fx.choice("Go on.", effects)], gate, 6)
	out.once = true
	return out


## Plays `days` days of a campaign whose youngest stage is `stage`: one day storylet a day,
## each choice taken by `pick` (a Callable of the offered indexes and the day). Returns the
## engine's campaign.
func _live(stage: int, seed_value: int, pick: Callable, days: int = ARC_DAYS) -> CampaignState:
	var state := CampaignState.new()
	state.rng_seed = seed_value
	var engine := HllStoryEngine.new(HllContent.shared(), state)
	for day in range(1, days + 1):
		state.day_index = day
		state.set_q(HllLifeFront.SCENE_STAGE_QUALITY, stage)
		state.set_q(HllLifeFront.SCENE_STAGE_DAYS_QUALITY, day)
		var offer := engine.begin_phase(DAY)
		while offer != null and offer.has_story():
			var index: int = pick.call(offer.choices, day)
			var out := engine.choose(index, [CHARACTER] as Array[StringName], offer.serial)
			assert_bool(out.applied()).override_failure_message("%s" % [out.problems]).is_true()
			offer = out.offer
	assert_array(HllStoryContract.state_problems(state)).is_empty()
	return state


func _first(offered: Array, _day: int) -> int:
	return offered[0]


func _last(offered: Array, _day: int) -> int:
	return offered[offered.size() - 1]


func _arcs_done(state: CampaignState) -> Array[StringName]:
	var out: Array[StringName] = []
	for arc: Dictionary in HllStoryContract.ARCS:
		if state.has_flag(arc["flag"]):
			out.append(arc["flag"])
	return out


func test_the_arcs_are_the_ones_the_teen_stage_asks_for() -> void:
	var teen := HllStageCatalogue.load_default().at(TEEN)
	var wanted: Array[StringName] = []
	for id in teen.arc_ids():
		wanted.append(StringName(HllStagePacing.ARC_PREFIX + String(id)))
	var told: Array[StringName] = []
	for arc: Dictionary in HllStoryContract.ARCS:
		told.append(arc["flag"])
	assert_array(told).is_equal(wanted)


func test_every_arc_storylet_is_shipped_and_only_for_teens() -> void:
	var registry := HllContent.shared()
	var steps := 0
	for id in registry.ids(HllContent.KIND_STORYLET):
		if not String(id).begins_with("teen_"):
			continue
		steps += 1
		var storylet := registry.get_resource(HllContent.KIND_STORYLET, id) as HllStorylet
		var gated := false
		for cond: Dictionary in storylet.conditions:
			gated = gated or (cond["quality"] == &"scene_stage" and cond["value"] == TEEN)
		assert_bool(gated).override_failure_message("%s is not for teens only" % id).is_true()
		assert_int(storylet.choices.size()).is_between(3, 3)
		assert_bool(storylet.once).is_true()
	assert_int(steps).is_equal(HllStoryContract.ARCS.size() * 4)


func test_the_shipped_arcs_pass_the_validator_and_the_explorer() -> void:
	assert_array(HllStoryValidator.validate(HllContent.load_all())).is_empty()


func test_a_teen_finishes_every_arc_whichever_choices_are_taken() -> void:
	var picks: Array[Callable] = [
		_first,
		_last,
		func(offered: Array, day: int) -> int: return offered[day % offered.size()],
		func(offered: Array, day: int) -> int: return offered[(day * 7 + 1) % offered.size()],
	]
	for pick in picks:
		var state := _live(TEEN, 20261, pick)
		assert_array(_arcs_done(state)).override_failure_message("not all arcs done").has_size(4)


func test_any_seeded_random_play_finishes_the_arcs() -> void:
	for seed_value in 12:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value + 99
		var random := func(offered: Array, _day: int) -> int:
			return offered[rng.randi() % offered.size()]
		var state := _live(TEEN, seed_value, random)
		assert_array(_arcs_done(state)).has_size(4)


func test_the_arcs_take_their_time() -> void:
	# A slow burn: the first arc is not done in the first week, and three arcs not before the
	# teen's own minimum is near.
	var early := _live(TEEN, 5, _first, 8)
	assert_array(_arcs_done(early)).is_empty()
	var teen := HllStageCatalogue.load_default().at(TEEN)
	var middle := _live(TEEN, 5, _first, teen.min_days - 12)
	assert_int(_arcs_done(middle).size()).is_less(3)


func test_a_child_never_meets_an_arc() -> void:
	for stage in [0, 1, 2, 4]:
		var state := _live(stage, 3, _first)
		assert_array(_arcs_done(state)).is_empty()
		for arc: Dictionary in HllStoryContract.ARCS:
			assert_bool(state.qualities.has(arc["beat"])).is_false()


# --- the validator and the explorer prove each arc can be finished -------------------------


func test_an_arc_with_no_way_to_finish_is_found() -> void:
	var start := _teen_step(&"x1", [], [fx.set_flag(&"crush_beat", &"bold")])
	var problems := _problems([start])
	_flagged(problems, "arc 'arc_first_crush': no storylet sets arc_first_crush")
	_flagged(problems, "no storylet reads the beat 'bold'")
	_flagged(problems, "no choice writes the beat 'plan'")


func test_an_arc_whose_finale_sets_no_milestone_is_found() -> void:
	var steps: Array = [
		_teen_step(&"m1", [], [fx.set_flag(&"crush_beat", &"bold")]),
		_teen_step(
			&"m2", [fx.cond(&"crush_beat", "==", &"bold")], [fx.set_flag(&"crush_beat", &"shy")]
		),
		_teen_step(
			&"m3", [fx.cond(&"crush_beat", "==", &"shy")], [fx.set_flag(&"crush_beat", &"plan")]
		),
		_teen_step(
			&"m4", [fx.cond(&"crush_beat", "==", &"plan")], [fx.set_flag(&"arc_first_crush")]
		),
	]
	_flagged(_problems(steps), "no storylet sets its milestone milestone_arc_first_crush")


func test_an_arc_storylet_open_to_everyone_is_found() -> void:
	var open := fx.storylet(
		&"open", DAY, [fx.choice("Go on.", [fx.set_flag(&"arc_first_crush")])], [], 6
	)
	_flagged(_problems([open]), "storylet 'open' is not limited to teens")


func test_an_arc_that_can_loop_without_finishing_is_found() -> void:
	# Every beat is written and read, and the flag is set, but the step that sets it needs a
	# beat only a step that already needs it can write.
	var loop: Array = [
		_teen_step(&"l1", [], [fx.set_flag(&"crush_beat", &"bold")]),
		_teen_step(
			&"l2", [fx.cond(&"crush_beat", "==", &"bold")], [fx.set_flag(&"crush_beat", &"shy")]
		),
		_teen_step(
			&"l3", [fx.cond(&"crush_beat", "==", &"shy")], [fx.set_flag(&"crush_beat", &"bold")]
		),
		_teen_step(
			&"l4",
			[fx.cond(&"crush_beat", "==", &"plan")],
			[fx.set_flag(&"crush_beat", &"plan"), fx.set_flag(&"arc_first_crush"), _milestone()]
		),
	]
	_flagged(_problems(loop), "arc 'arc_first_crush' can never be completed")


func test_an_arc_with_a_choice_that_strands_the_player_is_found() -> void:
	var s2 := (
		fx
		. storylet(
			&"s2",
			DAY,
			[
				fx.choice("Fine.", [fx.set_flag(&"crush_beat", &"plan")]),
				fx.choice("Strand.", [fx.set_flag(&"crush_beat", &"shy")]),
			],
			[fx.cond(&"scene_stage", "==", TEEN), fx.cond(&"crush_beat", "==", &"bold")],
			6
		)
	)
	s2.once = true
	var steps: Array = [
		_teen_step(&"s1", [], [fx.set_flag(&"crush_beat", &"bold")]),
		s2,
		_teen_step(
			&"s3",
			[fx.cond(&"crush_beat", "==", &"plan")],
			[fx.set_flag(&"arc_first_crush"), _milestone()]
		),
		_teen_step(
			&"s4", [fx.cond(&"crush_beat", "==", &"shy")], [fx.set_flag(&"crush_beat", &"shy")]
		),
	]
	_flagged(_problems(steps), "arc 'arc_first_crush' can stall in the state")
