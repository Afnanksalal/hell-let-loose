extends GdUnitTestSuite
## 100 rigs animate inside a frame budget, every PNG under assets/ is under 1 MiB, and
## every shipped rig passes the validator (the smoke test runs the same check).

## Budgets for 100 rigs on a CI runner. In play (60 fps game, 12 fps rigs started at
## different times) the mean frame stays within PLAY_MS. In the worst case, every rig
## re-posing on the same frame, the median frame costs at most two 60 fps frames (one
## dropped frame). The coverage job instruments every line, so it gets COVERAGE_SLACK times
## the budget (it adds a gdunit4_coverage section to project.godot).
const PLAY_MS: float = 4.0
const SYNC_MS: float = 33.3
const COVERAGE_SLACK: float = 5.0
const RIGS: int = 100
const FRAMES: int = 120
const ASSETS: String = "res://assets"
const BROKEN_ROOT: String = "user://rig_broken_chars"


static func _slack() -> float:
	var tracked := ProjectSettings.has_setting("gdunit4_coverage/filter/include_paths")
	return COVERAGE_SLACK if tracked else 1.0


func _crowd() -> Array[HllRig]:
	var data := HllRigFixture.data()
	var anims: Array[StringName] = [&"idle", &"walk", &"attack", &"battle_idle", &"victory"]
	var rigs: Array[HllRig] = []
	var holder: Node2D = auto_free(Node2D.new())
	add_child(holder)
	for i in RIGS:
		var rig := HllRig.new(data)
		rig.auto_advance = false
		rig.play(anims[i % anims.size()])
		rig.play_face(&"face_nod" if i % 2 == 0 else &"")
		holder.add_child(rig)
		rigs.append(rig)
	return rigs


## Frame times in microseconds, sorted.
func _run(rigs: Array[HllRig], step: float) -> Array[int]:
	var times: Array[int] = []
	for f in FRAMES:
		var t0 := Time.get_ticks_usec()
		for rig in rigs:
			rig.advance(step)
		times.append(Time.get_ticks_usec() - t0)
	times.sort()
	return times


static func _mean_ms(times: Array[int]) -> float:
	var sum := 0
	for t in times:
		sum += t
	return float(sum) / 1000.0 / times.size()


func test_100_rigs_in_play_fit_the_frame_budget() -> void:
	var rigs := _crowd()
	for i in rigs.size():
		rigs[i].advance(float(i % 5) / 60.0)  # rigs started on different frames
	var times := _run(rigs, 1.0 / 60.0)
	var mean := _mean_ms(times)
	print(
		"rig perf in play: %d rigs, mean %.3f ms, worst %.3f ms" % [RIGS, mean, times[-1] / 1000.0]
	)
	assert_float(mean).is_less(PLAY_MS * _slack())


func test_100_rigs_reposing_on_one_frame_drop_at_most_one_frame() -> void:
	var times := _run(_crowd(), 1.0 / 12.0)
	var median := times[FRAMES >> 1] / 1000.0
	print(
		(
			"rig perf worst case: %d rigs, median %.3f ms, worst %.3f ms"
			% [RIGS, median, times[-1] / 1000.0]
		)
	)
	# The median ignores one-off stalls of a shared CI machine (a GC pause, another job).
	assert_float(median).is_less(SYNC_MS * _slack())


func test_every_png_under_assets_is_under_1_mib() -> void:
	var files := PackedStringArray()
	_pngs(ASSETS, files, 0)
	var too_big: Array[String] = []
	for path in files:
		var size := FileAccess.get_file_as_bytes(path).size()
		if size >= HllRigData.MAX_FILE_BYTES:
			too_big.append("%s (%d bytes)" % [path, size])
	assert_array(too_big).is_empty()


func _pngs(dir: String, out: PackedStringArray, depth: int) -> void:
	if depth > 10:
		return
	for f in DirAccess.get_files_at(dir):
		if f.get_extension().to_lower() == "png":
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_pngs(dir.path_join(d), out, depth + 1)


func test_every_shipped_rig_is_valid() -> void:
	assert_array(HllRigLibrary.shipped_problems()).is_empty()


func test_the_fixture_tree_passes_the_shipped_check() -> void:
	(
		assert_array(HllRigLibrary.shipped_problems(HllRigFixture.CHARS, HllRigFixture.PARTS))
		. is_empty()
	)


func test_a_broken_shipped_rig_fails_the_check_and_is_not_used() -> void:
	var dir := BROKEN_ROOT.path_join("bad_dog")
	DirAccess.make_dir_recursive_absolute(dir)
	var raw := {
		"version": 1,
		"id": "bad_dog",
		"strict": true,
		"bones": [{"name": "root", "parent": "", "pos": [0, 0]}],
		"parts": [{"id": "body", "bone": "spine", "file": "parts/body.png", "pivot": [0, 0]}],
		"anims": {"idle": {"fps": 12, "length": 1}},
	}
	var f := FileAccess.open(dir.path_join("rig.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(raw))
	f.close()
	var problems := HllRigLibrary.shipped_problems(BROKEN_ROOT, BROKEN_ROOT.path_join("none"))
	assert_str(" | ".join(problems)).contains("bone 'spine' is not a bone")
	HllRigLibrary.clear_cache()
	assert_object(HllRigLibrary.rig(&"bad_dog", BROKEN_ROOT)).is_null()
	# The game check names the problem too.
	assert_str(HllGameChecks.rig_problem(BROKEN_ROOT, BROKEN_ROOT.path_join("none"))).contains(
		"bad_dog"
	)
	assert_str(HllGameChecks.rig_problem()).is_empty()
	DirAccess.remove_absolute(dir.path_join("rig.json"))
	DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute(BROKEN_ROOT)
	HllRigLibrary.clear_cache()


func test_swap_sets_without_a_base_rig_fail_the_check() -> void:
	var parts := BROKEN_ROOT.path_join("parts/kid/hair")
	DirAccess.make_dir_recursive_absolute(parts)
	Image.create(2, 2, false, Image.FORMAT_RGBA8).save_png(parts.path_join("hair_x.png"))
	var problems := HllRigLibrary.shipped_problems(BROKEN_ROOT, BROKEN_ROOT.path_join("parts"))
	assert_str(" | ".join(problems)).contains("no base rig base_kid")
	DirAccess.remove_absolute(parts.path_join("hair_x.png"))
	DirAccess.remove_absolute(parts)
	DirAccess.remove_absolute(BROKEN_ROOT.path_join("parts/kid"))
	DirAccess.remove_absolute(BROKEN_ROOT.path_join("parts"))
	DirAccess.remove_absolute(BROKEN_ROOT)
