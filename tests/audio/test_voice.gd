extends GdUnitTestSuite
## The voice manifest, its recordings and the HllVoice player: every voiced line names real
## content, every file decodes, viseme lists are valid, and speaking ducks the music.

const LOCALE := "res://game/data/locale/en.json"

var _strings: Dictionary = {}


func before() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LOCALE))
	_strings = (parsed as Dictionary)["strings"]


func _manifest() -> Dictionary:
	return HllVoice.manifest()


func test_manifest_is_valid() -> void:
	var m := _manifest()
	assert_int(int(m.get("version", 0))).is_equal(1)
	assert_float(float(m["lufs"])).is_equal(-16.0)
	var cast: Dictionary = m["cast"]
	for who: String in [
		"narrator", "mum", "dad", "neighbour_a", "neighbour_b", "elder_gran", "elder_gramps"
	]:
		assert_bool(cast.has(who)).override_failure_message(who).is_true()
	var lines: Dictionary = m["lines"]
	assert_int(lines.size()).is_greater(700)
	for line_id: String in lines:
		var line: Dictionary = lines[line_id]
		assert_bool(cast.has(String(line["speaker"]))).override_failure_message(line_id).is_true()
		var voiced := 0
		for seg: Dictionary in line["segments"]:
			assert_str(String(seg["key"])).is_equal(HllVoice.normalize(String(seg["text"])))
			if seg.has("clip"):
				voiced += 1
		assert_int(voiced).override_failure_message(line_id).is_greater(0)


func test_every_voiced_line_id_exists() -> void:
	var lines: Dictionary = _manifest()["lines"]
	for line_id: String in lines:
		var key := line_id.get_slice("@", 0)
		if key.begins_with("household.seen_"):
			var n := int(key.get_slice("_", 1))
			assert_int(n).is_less(HllHousehold.SEEN_LINES.size())
			assert_str(HllVoice.normalize(HllHousehold.SEEN_LINES[n])).is_equal(
				String(lines[line_id]["segments"][0]["key"])
			)
			continue
		assert_bool(_strings.has(key)).override_failure_message(line_id).is_true()


func test_every_clip_file_decodes() -> void:
	var count := 0
	for clip in _all_clips():
		var path := HllVoice.clip_path(clip)
		var stream := load(path) as AudioStreamOggVorbis
		assert_object(stream).override_failure_message(path).is_not_null()
		assert_float(stream.get_length()).override_failure_message(path).is_between(0.2, 30.0)
		count += 1
	assert_int(count).is_greater(1000)


func test_viseme_lists_are_valid() -> void:
	var mouths: Array = _manifest()["mouths"]
	for clip in _all_clips():
		var frames := HllVoice.visemes_for(clip)
		assert_int(frames.size()).override_failure_message(clip).is_greater(1)
		var last := -1.0
		for frame: Array in frames:
			assert_int(frame.size()).is_equal(2)
			assert_bool(float(frame[0]) > last).override_failure_message(clip).is_true()
			assert_bool(mouths.has(String(frame[1]))).override_failure_message(clip).is_true()
			last = float(frame[0])
		assert_float(float(frames[0][0])).is_equal(0.0)
		assert_str(String(frames[-1][1])).is_equal("closed")


func test_every_baby_has_every_emotion() -> void:
	var babble: Dictionary = _manifest()["babble"]
	for baby in HllVoice.BABY_VOICES:
		for emotion in HllVoice.BABBLE_EMOTIONS:
			var takes: Array = babble[String(baby)][String(emotion)]
			(
				assert_int(takes.size())
				. override_failure_message("%s %s" % [baby, emotion])
				. is_greater_equal(3)
			)


func test_every_cast_member_has_every_bark() -> void:
	var barks: Dictionary = _manifest()["barks"]
	for who: String in _manifest()["cast"]:
		if who.begins_with("baby_"):
			continue
		for situation in ["reaction", "greeting", "alarm", "laugh"]:
			(
				assert_int((barks[who][situation] as Array).size())
				. override_failure_message(who)
				. is_greater_equal(2)
			)


func test_fixed_storylet_text_finds_its_recording() -> void:
	var text := String(_strings["storylet.ep1_dawn_caught.text"])
	var clips := HllVoice.clips_for_text(text, &"narrator")
	assert_int(clips.size()).is_equal(1)
	assert_str(String(clips[0]["speaker"])).is_equal("narrator")


func test_templated_line_voices_its_fixed_sentences() -> void:
	var text := "Look at you with the teddy! You have the face of a tiny judge."
	var mum := HllVoice.clips_for_text(text, &"parents", &"mum")
	assert_int(mum.size()).is_equal(1)
	assert_str(String(mum[0]["speaker"])).is_equal("mum")
	var dad := HllVoice.clips_for_text(text, &"parents", &"dad")
	assert_str(String(dad[0]["speaker"])).is_equal("dad")


func test_unrecorded_text_gets_no_speech() -> void:
	(
		assert_array(HllVoice.clips_for_text("Zorblax flimflams the quantum teapot.", &"narrator"))
		. is_empty()
	)


func test_boss_ids_map_to_their_voice() -> void:
	assert_str(String(HllVoice.group_of(&"boss_bathtime_kraken"))).is_equal("boss_bathtime_kraken")
	assert_str(String(HllVoice.group_of(&"boss_spare_parts"))).is_equal("bosses")
	assert_str(String(HllVoice.group_of(&"parents"))).is_equal("parents")


func test_speaking_ducks_music_and_emits_visemes() -> void:
	var voice := HllVoice.get_voice()
	assert_object(voice).is_not_null()
	var audio := get_tree().root.get_node("Audio") as HllAudio
	voice.active = true
	var seen: Array = []
	var on_start := func(_who: StringName, _clip: String, visemes: Array) -> void:
		seen.append(visemes)
	voice.line_started.connect(on_start)
	assert_bool(voice.speak_line("storylet.ep1_dawn_caught.text")).is_true()
	assert_bool(voice.is_speaking()).is_true()
	await get_tree().create_timer(0.4).timeout
	assert_float(HllAudio.music_duck_db).is_less(-8.0)
	assert_int(seen.size()).is_equal(1)
	assert_int((seen[0] as Array).size()).is_greater(1)
	voice.stop()
	await get_tree().create_timer(0.8).timeout
	assert_float(HllAudio.music_duck_db).is_greater(-0.5)
	assert_bool(voice.is_speaking()).is_false()
	voice.line_started.disconnect(on_start)
	voice.active = DisplayServer.get_name() != "headless"
	assert_object(audio).is_not_null()


func test_voice_volume_reaches_the_voice_bus() -> void:
	var before := HllSettings.voice_volume
	HllSettings.voice_volume = 0.0
	HllSettings.apply()
	var bus := AudioServer.get_bus_index(HllVoice.BUS_VOICE)
	assert_int(bus).is_not_equal(-1)
	assert_float(AudioServer.get_bus_volume_db(bus)).is_equal(HllSettings.SILENT_DB)
	HllSettings.voice_volume = before
	HllSettings.apply()


func _all_clips() -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	var m := _manifest()
	for line: Dictionary in (m["lines"] as Dictionary).values():
		for seg: Dictionary in line["segments"]:
			if seg.has("clip") and not seen.has(seg["clip"]):
				seen[seg["clip"]] = true
				out.append(String(seg["clip"]))
	for table: String in ["barks", "babble"]:
		for who: Dictionary in (m[table] as Dictionary).values():
			for takes: Array in who.values():
				for clip: String in takes:
					out.append(clip)
	return out
