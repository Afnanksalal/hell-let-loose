extends GdUnitTestSuite
## A host and a client as two separate Godot processes on the loopback address. The
## processes run tests/net/two_process_peer.gd and print N2P lines to their own log files.
## This suite starts both, waits for them to finish and checks what each one saw.

const TIMEOUT_SEC: float = 150.0


func _run_pair(port: int) -> Dictionary:
	var project := ProjectSettings.globalize_path("res://")
	var dir := ProjectSettings.globalize_path("user://two_process_%d" % port)
	DirAccess.make_dir_recursive_absolute(dir)
	var logs := {"host": dir.path_join("host.log"), "client": dir.path_join("client.log")}
	var pids: Dictionary = {}
	for role: String in ["host", "client"]:
		var args := PackedStringArray(
			[
				"--headless",
				"--path",
				project,
				"--log-file",
				String(logs[role]),
				"-s",
				"res://tests/net/two_process_peer.gd",
				"--",
				"--role=%s" % role,
				"--port=%d" % port,
			]
		)
		pids[role] = OS.create_process(OS.get_executable_path(), args)
		assert_int(int(pids[role])).is_greater(0)
		if role == "host":
			await get_tree().create_timer(1.5).timeout
	var deadline := Time.get_ticks_msec() + int(TIMEOUT_SEC * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if not OS.is_process_running(pids["host"]) and not OS.is_process_running(pids["client"]):
			break
		await get_tree().create_timer(0.5).timeout
	var out: Dictionary = {"timed_out": false}
	for role: String in ["host", "client"]:
		if OS.is_process_running(pids[role]):
			out["timed_out"] = true
			OS.kill(pids[role])
		out[role] = _lines(String(logs[role]))
	DirAccess.remove_absolute(String(logs["host"]))
	DirAccess.remove_absolute(String(logs["client"]))
	DirAccess.remove_absolute(dir)
	return out


func _lines(path: String) -> Array[String]:
	var found: Array[String] = []
	for line in FileAccess.get_file_as_string(path).split("\n"):
		var text := line.strip_edges()
		if text.begins_with("N2P"):
			found.append(text)
	return found


func _find(lines: Array[String], prefix: String) -> String:
	for line in lines:
		if line.begins_with(prefix):
			return line
	return ""


func _last(lines: Array[String], prefix: String) -> String:
	var hit := ""
	for line in lines:
		if line.begins_with(prefix):
			hit = line
	return hit


func test_two_processes_play_a_battle_refuse_a_forged_log_and_survive_a_reconnect() -> void:
	var result := await _run_pair(24900 + randi() % 400)
	var host: Array[String] = result["host"]
	var client: Array[String] = result["client"]
	assert_bool(result["timed_out"]).override_failure_message("a process did not finish").is_false()
	for line in host + client:
		assert_bool(line.contains("FAIL")).override_failure_message(line).is_false()
	assert_str(_find(host, "N2P host done")).is_not_empty()
	assert_str(_find(client, "N2P client done")).is_not_empty()
	# The forged log was refused by the host and the honest one was accepted, once.
	assert_str(_find(client, "N2P client forged_refused")).contains(
		"accuracy does not match the hit log"
	)
	assert_str(_find(host, "N2P host round2")).contains("accepted=2")
	assert_str(_find(host, "N2P host done")).contains("accepted=2")
	# The same player came back after the connection dropped.
	assert_str(_find(host, "N2P host reconnected")).contains("same=true")
	assert_str(_find(client, "N2P client reconnected")).contains("same=true")
	# Both sides ended with the same replicated state, before and after the reconnect.
	var host_first := _find(host, "N2P host digests").trim_prefix("N2P host digests ")
	var client_first := _find(client, "N2P client digests").trim_prefix("N2P client digests ")
	assert_str(client_first.get_slice(" ", 0)).is_equal(host_first.get_slice(" ", 0))
	var host_last := _last(host, "N2P host digests").trim_prefix("N2P host digests ")
	var client_last := _last(client, "N2P client digests").trim_prefix("N2P client digests ")
	assert_str(client_last).is_equal(host_last)
	assert_str(host_last).is_not_equal(host_first)
