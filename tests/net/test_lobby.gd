extends GdUnitTestSuite
## Two lobby scenes in one process: host, join, ready, start.

const LOBBY := preload("res://game/scenes/lobby/lobby.tscn")

var _files: Array[String] = []


func _wait(condition: Callable, timeout: float = 4.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


func after_test() -> void:
	for path: String in _files:
		HllSaveStore.delete(path)
	_files.clear()


func _side(side_name: String) -> HllLobby:
	var side := Node.new()
	side.name = side_name
	var lobby: HllLobby = LOBBY.instantiate()
	lobby.use_autoloads = false
	lobby.player_path = "user://test_lobby_%s_player.json" % side_name
	lobby.checkpoint_path = "user://test_lobby_%s_checkpoint.json" % side_name
	_files.append(lobby.player_path)
	_files.append(lobby.checkpoint_path)
	side.add_child(lobby)
	add_child(side)
	get_tree().set_multiplayer(SceneMultiplayer.new(), side.get_path())
	return lobby


func test_two_lobbies_host_join_ready_start() -> void:
	var host_lobby := _side("HostSide")
	var client_lobby := _side("ClientSide")
	host_lobby.net.bind_address = "127.0.0.1"
	var port: int = 26000 + randi() % 3000
	host_lobby._port_edit.text = str(port)
	client_lobby._port_edit.text = str(port)
	host_lobby._name_edit.text = "Mama"
	client_lobby._name_edit.text = "Junior"
	host_lobby._on_host_pressed()
	client_lobby._on_join_pressed()
	var synced := func() -> bool:
		return client_lobby._tiles.size() == 2 and host_lobby._tiles.size() == 2
	assert_bool(await _wait(synced)).is_true()
	assert_bool(host_lobby._start_button.disabled).is_true()
	var started: Array = []
	client_lobby.game_started.connect(func() -> void: started.append(true))
	client_lobby._ready_button.button_pressed = true
	assert_bool(await _wait(func() -> bool: return not host_lobby._start_button.disabled)).is_true()
	host_lobby._on_start_pressed()
	assert_bool(await _wait(func() -> bool: return started.size() == 1)).is_true()
	assert_int(client_lobby.session.phase).is_equal(Phase.Id.DAY)
	host_lobby.net.leave()
	client_lobby.net.leave()


func _connect_pair() -> Array[HllLobby]:
	var host_lobby := _side("HostSide")
	var client_lobby := _side("ClientSide")
	host_lobby.net.bind_address = "127.0.0.1"
	var port: int = 26000 + randi() % 3000
	host_lobby._port_edit.text = str(port)
	client_lobby._port_edit.text = str(port)
	return [host_lobby, client_lobby]


func test_the_players_own_file_fills_the_lobby_and_is_sent_as_name_and_looks_only() -> void:
	var path := "user://test_lobby_ClientSide_player.json"
	var saved := HllPlayerData.new()
	saved.display_name = "Junior"
	saved.look = HllLook.default_look().with_color(&"clothing", 6).with_color(&"skin", 2)
	saved.unlock(&"gold_binky")
	assert_int(saved.save(path)).is_equal(OK)
	_files.append(path)
	var pair := _connect_pair()
	var host_lobby: HllLobby = pair[0]
	var client_lobby: HllLobby = pair[1]
	assert_str(client_lobby._name_edit.text).is_equal("Junior")
	host_lobby._name_edit.text = "Mama"
	host_lobby._on_host_pressed()
	client_lobby._on_join_pressed()
	assert_bool(await _wait(func() -> bool: return host_lobby.net.peers.size() == 2)).is_true()
	var entry: Dictionary = {}
	for id: int in host_lobby.net.peers:
		if id != HllNet.HOST_ID:
			entry = host_lobby.net.peers[id]
	assert_str(entry["name"]).is_equal("Junior")
	var presented := HllLook.parse(entry["look"]).look
	assert_int(presented.colors[&"clothing"]).is_equal(6)
	assert_int(presented.colors[&"skin"]).is_equal(2)
	# Unlocks are personal: nothing about them reaches the host.
	assert_bool(entry.has("unlocked")).is_false()
	assert_bool(var_to_str(host_lobby.net.peers).contains("gold_binky")).is_false()
	var reread := HllPlayerData.load_or_default("user://test_lobby_HostSide_player.json")
	assert_str(reread.display_name).is_equal("Mama")
	assert_int(client_lobby.profile_save_error).is_equal(OK)
	host_lobby.net.leave()
	client_lobby.net.leave()


func test_start_is_refused_with_a_reason_until_everyone_is_ready() -> void:
	var pair := _connect_pair()
	var host_lobby: HllLobby = pair[0]
	var client_lobby: HllLobby = pair[1]
	host_lobby._on_host_pressed()
	client_lobby._on_join_pressed()
	assert_bool(await _wait(func() -> bool: return host_lobby.net.peers.size() == 2)).is_true()
	host_lobby._on_start_pressed()
	assert_str(host_lobby._status.text).is_equal("Everyone must be ready.")
	assert_bool(host_lobby.session.running).is_false()
	client_lobby.net.set_ready(true)
	assert_bool(await _wait(func() -> bool: return host_lobby.net.can_begin().is_empty())).is_true()
	host_lobby._on_start_pressed()
	assert_bool(host_lobby.session.running).is_true()
	host_lobby._on_start_pressed()
	assert_str(host_lobby._status.text).is_equal("The game has already started.")
	host_lobby.net.leave()
	client_lobby.net.leave()


func test_a_refused_join_is_shown_to_the_player() -> void:
	var pair := _connect_pair()
	var host_lobby: HllLobby = pair[0]
	var client_lobby: HllLobby = pair[1]
	host_lobby._on_host_pressed()
	client_lobby.net.protocol_version = 99
	client_lobby._on_join_pressed()
	(
		assert_bool(
			await _wait(
				func() -> bool: return client_lobby._status.text.contains("different version")
			)
		)
		. is_true()
	)
	(
		assert_bool(
			await _wait(func() -> bool: return client_lobby.net.mode == HllNet.Mode.OFFLINE)
		)
		. is_true()
	)
	host_lobby.net.leave()


func test_a_saved_game_can_be_resumed_from_the_lobby_after_the_host_is_lost() -> void:
	var pair := _connect_pair()
	var host_lobby: HllLobby = pair[0]
	var client_lobby: HllLobby = pair[1]
	host_lobby.net.state.set_q(&"cookies", 7)
	host_lobby._on_host_pressed()
	client_lobby._on_join_pressed()
	assert_bool(await _wait(func() -> bool: return host_lobby.net.peers.size() == 2)).is_true()
	client_lobby.net.set_ready(true)
	assert_bool(await _wait(func() -> bool: return host_lobby.net.can_begin().is_empty())).is_true()
	host_lobby._on_start_pressed()
	assert_bool(await _wait(func() -> bool: return client_lobby.session.running)).is_true()
	(
		assert_bool(
			await _wait(func() -> bool: return client_lobby.net.state.get_q(&"cookies") == 7)
		)
		. is_true()
	)
	assert_bool(client_lobby._resume_button.visible).is_false()
	host_lobby.net.leave()
	(
		assert_bool(
			await _wait(func() -> bool: return client_lobby._status.text.contains("RESUME"), 8.0)
		)
		. is_true()
	)
	assert_bool(client_lobby._resume_button.visible).is_true()
	var resumed: Array[Dictionary] = []
	client_lobby.resumed.connect(func(data: Dictionary) -> void: resumed.append(data))
	client_lobby._on_resume_pressed()
	assert_array(resumed).has_size(1)
	assert_int(client_lobby.net.mode).is_equal(HllNet.Mode.HOST)
	assert_int(client_lobby.net.state.get_q(&"cookies")).is_equal(7)
	assert_bool(client_lobby.session.running).is_true()
	assert_bool(client_lobby.net.allow_late_join).is_true()
	client_lobby.net.leave()


func test_resume_with_a_damaged_checkpoint_says_so_and_does_not_host() -> void:
	var pair := _connect_pair()
	var lobby: HllLobby = pair[1]
	var file := FileAccess.open(lobby.checkpoint_path, FileAccess.WRITE)
	file.store_string("not a checkpoint")
	file.close()
	lobby._on_resume_pressed()
	assert_str(lobby._status.text).starts_with("The saved game cannot be used")
	assert_int(lobby.net.mode).is_equal(HllNet.Mode.OFFLINE)
