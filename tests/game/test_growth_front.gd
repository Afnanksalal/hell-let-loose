# gdlint: disable=max-public-methods
# Each test is a public method because GdUnit4 runs the public test_* functions of a
# suite; splitting a suite by count would scatter the cases of one subject.
extends GdUnitTestSuite
## HllGrowthFront, the game's side of what the nights pay, what the babies remember and how
## they grow: every real event becomes a memory once, a night pays once, a notice reaches
## the right player's own file once, a character moves up a stage only at dawn and the
## three sections round-trip through a save and a checkpoint.

const PROGRESS_FILE := "user://test_growth_progress.json"
const PLAYER_FILE := "user://test_growth_player.json"
const ANA: StringName = &"ana"
const BO: StringName = &"bo"

var _state: CampaignState
var _memory: HllMemory
var _habits: HllMemory
var _front: HllGrowthFront


func before_test() -> void:
	_remove_files()
	_state = CampaignState.new()
	_memory = HllMemory.new()
	_habits = HllMemory.new(HllLoopRules.habit_config())
	_front = _new_front()


func after_test() -> void:
	_remove_files()


func _remove_files() -> void:
	for path in [PROGRESS_FILE, PLAYER_FILE]:
		DirAccess.remove_absolute(path)


func _new_front(saved: Dictionary = {}) -> HllGrowthFront:
	var front := HllGrowthFront.new()
	front.personal_path = PROGRESS_FILE
	front.player_path = PLAYER_FILE
	front.begin(_state, _memory, _habits, [ANA, BO], saved)
	return front


## A night's journal entry for a story choice, as the story engine writes it.
func _choice(day: int, storylet: String, index: int) -> void:
	_state.day_index = day
	_state.log_event(HllStorySelector.JOURNAL_CHOICE, StringName(storylet), {"index": index})


# --- starting ---------------------------------------------------------------------------


func test_a_new_game_starts_the_first_generation_with_every_actor_at_infancy() -> void:
	assert_int(_front.legacy.generation).is_equal(1)
	assert_int(_front.legacy.stage_of(ANA)).is_equal(0)
	assert_int(_front.legacy.stage_of(BO)).is_equal(0)
	assert_bool(_front.progress.balance(&"toy_parts") == 0).is_true()
	assert_dict(_front.book.records).is_empty()
	assert_int(_front.host.generation).is_equal(1)


func test_a_saved_game_keeps_its_own_objects_and_actors_not_in_it_are_added() -> void:
	var saved_progress := HllCampaignProgress.new()
	saved_progress.balances[&"toy_parts"] = 7
	var saved_legacy := HllLegacy.new()
	saved_legacy.generation = 2
	saved_legacy.register_actor(ANA, 0)
	saved_legacy.stages[ANA] = {"stage": 2, "since_day": 4}
	var book := HllMemoryBook.new(HllMemoryRules.load_default(), _memory, _habits, 2)
	var front := _new_front(
		{"progression": saved_progress, "legacy": saved_legacy, "chronicle": book}
	)
	assert_int(front.progress.balance(&"toy_parts")).is_equal(7)
	assert_int(front.legacy.generation).is_equal(2)
	assert_int(front.legacy.stage_of(ANA)).is_equal(2)
	assert_int(front.legacy.stage_of(BO)).is_equal(0)
	assert_int(front.book.generation).is_equal(2)
	assert_int(front.host.generation).is_equal(2)


# --- memories from real events ------------------------------------------------------------


func test_a_household_verb_makes_a_memory_once_a_day() -> void:
	_front.note_verb(&"feed_dog", ANA, _state)
	assert_bool(_habits.has_memory(&"dog")).is_true()
	assert_dict(_front.book.records).contains_keys([&"dog"])
	var strength := _habits.strength_of(&"dog")
	_front.note_verb(&"feed_dog", ANA, _state)
	assert_float(_habits.strength_of(&"dog")).is_equal(strength)
	_state.day_index = 1
	_front.note_verb(&"feed_dog", ANA, _state)
	assert_float(_habits.strength_of(&"dog")).is_greater(strength)


