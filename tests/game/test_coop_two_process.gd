extends GdUnitTestSuite
## The real game, co-op, as two Godot processes on the loopback address. Both run the main
## scene with the autoplay driver (HllAutoplay) for one whole day: the story votes, the
## household (requests, position reports, the crib escape and the walk home), the night's
## battle on HllNetBattle from both players' hit logs, the morning and the start of day 2.
## With `--life` both also play the life systems (HllAutoplayLife): the crafting table, a
## mentor's help in the fight, the sticker stand, growing up and the generation change.
## The suite checks what each process printed. It takes a few minutes, because the battle
## is played out in real time.

const TIMEOUT_SEC: float = 420.0


func _run_pair(port: int) -> Dictionary:
	var project := ProjectSettings.globalize_path("res://")
	var dir := ProjectSettings.globalize_path("user://coop_two_process_%d" % port)
	DirAccess.make_dir_recursive_absolute(dir)
	var logs := {"host": dir.path_join("host.log"), "client": dir.path_join("client.log")}
	var pids: Dictionary = {}
	for role: String in ["host", "client"]:
		var mode := "--auto-host" if role == "host" else "--auto-join=127.0.0.1"
		var args := PackedStringArray(
			[
				"--headless",
				"--path",
				project,
				"--log-file",
				String(logs[role]),
				"--",
				mode,
				"--port=%d" % port,
				"--autoplay",
				"--life",
				"--days=2",
				"--timeout=%d" % int(TIMEOUT_SEC - 20.0),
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
		await get_tree().create_timer(1.0).timeout
	var out: Dictionary = {}
	for role: String in ["host", "client"]:
		if OS.is_process_running(pids[role]):
			OS.kill(pids[role])
		out[role] = FileAccess.get_file_as_string(String(logs[role])).split("\n")
		DirAccess.remove_absolute(String(logs[role]))
	DirAccess.remove_absolute(dir)
	for file in ["autoplay_coop_save.json", "autoplay_progress.json", "autoplay_player.json"]:
		DirAccess.remove_absolute("user://%s" % file)
	return out


func _with(lines: PackedStringArray, prefix: String) -> Array[String]:
	var found: Array[String] = []
	for line in lines:
		if line.strip_edges().begins_with(prefix):
			found.append(line.strip_edges())
	return found


## "COOP final day=1 night=lost qhash=123 q={...}" -> the qhash and the night.
func _final(lines: PackedStringArray) -> Dictionary:
	var finals := _with(lines, "COOP final")
	assert_array(finals).is_not_empty()
	var parts := finals[0].split(" ")
	var out: Dictionary = {}
	for part in parts:
		if part.contains("="):
			out[part.get_slice("=", 0)] = part.get_slice("=", 1)
	return out


## GdUnit's own limit for this test (480 s) is above the pair's TIMEOUT_SEC, so the pair's
## deadline (and its "COOP timeout" line) decides, not a cut-off of the whole suite run.
func test_a_whole_coop_day_runs_on_the_household_story_and_net_battle(
	timeout: int = 480000
) -> void:
	assert_int(timeout).is_greater(int(TIMEOUT_SEC * 1000.0))
	var run := await _run_pair(25300 + randi() % 400)
	var host: PackedStringArray = run["host"]
	var client: PackedStringArray = run["client"]
	for lines: PackedStringArray in [host, client]:
		assert_array(_with(lines, "COOP done day=2")).is_not_empty()
		assert_array(_with(lines, "SCRIPT ERROR")).is_empty()
		assert_array(_with(lines, "COOP timeout")).is_empty()
		# Both babies got out of the crib at bedtime, so the night was played.
		assert_array(_with(lines, "COOP bedtime escaped=true")).is_not_empty()
		assert_array(_with(lines, "COOP phase=NIGHT")).is_not_empty()
		assert_array(_with(lines, "COOP phase=DAWN")).is_not_empty()
	# The enemy generator chose a boss for the night, and both peers fight the same one (D202).
	var foe_host := _with(host, "COOP foe id=")
	assert_array(foe_host).is_not_empty()
	assert_bool(foe_host[0].ends_with("boss=true")).is_true()
	assert_array(_with(client, "COOP foe id=")).is_equal(foe_host)
	# Both players' hit logs reached the host's battle.
	assert_array(_with(host, "COOP act pid=1 ")).is_not_empty()
	assert_array(_with(host, "COOP act pid=2 ")).is_not_empty()
	# Host and client agree on the whole campaign at the end of the day.
	var a := _final(host)
	var b := _final(client)
	assert_str(String(a["qhash"])).is_equal(String(b["qhash"]))
	assert_array(["won", "lost"]).contains([String(a["night"])])
	# Both saw the same story.
	assert_array(_with(client, "COOP story id=")).is_equal(_with(host, "COOP story id="))
	# The night paid once, and the client sees what the host paid.
	var paid_host := _with(host, "COOP growth hash=")
	var paid_client := _with(client, "COOP growth hash=")
	assert_array(paid_host).is_not_empty()
	assert_array(paid_client).is_equal(paid_host)
	assert_bool(paid_host[0].contains("toy_parts")).is_true()
	# Life: each player crafted at the table in the house, the client's call brought the
	# mentor into the host's fight, both bought a cosmetic with their own stickers, the
	# babies grew past the baby stage, and the next generation kept only cosmetics.
	for lines: PackedStringArray in [host, client]:
		assert_array(_with(lines, "COOP craft text=You made")).is_not_empty()
		assert_array(_with(lines, "COOP sticker id=")).is_not_empty()
		assert_bool(_with(lines, "COOP sticker id=")[0].contains("is yours")).is_true()
		assert_bool(_with(lines, "COOP grew ")[0].contains("toddler")).is_true()
	assert_array(_with(client, "COOP mentor called=gran")).is_not_empty()
	assert_str(_with(host, "COOP mentor helps=")[0]).is_equal("COOP mentor helps=1")
	var handed := _with(host, "COOP generation ok=true gen=2 ")
	assert_array(handed).is_not_empty()
	var fields := _fields(handed[0])
	assert_array(String(fields["before"]).split(",")).contains(["gear", "cosmetic"])
	var after := String(fields["after"]).split(",")
	for kind in after:
		assert_str(kind).is_equal("cosmetic")
	assert_int(int(fields["heirlooms"])).is_equal(after.size())
	assert_int(int(fields["mentors"])).is_greater_equal(2)


## "COOP x a=1 b=2" -> {a: "1", b: "2"}.
func _fields(line: String) -> Dictionary:
	var out: Dictionary = {}
	for part in line.split(" "):
		if part.contains("="):
			out[part.get_slice("=", 0)] = part.get_slice("=", 1)
	return out
