extends GdUnitTestSuite
## The memory box (D234): the screen that uses a keepsake and spends story tokens. Its rows come
## from the social section, each sends a request the host checks, and the host's answer is shown.

const PROGRESS_FILE := "user://test_memory_box_progress.json"
const PLAYER_FILE := "user://test_memory_box_player.json"

var fixture: HllBoxFixture
var holder: Control


func before_test() -> void:
	fixture = HllBoxFixture.make(PROGRESS_FILE, PLAYER_FILE)
	holder = auto_free(Control.new())
	add_child(holder)


func after_test() -> void:
	fixture.desk.drop_panels()
	for path in [PROGRESS_FILE, PLAYER_FILE]:
		DirAccess.remove_absolute(path)


func _box() -> HllMemoryBox:
	fixture.desk.on_panel("box", holder)
	return fixture.desk.box


func _rows_of(kind: String) -> Array[String]:
	var out: Array[String] = []
	var box := fixture.desk.box
	for row in box.rows_now():
		if String(box.request_of(String(row["id"]))["kind"]) == kind:
			out.append(String(row["id"]))
	return out


func test_the_box_opens_by_day_only_with_its_rows_and_the_token_balance() -> void:
	var box := _box()
	assert_object(box.panel).is_not_null()
	assert_str(box.panel.status()).contains(str(HllBoxFixture.TOKENS))
	assert_array(_rows_of(HllSocialHost.KIND_USE_KEEPSAKE)).is_not_empty()
	assert_array(_rows_of(HllSocialHost.KIND_SPEND_TOKEN)).is_not_empty()
	box.close()
	assert_object(box.panel).is_null()


func test_every_keepsake_and_token_row_has_an_icon() -> void:
	var box := _box()
	var rows := box.rows_now()
	assert_array(rows).is_not_empty()
	for row in rows:
		assert_object(row["icon"]).override_failure_message(String(row["text"])).is_not_null()


func test_every_row_is_a_request_the_host_accepts_the_shape_of() -> void:
	var box := _box()
	for row in box.rows_now():
		var body := box.request_of(String(row["id"]))
		body["request_id"] = 1
		assert_str(HllSocialHost._shape_problem(body)).is_empty()


func test_a_keepsake_opens_a_callback_scene_and_the_answer_is_shown() -> void:
	var box := _box()
	var row := ""
	for id in _rows_of(HllSocialHost.KIND_USE_KEEPSAKE):
		if box.request_of(id)["use"] == String(HllSocialData.USE_CALLBACK):
			row = id
			break
	assert_str(row).is_not_empty()
	var scene := String(box.request_of(row)["arg"])
	box.panel.row_button(row).pressed.emit()
	assert_str(box.panel.message()).is_not_empty()
	var unlocks := fixture.growth.life.unlocks
	assert_bool(unlocks.is_unlocked(HllKeepsakes.unlock_id(StringName(scene)))).is_true()


func test_a_spend_the_party_cannot_afford_is_shown_but_not_ready() -> void:
	fixture.growth.life.social.tokens.balance = 0
	var box := _box()
	var spends := _rows_of(HllSocialHost.KIND_SPEND_TOKEN)
	assert_array(spends).is_not_empty()
	for row in box.rows_now():
		if spends.has(String(row["id"])):
			assert_bool(bool(row["ready"])).is_false()
			assert_str(String(row["why"])).is_not_empty()


func test_phoning_a_grown_up_spends_tokens_through_the_host() -> void:
	var box := _box()
	var call := ""
	for id in _rows_of(HllSocialHost.KIND_SPEND_TOKEN):
		if box.request_of(id)["id"] == HllMemoryBox.SPEND_CALL:
			call = id
	assert_str(call).is_not_empty()
	var before := fixture.growth.life.social.tokens.balance
	box.panel.row_button(call).pressed.emit()
	assert_str(box.panel.message()).is_not_empty()
	assert_int(fixture.growth.life.social.tokens.balance).is_less(before)


func test_a_reroll_is_offered_only_while_a_scene_is_on_offer() -> void:
	var box := _box()
	for id in _rows_of(HllSocialHost.KIND_SPEND_TOKEN):
		assert_str(String(box.request_of(id)["id"])).is_not_equal(HllMemoryBox.SPEND_REROLL)
	box.offered = func() -> String: return "day_vase_wobble"
	var found := false
	for id in _rows_of(HllSocialHost.KIND_SPEND_TOKEN):
		if box.request_of(id)["id"] == HllMemoryBox.SPEND_REROLL:
			found = true
			assert_str(String(box.request_of(id)["arg"])).is_equal("day_vase_wobble")
	assert_bool(found).is_true()


func test_an_empty_or_damaged_section_gives_an_empty_box_that_says_so() -> void:
	fixture.growth.life.social = HllSocialState.new(HllSocialData.load_default())
	fixture.growth.life.social.mentors.mentors.clear()
	var box := _box()
	assert_array(box.rows_now()).is_empty()
	assert_str(box.panel.message()).is_equal(HllContent.ui_text("life.box.empty"))
	box.social_view = func() -> Dictionary: return {"broken": true}
	assert_array(box.rows_now()).is_empty()
	assert_dict(box.request_of("r0")).is_empty()


func test_the_house_has_a_memory_box_that_asks_for_the_box_panel() -> void:
	assert_bool(HllHouseLayout.interactable_position(&"memory_box").is_finite()).is_true()
	var pos := HllHouseLayout.interactable_position(&"memory_box")
	assert_str(String(HllHouseLayout.room_at(pos))).is_equal("nursery")
