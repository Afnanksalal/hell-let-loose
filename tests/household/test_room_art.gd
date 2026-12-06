extends GdUnitTestSuite
## The closet, the bathroom and the bedroom have floors and props of their own (D241).

const HOUSE_ART: String = "res://assets/environments/house/%s.svg"
## The doors in the hallway's front wall (x ranges), which no prop may stand in front of.
const DOORS: Dictionary = {
	&"closet": Vector2(1080, 1200),
	&"bathroom": Vector2(1400, 1520),
	&"bedroom": Vector2(1720, 1840),
}


func test_every_side_room_has_a_known_floor() -> void:
	for room in HllRoomArt.ROOMS:
		var data := HllRoomArt.floor_of(room)
		assert_bool(HllRoomArt.PATTERNS.has(data["pattern"])).is_true()
		for key: String in ["day", "night", "line", "alt"]:
			assert_bool(data[key] is Color).is_true()
		assert_bool(HllRoomArt.rect_of(room).has_area()).is_true()


func test_the_rooms_do_not_share_a_floor_or_their_own_props() -> void:
	var patterns: Dictionary = {}
	var arts: Dictionary = {}
	for room in HllRoomArt.ROOMS:
		patterns[HllRoomArt.floor_of(room)["pattern"]] = true
		assert_int(HllRoomArt.props_in(room).size()).is_greater_equal(3)
		for row in HllRoomArt.props_in(room):
			assert_bool(arts.has(row[1]) and arts[row[1]] != room).is_false()
			arts[row[1]] = room
	assert_int(patterns.size()).is_equal(HllRoomArt.ROOMS.size())
	for art: StringName in [&"clothes_rack", &"bathtub", &"bed"]:
		assert_bool(arts.has(art)).is_true()


func test_every_prop_has_art_stands_in_its_room_and_clear_of_the_door() -> void:
	for row in HllRoomArt.PROPS:
		var room: StringName = row[0]
		assert_bool(FileAccess.file_exists(HOUSE_ART % row[1])).is_true()
		var at: Vector2 = row[2]
		assert_bool(HllRoomArt.rect_of(room).has_point(at)).is_true()
		assert_str(String(HllHouseLayout.room_at(at))).is_equal(String(room))
		var door: Vector2 = DOORS[room]
		var width := HllHouseArt.natural(HOUSE_ART % row[1]).x * float(row[3])
		var blocks := at.x + width * 0.5 > door.x and at.x - width * 0.5 < door.y
		assert_bool(blocks and at.y < HllHouseLayout.SIDE_ROOM_Y + 140.0).is_false()


func test_decor_rows_match_the_layout_format_and_the_old_placeholders_are_gone() -> void:
	var rows := HllRoomArt.decor()
	assert_int(rows.size()).is_equal(HllRoomArt.PROPS.size())
	for row in rows:
		assert_int(row.size()).is_equal(4)
	for row: Array in HllHouseLayout.DECOR:
		var at: Vector2 = row[1]
		assert_bool(at.y >= HllHouseLayout.SIDE_ROOM_Y and at.x > 960 and at.x < 1920).is_false()


func test_a_room_with_no_floor_data_is_left_alone() -> void:
	assert_dict(HllRoomArt.floor_of(&"kitchen")).is_empty()
	assert_array(HllRoomArt.props_in(&"kitchen")).is_empty()
	assert_bool(HllRoomArt.rect_of(&"kitchen").has_area()).is_false()
	var canvas := Node2D.new()
	add_child(canvas)
	HllRoomArt.draw_floor(canvas, &"kitchen", false)
	canvas.queue_free()


func test_the_view_paints_every_floor_by_day_and_at_night() -> void:
	var view := HllHouseView.new()
	add_child(view)
	for night in [false, true]:
		view.night = night
		view.queue_redraw()
		await await_idle_frame()
	view.queue_free()