func test_a_verb_no_rule_cares_about_changes_nothing() -> void:
	_front.note_verb(&"look_around", ANA, _state)
	assert_dict(_front.book.records).is_empty()
	assert_bool(_habits.has_memory(&"dog")).is_false()


func test_a_move_the_battle_accepted_is_a_skill_once_a_day() -> void:
	_front.note_move(&"rattle_rush", ANA, _state)
	assert_bool(_memory.has_memory(&"rattle_rush")).is_true()
	assert_str(String(_front.book.records[&"rattle_rush"]["kind"])).is_equal("skill")
	var before := _front.book.to_dict()
	_front.note_move(&"rattle_rush", ANA, _state)
	assert_dict(_front.book.to_dict()).is_equal(before)


func test_a_won_fight_makes_a_foe_memory_and_a_lost_one_does_not() -> void:
	_front.note_battle_end({"outcome": &"lost"}, &"sock_monster", _state)
	assert_bool(_memory.has_memory(&"foe_sock_monster")).is_false()
	_state.day_index = 1
	_front.note_battle_end({"outcome": &"won"}, &"sock_monster", _state)
	assert_bool(_memory.has_memory(&"foe_sock_monster")).is_true()
	assert_str(String(_front.book.records[&"foe_sock_monster"]["kind"])).is_equal("foe")


# --- the night ------------------------------------------------------------------------------


func test_a_won_night_pays_the_household_and_sets_the_first_win() -> void:
	var paid := _front.report_night(_state, &"won", [ANA, BO])
	assert_bool(paid.ok()).is_true()
	assert_int(_front.progress.balance(&"toy_parts")).is_equal(3)
	assert_int(_front.progress.balance(&"nightmare_essence")).is_equal(1)
	assert_bool(_state.has_flag(HllGrowthFront.MILESTONE_FIRST_WIN)).is_true()
	assert_int(paid.notices.size()).is_equal(2)
	assert_object(_front.last_payout).is_same(paid)


func test_the_same_night_never_pays_twice() -> void:
	_front.report_night(_state, &"won", [ANA])
	var again := _front.report_night(_state, &"won", [ANA])
	assert_bool(again.ok()).is_false()
	assert_int(again.status).is_equal(HllProgressResult.Status.DUPLICATE)
	assert_int(_front.progress.balance(&"toy_parts")).is_equal(3)


func test_a_lost_night_pays_its_small_share_and_no_milestone() -> void:
	var paid := _front.report_night(_state, &"lost", [ANA])
	assert_bool(paid.ok()).is_true()
	assert_int(_front.progress.balance(&"toy_parts")).is_equal(1)
	assert_bool(_state.has_flag(HllGrowthFront.MILESTONE_FIRST_WIN)).is_false()


func test_an_abandoned_night_pays_nothing() -> void:
	var paid := _front.report_night(_state, &"abandoned", [ANA])
	assert_bool(paid.ok()).is_true()
	assert_int(_front.progress.balance(&"toy_parts")).is_equal(0)
	assert_array(paid.notices).is_empty()


func test_each_day_is_its_own_reward() -> void:
	_front.report_night(_state, &"won", [ANA])
	_state.day_index = 1
	assert_bool(_front.report_night(_state, &"won", [ANA]).ok()).is_true()
	assert_int(_front.progress.balance(&"toy_parts")).is_equal(6)


# --- notices ----------------------------------------------------------------------------------


func test_a_notice_reaches_only_its_own_player_and_only_once() -> void:
	var paid := _front.report_night(_state, &"won", [ANA, BO])
	var ana_notice: Dictionary = paid.notices[0]
	assert_str(String(ana_notice["actor"])).is_equal("ana")
	assert_bool(_front.apply_notice(ana_notice, BO)).is_false()
	assert_int(_front.personal.balance(&"stickers")).is_equal(0)
	assert_bool(_front.apply_notice(ana_notice, ANA)).is_true()
	assert_int(_front.personal.balance(&"stickers")).is_equal(1)
	assert_bool(_front.apply_notice(ana_notice, ANA)).is_false()
	assert_int(_front.personal.balance(&"stickers")).is_equal(1)


