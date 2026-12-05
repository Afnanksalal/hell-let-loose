extends GdUnitTestSuite
## Two lobby scenes in one process: host, join, ready, start.

const LOBBY := preload("res://game/scenes/lobby/lobby.tscn")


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
