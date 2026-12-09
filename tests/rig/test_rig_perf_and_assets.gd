extends GdUnitTestSuite
## 100 rigs animate inside a frame budget, every PNG under assets/ is under 1 MiB, and
## every shipped rig passes the validator (the smoke test runs the same check).

## 100 rigs must advance in well under one 60 fps frame on a CI runner: the median frame
## within BUDGET_MS (half a frame), the mean within a whole frame.
const BUDGET_MS: float = 8.0
const FRAME_MS: float = 16.7
const RIGS: int = 100
const FRAMES: int = 120
const ASSETS: String = "res://assets"
const BROKEN_ROOT: String = "user://rig_broken_chars"


func test_100_rigs_animate_under_the_frame_budget() -> void:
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
	var started := Time.get_ticks_usec()
	var times: Array[int] = []
	for f in FRAMES:
		var t0 := Time.get_ticks_usec()
		for rig in rigs:
			# One anim frame per step: every rig re-poses on every step (the worst case;
			# at 60 fps a 12 fps rig re-poses on one frame in five).
			rig.advance(1.0 / 12.0)
		times.append(Time.get_ticks_usec() - t0)
	var mean_ms := float(Time.get_ticks_usec() - started) / 1000.0 / FRAMES
	times.sort()
	var median_ms := times[FRAMES >> 1] / 1000.0
	print("rig perf: %d rigs, mean %.3f ms, median %.3f ms, worst %.3f ms per frame" % [
		RIGS, mean_ms, median_ms, times[FRAMES - 1] / 1000.0
	])
	# The median ignores one-off stalls of a shared CI machine (a GC pause, another job).
	assert_float(median_ms).is_less(BUDGET_MS)
	assert_float(mean_ms).is_less(FRAME_MS)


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
	assert_array(HllRigLibrary.shipped_problems(HllRigFixture.CHARS, HllRigFixture.PARTS)).is_empty()


func test_a_broken_shipped_rig_fails_the_check_and_is_not_used() -> void:
	var dir := BROKEN_ROOT.path_join("bad_dog")
	DirAccess.make_dir_recursive_absolute(dir)
	var raw := {
		"version": 1, "id": "bad_dog", "strict": true,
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
	assert_str(HllGameChecks.rig_problem(BROKEN_ROOT, BROKEN_ROOT.path_join("none"))).contains("bad_dog")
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