func test_a_notice_is_written_to_the_players_own_file() -> void:
	var paid := _front.report_night(_state, &"won", [ANA])
	_front.apply_notice(paid.notices[0], ANA)
	var reloaded := HllPersonalProgress.load_or_default(PROGRESS_FILE)
	assert_int(reloaded.balance(&"stickers")).is_equal(1)
	var next := _new_front()
	assert_int(next.personal.balance(&"stickers")).is_equal(1)


func test_junk_instead_of_a_notice_changes_nothing() -> void:
	for junk: Variant in [null, 5, "x", [], {}, {"actor": "ana"}, {"actor": "ana", "grants": 3}]:
		assert_bool(_front.apply_notice(junk, ANA)).is_false()
	assert_int(_front.personal.balance(&"stickers")).is_equal(0)
	assert_bool(FileAccess.file_exists(PROGRESS_FILE)).is_false()


func test_a_client_holds_only_its_own_stickers() -> void:
	var paid := _front.report_night(_state, &"won", [ANA])
	_front.apply_notice(paid.notices[0], ANA)
	var client := HllGrowthFront.new()
	client.personal_path = PROGRESS_FILE
	client.begin_client()
	assert_int(client.personal.balance(&"stickers")).is_equal(1)
	assert_object(client.book).is_null()
	assert_dict(client.state()).is_equal(HllGrowthFront.empty_state())


# --- the morning ---------------------------------------------------------------------------------


func test_dawn_takes_in_each_story_choice_once() -> void:
	_choice(0, "day_vase_wobble", 1)
	assert_int(_front.dawn(_state)).is_equal(1)
	assert_bool(_memory.has_memory(&"story_day_vase_wobble")).is_true()
	assert_int(_front.dawn(_state)).is_equal(0)
	_choice(1, "day_dog_visit", 0)
	assert_int(_front.dawn(_state)).is_equal(1)
	assert_dict(_front.book.records).has_size(2)


func test_a_game_resumed_from_a_save_does_not_take_old_choices_in_again() -> void:
	_choice(0, "day_vase_wobble", 1)
	_front.dawn(_state)
	var resumed := _new_front({"chronicle": _front.book, "legacy": _front.legacy})
	assert_int(resumed.dawn(_state)).is_equal(0)


func test_a_new_dog_friend_is_a_milestone_and_a_friend_memory_once() -> void:
	_state.set_q(&"dog_friend", true)
	var front := HllGrowthFront.new()
	front.personal_path = PROGRESS_FILE
	_state.set_q(&"dog_friend", false)
	front.begin(_state, _memory, _habits, [ANA])
	_state.set_q(&"dog_friend", true)
	assert_int(front.dawn(_state)).is_equal(1)
	assert_bool(_state.has_flag(HllGrowthFront.MILESTONE_DOG_FRIEND)).is_true()
	assert_bool(_memory.has_memory(&"friend_dog")).is_true()
	assert_int(front.dawn(_state)).is_equal(0)


func test_dawn_ends_the_chronicles_day() -> void:
	_front.note_verb(&"feed_dog", ANA, _state)
	_state.day_index = 20
	_front.dawn(_state)
	_front.note_verb(&"feed_dog", ANA, _state)
	assert_dict(_front.book.to_dict()["processed"]).has_size(1)


func test_a_character_moves_up_only_when_play_says_so() -> void:
	_front.legacy.stages[ANA] = {"stage": 0, "since_day": 0}
	# Time alone moves nobody, however long it is.
	_state.day_index = 40
	_front.dawn(_state)
	assert_array(_front.advanced).is_empty()
	assert_int(_front.legacy.stage_of(ANA)).is_equal(0)
	# Three firsts of the day are three milestones: the baby has lived enough.
	for flag: StringName in [
		&"milestone_first_win", &"milestone_first_take", &"milestone_first_eat"
	]:
		_state.set_q(flag, true)
	_front.dawn(_state)
	assert_array(_front.advanced).has_size(2)
	assert_int(_front.legacy.stage_of(ANA)).is_equal(1)
	assert_str(String(_front.advanced[0]["stage"])).is_equal("toddler")
	assert_str(String(_front.advanced[0]["actor"])).is_equal("ana")
	assert_float(float(_state.get_q(&"stage_ana", 0))).is_equal(1.0)
	# The toddler counts from where the baby ended, so the next dawn moves nobody.
	_front.dawn(_state)
	assert_array(_front.advanced).is_empty()


