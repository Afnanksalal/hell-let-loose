extends GdUnitTestSuite
## The layered night stages (D243): every boss and every shared stage has a back plate, a floor
## layer and two or three animatable set pieces, and a PNG is preferred over an SVG (D240).

const BOSSES: Array[StringName] = [
	&"mismatched_sock_monster",
	&"dust_bunny_queen",
	&"vacuum_wraith",
	&"bathtime_kraken",
	&"broccoli_lich",
	&"lullaby_banshee",
	&"mirror_baby",
	&"dentist_phantom",
]
const SHARED: Array[StringName] = [&"battle_nursery", &"battle_hallway", &"battle_closet"]
const StageProbe := preload("res://tests/battle/stage_probe.gd")


func test_every_stage_is_sound() -> void:
	for id: StringName in BOSSES + SHARED:
		assert_array(HllStageArt.problems(id)).is_empty()


func test_a_boss_fights_on_its_own_stage_and_a_minion_on_a_shared_one() -> void:
	for id: StringName in BOSSES:
		assert_str(String(HllBattleArt.stage_id(id))).is_equal(String(id))
	assert_str(String(HllBattleArt.stage_id(&"sock_monster"))).is_equal("battle_nursery")
	assert_str(String(HllBattleArt.stage_id(&"nobody"))).is_equal("battle_nursery")


func test_a_stage_draws_every_layer_at_any_time() -> void:
	for id: StringName in BOSSES + SHARED + [&"no_such_stage"]:
		var probe := StageProbe.new()
		probe.stage_id = id
		probe.time = 1.7
		add_child(probe)
		await await_idle_frame()
		assert_bool(probe.painted).is_true()
		assert_bool(probe.drew).is_equal(id != &"no_such_stage")
		probe.queue_free()


func test_a_png_wins_over_an_svg_of_the_same_id() -> void:
	var path := "res://assets/environments/house/sofa.svg"
	assert_str(HllHouseArt.png_for(path)).is_equal("res://assets/environments/house/sofa.png")
	assert_bool(HllHouseArt.has_art(path)).is_true()
	assert_str(HllHouseArt.png_for("res://assets/ui/arrow_right.svg")).is_empty()
	assert_vector(HllHouseArt.natural(path)).is_not_equal(Vector2.ZERO)


func test_every_room_has_a_day_and_a_night_back_plate() -> void:
	for room in ["nursery", "hallway", "kitchen", "closet", "bathroom", "bedroom"]:
		for tag in ["day", "night"]:
			assert_bool(HllHouseArt.has_art("res://assets/environments/room_%s_%s.svg" % [room, tag])).is_true()
