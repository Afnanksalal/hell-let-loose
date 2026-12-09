extends GdUnitTestSuite
## The battle beatmap loads, validates and follows the tempo of its track.

const PATH := "res://assets/audio/beatmap_battle_01.json"


func test_beatmap_loads_and_validates() -> void:
	var map := HllBeatmap.load_from(PATH)
	assert_object(map).is_not_null()
	assert_array(Array(map.validate())).is_empty()
	assert_float(map.bpm).is_equal(HllMusicLibrary.bpm(&"battle_01"))
	assert_int(map.beats_per_bar).is_equal(4)
	assert_float(map.offset_sec).is_equal(0.0)
	assert_float(map.length_beats).is_equal(128.0)


func test_charts_get_denser_with_difficulty() -> void:
	var map := HllBeatmap.load_from(PATH)
	var easy := map.get_chart(&"easy").size()
	var normal := map.get_chart(&"normal").size()
	var hard := map.get_chart(&"hard").size()
	assert_int(easy).is_greater(20)
	assert_int(normal).is_greater(easy)
	assert_int(hard).is_greater(normal)


func test_every_lane_is_used() -> void:
	var map := HllBeatmap.load_from(PATH)
	var lanes := {}
	for note: Dictionary in map.get_chart(&"normal"):
		lanes[int(note["lane"])] = true
	assert_int(lanes.size()).is_equal(4)


func test_validate_reports_bad_data() -> void:
	var bad := (
		HllBeatmap
		. from_dict(
			{
				"bpm": 120,
				"length_beats": 8,
				"charts":
				{
					"easy": [{"beat": 1.0, "lane": 7}],
					"normal": [{"beat": 2.0, "lane": 0}, {"beat": 2.0, "lane": 0}],
					"hard": [{"beat": 20.0, "lane": 1}],
				},
			}
		)
	)
	var errors := bad.validate()
	assert_int(errors.size()).is_equal(3)


func test_missing_file_returns_null() -> void:
	assert_object(HllBeatmap.load_from("res://assets/audio/nope.json")).is_null()


func test_beat_time_conversion() -> void:
	var map := HllBeatmap.load_from(PATH)
	assert_float(map.beat_to_sec(4.0)).is_equal_approx(4.0 * 60.0 / map.bpm, 0.0001)
	assert_float(map.sec_to_beat(4.0 * 60.0 / map.bpm)).is_equal_approx(4.0, 0.0001)
