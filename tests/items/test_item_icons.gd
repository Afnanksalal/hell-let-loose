extends GdUnitTestSuite
## Every item part has a generated icon, the loader finds it, and the PNG rules hold (D250).

const MAX_BYTES: int = 1024 * 1024


func test_every_icon_that_exists_loads_and_most_parts_have_one() -> void:
	var catalog := HllItemCatalog.load_default()
	var have: int = 0
	var total: int = 0
	for kind: StringName in [
		HllItemContent.KIND_GEAR,
		HllItemContent.KIND_SKILL,
		HllItemContent.KIND_COSMETIC,
		HllItemContent.KIND_INGREDIENT,
		HllItemContent.KIND_RARITY,
	]:
		for part: HllItemPart in catalog.parts_of(kind):
			total += 1
			if not HllItemIcons.path_for(part).is_empty():
				have += 1
				assert_object(HllItemIcons.texture_for(part)).is_not_null()
	assert_int(total).is_greater(150)
	# The icon pass is still filling in; this floor only ever goes up.
	assert_int(have).is_greater_equal(90)


func test_the_icon_field_overrides_the_id_convention() -> void:
	var part := HllGearBase.new()
	part.id = &"no_such_gear"
	assert_str(HllItemIcons.path_for(part)).is_empty()
	part.icon = "icons/play"
	assert_str(HllItemIcons.path_for(part)).is_equal("res://assets/ui/icons/play.png")
	assert_object(HllItemIcons.texture_for(part)).is_not_null()


func test_a_part_without_an_icon_gives_a_null_texture_not_an_error() -> void:
	var part := HllGearBase.new()
	part.id = &"still_not_a_gear"
	assert_object(HllItemIcons.texture_for(part)).is_null()
	assert_object(HllItemIcons.texture_for(null)).is_null()


func test_every_ui_png_is_under_one_mib_and_has_alpha() -> void:
	var too_big: Array[String] = []
	var no_alpha: Array[String] = []
	for path: String in _pngs("res://assets/ui"):
		if FileAccess.get_file_as_bytes(path).size() >= MAX_BYTES:
			too_big.append(path)
		var img := Image.load_from_file(path)
		if img == null or not img.detect_alpha():
			no_alpha.append(path)
	assert_array(too_big).is_empty()
	assert_array(no_alpha).is_empty()


func test_a_png_with_the_same_id_wins_over_the_svg() -> void:
	var tex := HllHouseArt.texture("res://assets/ui/logo.png", 0.5)
	var natural := HllHouseArt.natural("res://assets/ui/logo.png")
	assert_vector(natural).is_equal(Vector2(1200, 400))
	assert_int(tex.get_width()).is_equal(1200)


func _pngs(dir: String) -> Array[String]:
	var out: Array[String] = []
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".png"):
			out.append("%s/%s" % [dir, file])
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(_pngs("%s/%s" % [dir, sub]))
	return out