func test_a_young_character_does_not_age_on_a_short_game() -> void:
	_state.set_q(&"milestone_first_win", true)
	for day in 5:
		_state.day_index = day
		_front.dawn(_state)
	assert_int(_front.legacy.stage_of(ANA)).is_equal(0)
	assert_array(_front.advanced).is_empty()


# --- spending ----------------------------------------------------------------------------


func _request(request_id: int, upgrade: StringName) -> Dictionary:
	return HllGrowthFront.buy_request(request_id, upgrade)


func test_a_player_buys_an_upgrade_in_the_morning_and_the_function_follows() -> void:
	_front.progress.balances[&"toy_parts"] = 6
	var bought := _front.buy(1, ANA, _request(1, &"wagon_hitch"), Phase.Id.RESULT, 1000, [ANA])
	assert_bool(bought.ok()).is_true()
	assert_bool(_front.progress.has_function(&"carry_extra")).is_true()
	assert_int(_front.progress.balance(&"toy_parts")).is_equal(2)


func test_the_night_and_a_stranger_cannot_buy() -> void:
	_front.progress.balances[&"toy_parts"] = 6
	var night := _front.buy(1, ANA, _request(1, &"wagon_hitch"), Phase.Id.NIGHT, 1000, [ANA])
	assert_int(night.status).is_equal(HllProgressResult.Status.WRONG_PHASE)
	var stranger := _front.buy(2, &"zed", _request(1, &"wagon_hitch"), Phase.Id.RESULT, 5000, [ANA])
	assert_int(stranger.status).is_equal(HllProgressResult.Status.NOT_OWNER)
	assert_bool(_front.progress.owns_upgrade(&"wagon_hitch")).is_false()
	assert_int(_front.progress.balance(&"toy_parts")).is_equal(6)


func test_a_retried_request_gets_the_first_answer_and_pays_once() -> void:
	_front.progress.balances[&"toy_parts"] = 20
	var first := _front.buy(1, ANA, _request(7, &"wagon_hitch"), Phase.Id.RESULT, 1000, [ANA])
	var again := _front.buy(1, ANA, _request(7, &"wagon_hitch"), Phase.Id.RESULT, 9000, [ANA])
	assert_bool(first.ok()).is_true()
	assert_bool(again.duplicate).is_true()
	assert_int(_front.progress.balance(&"toy_parts")).is_equal(16)


func test_a_bad_or_hostile_request_is_refused_without_a_change() -> void:
	_front.progress.balances[&"toy_parts"] = 20
	for junk: Variant in [
		null, 5, {}, {"request_id": 1}, {"request_id": 0, "kind": "buy_upgrade", "id": "x"}
	]:
		var refused := _front.buy(1, ANA, junk, Phase.Id.RESULT, 1000, [ANA])
		assert_bool(refused.ok()).is_false()
	var unknown := _front.buy(1, ANA, _request(3, &"gold_crib"), Phase.Id.RESULT, 5000, [ANA])
	assert_int(unknown.status).is_equal(HllProgressResult.Status.UNKNOWN_UPGRADE)
	assert_int(_front.progress.balance(&"toy_parts")).is_equal(20)


func test_the_buy_request_has_a_network_schema() -> void:
	var spec := HllGrowthFront.buy_spec()
	assert_bool(spec.require_running).is_true()
	assert_array(spec.phases).contains([int(Phase.Id.RESULT)])
	assert_array(spec.phases).not_contains([int(Phase.Id.NIGHT)])
	var request := _request(4, &"wagon_hitch")
	assert_str(HllSchema.validate(request, spec.schema)).is_empty()
	request["extra"] = 1
	assert_str(HllSchema.validate(request, spec.schema)).is_not_empty()


