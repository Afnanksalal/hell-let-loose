extends GdUnitTestSuite
## The engine and tools/genai/rig_preview.py place bones and order layers the same way.
## tests/fixtures/rig/preview_expect.json is written by tools/genai/make_rig_fixture.py
## from the preview's own math; rerun it after changing either side.


func test_bone_transforms_and_draw_order_match_the_preview() -> void:
	var cases: Array = JSON.parse_string(FileAccess.get_file_as_string(HllRigFixture.EXPECT))
	assert_int(cases.size()).is_greater(5)
	var rig: HllRig = auto_free(HllRig.new(HllRigFixture.data()))
	rig.auto_advance = false
	add_child(rig)
	for c: Dictionary in cases:
		var anim := StringName(c["anim"])
		if anim == &"":
			rig.stop()
		else:
			rig.play(anim, true)
			rig.advance(float(c["frame"]) / float(rig.data.anims[anim].fps))
		var where := "%s frame %d" % [anim, int(c["frame"])]
		for bone: String in c["bones"]:
			var m: Array = c["bones"][bone]
			var t := rig.bone_transform(StringName(bone))
			var got := [t.x.x, t.x.y, t.y.x, t.y.y, t.origin.x, t.origin.y]
			for i in 6:
				(
					assert_float(float(got[i]))
					. override_failure_message(
						"%s bone %s value %d: %s vs %s" % [where, bone, i, got, m]
					)
					. is_equal_approx(float(m[i]), 0.01)
				)
		assert_array(Array(rig.draw_files())).override_failure_message(where).is_equal(c["files"])
