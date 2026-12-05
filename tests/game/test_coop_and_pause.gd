extends GdUnitTestSuite
## Co-op rules on the host (cheer helpers, suspicion decay, saves) and the pause menu.

const MAIN := preload("res://game/scenes/main.tscn")
const TEST_SAVE := "user://test_coop_save.json"


func _game() -> HllGame:
	var game: HllGame = auto_free(MAIN.instantiate())
	game.instant = true
	add_child(game)
	return game


func _until(condition: Callable, seconds: float = 20.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return false


func after_test() -> void:
	Net.leave()
	get_tree().paused = false
	HllAudio.music_duck_db = 0.0
	HllSave.delete(TEST_SAVE)


# --- cheer helper ---------------------------------------------------------------


func test_cheer_buffs_front_line_only_and_scales_with_perfects() -> void:
	var scores := {1: 0.5, 2: 0.9, 9: 0.7}
	var bonus := HllLoopRules.apply_cheer(scores, {9: 0.5}, [9])
	assert_float(bonus).is_equal_approx(HllLoopRules.CHEER_PER_HELPER * 0.5, 0.0001)
	assert_float(scores[1]).is_equal_approx(0.5 + bonus, 0.0001)
	assert_float(scores[2]).is_equal_approx(0.9 + bonus, 0.0001)
	assert_float(scores[9]).is_equal(0.7)


func test_cheer_is_capped_and_never_pushes_a_score_past_one() -> void:
	var helpers := [7, 8, 9, 10]
	var perfect := {7: 1.0, 8: 1.0, 9: 1.0, 10: 1.0}
	assert_float(HllLoopRules.cheer_bonus(perfect, helpers)).is_equal(HllLoopRules.CHEER_CAP)
	var scores := {1: 0.98}
	HllLoopRules.apply_cheer(scores, perfect, helpers)
	assert_float(scores[1]).is_equal(1.0)


func test_no_perfect_notes_means_no_cheer() -> void:
	var scores := {1: 0.5}
	assert_float(HllLoopRules.apply_cheer(scores, {9: 0.0}, [9])).is_equal(0.0)
	assert_float(scores[1]).is_equal(0.5)


func test_fourth_peer_is_a_helper_and_party_stays_at_three() -> void:
	var peers := {}
	for id in [1, 5, 6, 7, 8]:
		peers[id] = {"name": "P%d" % id, "color": 0}
	assert_int(HllLoopRules.party_coop(peers)["party"].size()).is_equal(3)
	assert_array(HllLoopRules.helper_ids(peers)).is_equal([7, 8])


# --- host-side suspicion decay --------------------------------------------------


func test_host_applies_a_client_suspicion_decay() -> void:
	var game := _game()
	assert_int(Net.host(24500 + randi() % 90)).is_equal(OK)
	game.campaign.set_q(&"suspicion", 30.0)
	var payload := {"amount": 1.0}
	assert_bool(game._on_decay_request(2, payload)).is_true()
	var left: float = game.campaign.get_q(&"suspicion", 0.0)
	assert_float(left).is_less(30.0)
	assert_float(left).is_greater(28.0)


func test_host_limits_an_inflated_decay_and_never_goes_below_zero() -> void:
	var game := _game()
	assert_int(Net.host(24600 + randi() % 90)).is_equal(OK)
	game.campaign.set_q(&"suspicion", 5.0)
	game._on_decay_request(2, {"amount": 1000.0})
	assert_float(game.campaign.get_q(&"suspicion", 0.0)).is_greater_equal(0.0)
	var cap := HllHouseholdRules.DECAY_PER_SECOND * 1.1 * 1.25
	assert_float(HllLoopRules.clean_decay(1000.0, 1.0)).is_equal_approx(cap, 0.0001)
	assert_float(HllLoopRules.clean_decay(1000.0, 600.0)).is_equal(HllLoopRules.MAX_DECAY_STEP)
	assert_float(HllLoopRules.clean_decay("lots", 1.0)).is_equal(0.0)
	assert_float(HllLoopRules.clean_decay(-4.0, 1.0)).is_equal(0.0)
	assert_float(HllLoopRules.clean_decay(NAN, 1.0)).is_equal(0.0)


func test_a_client_cannot_decay_suspicion_on_another_client() -> void:
	var game := _game()
	game.campaign.set_q(&"suspicion", 30.0)
	assert_bool(game._on_decay_request(2, {"amount": 1.0})).is_false()  # not the host
	assert_float(game.campaign.get_q(&"suspicion", 0.0)).is_equal(30.0)


# --- co-op save -----------------------------------------------------------------


func test_host_saves_the_coop_game_each_morning_for_the_next_day() -> void:
	var game := _game()
	assert_int(Net.host(24700 + randi() % 90)).is_equal(OK)
	game.coop = true
	game.in_game = true
	game.coop_save_path = TEST_SAVE
	game.campaign.day_index = 2
	game.campaign.set_q(&"clue_count", 3)
	HllSave.delete(TEST_SAVE)
	game._finish_morning()
	assert_bool(HllSave.exists(TEST_SAVE)).is_true()
	var saved := HllSave.load_game(TEST_SAVE)
	assert_int((saved["campaign"] as CampaignState).day_index).is_equal(3)
	assert_int(int((saved["campaign"] as CampaignState).get_q(&"clue_count", 0))).is_equal(3)
	assert_int(game.campaign.day_index).is_equal(2)  # the live day waits for the next DAY


func test_a_coop_client_does_not_write_the_save() -> void:
	var game := _game()
	game.coop = true
	game.coop_save_path = TEST_SAVE
	game._finish_morning()
	assert_bool(HllSave.exists(TEST_SAVE)).is_false()


# --- lobby return ---------------------------------------------------------------


func test_host_loss_opens_the_lobby_with_the_message() -> void:
	var game := _game()
	game.in_game = true
	game.coop = true
	var seen: Array[String] = []
	game.lobby_opened.connect(func(message: String) -> void: seen.append(message))
	game._on_returned_to_lobby(HllSession.HOST_LOST_MESSAGE)
	assert_array(seen).is_equal([HllSession.HOST_LOST_MESSAGE])
	assert_bool(game.in_game).is_false()


# --- pause menu -----------------------------------------------------------------


func test_pause_opens_stops_the_tree_and_resumes() -> void:
	var game := _game()
	game.start_solo(false, 3)
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	var events: Array[bool] = []
	game.pause_changed.connect(func(paused: bool) -> void: events.append(paused))
	game.toggle_pause()
	assert_object(game.pause_menu).is_not_null()
	assert_bool(get_tree().paused).is_true()
	game.pause_menu.resume_button.pressed.emit()
	assert_object(game.pause_menu).is_null()
	assert_bool(get_tree().paused).is_false()
	assert_array(events).is_equal([true, false])


func test_cancel_action_toggles_the_pause_menu() -> void:
	var game := _game()
	game.start_solo(false, 3)
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	var press := InputEventAction.new()
	press.action = &"cancel"
	press.pressed = true
	game._unhandled_input(press)
	assert_object(game.pause_menu).is_not_null()
	game._unhandled_input(press)
	assert_object(game.pause_menu).is_null()


func test_coop_pause_does_not_stop_the_game() -> void:
	var game := _game()
	game.in_game = true
	game.coop = true
	game.open_pause()
	assert_bool(get_tree().paused).is_false()
	game.close_pause()


func test_back_to_title_saves_a_solo_game_and_shows_the_title() -> void:
	HllSave.delete()
	var game := _game()
	game.start_solo(false, 3)
	assert_bool(await _until(func() -> bool: return game.household != null)).is_true()
	game.open_pause()
	game.pause_menu.title_button.pressed.emit()
	assert_object(game.pause_menu).is_null()
	assert_bool(get_tree().paused).is_false()
	assert_bool(HllSave.exists()).is_true()
	assert_bool(game.in_game).is_false()
	assert_object(game.title).is_not_null()
	HllSave.delete()


# --- settings sliders -----------------------------------------------------------


func test_sliders_set_the_music_and_sfx_bus_volume() -> void:
	var game := _game()
	game.in_game = true
	game.open_pause()
	var menu := game.pause_menu
	menu.music_slider.value = 0.5
	menu.sfx_slider.value = 0.25
	var music := AudioServer.get_bus_index(HllAudio.BUS_MUSIC)
	var sfx := AudioServer.get_bus_index(HllAudio.BUS_SFX)
	assert_float(AudioServer.get_bus_volume_db(music)).is_equal_approx(linear_to_db(0.5), 0.01)
	assert_float(AudioServer.get_bus_volume_db(sfx)).is_equal_approx(linear_to_db(0.25), 0.01)
	menu.music_slider.value = 0.0
	assert_float(AudioServer.get_bus_volume_db(music)).is_equal(HllSettings.SILENT_DB)
	game.close_pause()


func test_audio_ducking_keeps_the_chosen_music_volume() -> void:
	HllSettings.music_volume = 0.5
	HllSettings.apply()
	var music := AudioServer.get_bus_index(HllAudio.BUS_MUSIC)
	var audio: HllAudio = auto_free(HllAudio.new())
	add_child(audio)
	audio.switch_day_night(true, 0.1)
	await audio._duck_tween.finished
	assert_float(AudioServer.get_bus_volume_db(music)).is_equal_approx(linear_to_db(0.5), 0.01)
	audio.duck_music(-9.0, 0.05)
	await audio._duck_tween.finished
	var ducked := linear_to_db(0.5) - 9.0
	assert_float(AudioServer.get_bus_volume_db(music)).is_equal_approx(ducked, 0.05)
	HllSettings.music_volume = HllSettings.DEFAULT_VOLUME
	HllSettings.apply()