# --- state, saves and checkpoints --------------------------------------------------------


func test_the_three_sections_fit_their_spec_and_round_trip() -> void:
	_front.report_night(_state, &"won", [ANA])
	_choice(0, "day_vase_wobble", 1)
	_front.dawn(_state)
	var state := _front.state()
	assert_str(HllSchema.validate(state, HllGrowthFront.state_spec())).is_empty()
	var rebuilt := HllGrowthFront.from_state(state, _memory, _habits)
	assert_int((rebuilt["progression"] as HllCampaignProgress).balance(&"toy_parts")).is_equal(3)
	assert_dict((rebuilt["chronicle"] as HllMemoryBook).records).contains_keys(
		[&"story_day_vase_wobble"]
	)
	assert_int((rebuilt["legacy"] as HllLegacy).generation).is_equal(1)


func test_the_first_generations_empty_state_fits_the_spec() -> void:
	(
		assert_str(HllSchema.validate(HllGrowthFront.empty_state(), HllGrowthFront.state_spec()))
		. is_empty()
	)
	assert_dict(HllGrowthFront.new().state()).is_equal(HllGrowthFront.empty_state())


func test_a_damaged_section_is_dropped_for_a_fresh_one() -> void:
	var state := _front.state()
	state["progression"]["balances"] = {"toy_parts": "lots"}
	state["legacy"] = 5
	var rebuilt := HllGrowthFront.from_state(state, _memory, _habits)
	assert_dict(rebuilt).not_contains_keys(["progression", "legacy"])
	assert_dict(rebuilt).contains_keys(["chronicle"])
	assert_dict(HllGrowthFront.from_state({}, _memory, _habits)).is_empty()


func test_a_balance_over_its_cap_is_not_taken_from_a_checkpoint() -> void:
	var state := _front.state()
	state["progression"]["balances"] = {"toy_parts": 9999}
	assert_dict(HllGrowthFront.from_state(state, _memory, _habits)).not_contains_keys(
		["progression"]
	)


func test_the_saved_game_carries_the_three_sections() -> void:
	_front.report_night(_state, &"won", [ANA])
	_front.note_battle_end({"outcome": &"won"}, &"sock_monster", _state)
	var path := "user://test_growth_save.json"
	var err := HllSave.save_game(
		_state,
		_memory,
		_habits,
		path,
		null,
		null,
		null,
		_front.progress,
		_front.legacy,
		_front.book
	)
	assert_int(err).is_equal(OK)
	var saved := HllSave.load_game(path)
	HllSave.delete(path)
	var front := _new_front(saved)
	assert_int(front.progress.balance(&"toy_parts")).is_equal(3)
	assert_bool(front.progress.has_claimed("g1_d0_night_battle_a1")).is_true()
	assert_dict(front.book.records).contains_keys([&"foe_sock_monster"])
	assert_bool(front.legacy.stages.has(ANA)).is_true()
	# The paid night stays paid after the reload.
	assert_bool(front.report_night(_state, &"won", [ANA]).ok()).is_false()


func test_a_checkpoint_has_a_growth_section_and_an_old_one_loads_without() -> void:
	var sections := HllCheckpoint.schema()["fields"] as Dictionary
	assert_dict(sections).contains_keys(["growth"])
	assert_dict(HllCheckpoint.growth_of({})).is_equal(HllGrowthFront.empty_state())
	var held := {"growth": _front.state()}
	assert_dict(HllCheckpoint.growth_of(held)).is_equal(_front.state())


func test_the_growth_domain_declares_on_a_peer_and_checks_what_arrives() -> void:
	var net := HllNet.new()
	assert_str(HllGrowthFront.declare(net, _front.state)).is_empty()
	assert_str(HllGrowthFront._check_state(_front.state())).is_empty()
	assert_str(HllGrowthFront._check_state({"progression": {}})).is_not_empty()
	net.free()
