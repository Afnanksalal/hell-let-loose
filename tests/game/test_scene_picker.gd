extends GdUnitTestSuite
## The "Make it Happen" scene picker (D242): the memory box lists the scenes the party has
## played and may play again, the host refuses any other scene, and the spend steers the story.

const PROGRESS_FILE := "user://test_scene_picker_progress.json"
const PLAYER_FILE := "user://test_scene_picker_player.json"

var fixture: HllBoxFixture
var holder: Control
var selector: HllStorySelector


func before_test() -> void:
	selector = HllStorySelector.from_registry(HllContent.shared())
	fixture = HllBoxFixture.make(PROGRESS_FILE, PLAYER_FILE)
	fixture.growth.life.social.tokens.balance = 6
	holder = auto_free(Control.new())
	add_child(holder)


func after_test() -> void:
	fixture.desk.drop_panels()
	for path in [PROGRESS_FILE, PLAYER_FILE]:
		DirAccess.remove_absolute(path)


## The repeatable storylets of `phase` whose conditions hold in a fresh campaign, by id.
func _repeatable(phase: Phase.Id) -> Array[HllStorylet]:
	var out: Array[HllStorylet] = []
	for storylet in selector.eligible(CampaignState.new(), phase):
		if not storylet.once:
			out.append(storylet)
	return out


func _play(storylet: HllStorylet) -> void:
	selector.fire(fixture.growth.campaign_state, storylet)


func _force_rows() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var box := fixture.desk.box
	for row in box.rows_now():
		var body := box.request_of(String(row["id"]))
		if body.get("id", "") == HllMemoryBox.SPEND_FORCE:
			var shown := row.duplicate()
			shown["body"] = body
			out.append(shown)
	return out


func test_nothing_is_offered_until_the_party_has_played_a_scene() -> void:
	assert_array(fixture.desk.picker.offers()).is_empty()
	assert_array(_force_rows()).is_empty()
	var day := _repeatable(Phase.Id.DAY)
	assert_int(day.size()).is_greater(1)
	_play(day[0])
	assert_array(fixture.desk.picker.offers()).contains_exactly([day[0].id])
	# The scene the party has not met stays hidden, though it is eligible.
	assert_bool(fixture.desk.picker.allows(day[1].id)).is_false()


func test_a_played_scene_is_a_row_with_its_text_and_a_request_the_host_takes() -> void:
	var day := _repeatable(Phase.Id.DAY)
	_play(day[0])
	fixture.desk.on_panel("box", holder)
	var rows := _force_rows()
	assert_int(rows.size()).is_equal(1)
	assert_str(String(rows[0]["body"]["arg"])).is_equal(String(day[0].id))
	assert_str(String(rows[0]["text"])).contains("play next")
	assert_bool(bool(rows[0]["ready"])).is_true()
	var body: Dictionary = rows[0]["body"]
	body["request_id"] = 1
	assert_str(HllSocialHost._shape_problem(body)).is_empty()
	var before := fixture.growth.life.social.tokens.balance
	fixture.desk.box.panel.row_button(String(fixture.desk.box.rows_now()[0]["id"])).pressed.emit()
	assert_int(fixture.growth.life.social.tokens.balance).is_less(before)
	var pending := fixture.growth.life.social.tokens.peek_directive()
	assert_str(String(pending["storylet"])).is_equal(String(day[0].id))


func test_the_host_refuses_a_scene_the_party_has_not_met() -> void:
	var day := _repeatable(Phase.Id.DAY)
	var box := fixture.desk.box
	var tokens := fixture.growth.life.social.tokens
	var before := tokens.balance
	for arg in [String(day[0].id), "no_such_scene", "Not An Id!", ""]:
		var answer := String(
			box.send.call(
				{
					"kind": HllSocialHost.KIND_SPEND_TOKEN,
					"id": "force_storylet",
					"use": "",
					"arg": arg
				}
			)
		)
		assert_str(answer).is_not_empty()
	assert_int(tokens.balance).is_equal(before)
	assert_dict(tokens.peek_directive()).is_empty()
	# A scene met later is taken, and the next day's pick is the steered one.
	_play(day[0])
	var taken := String(
		box.send.call(
			{
				"kind": HllSocialHost.KIND_SPEND_TOKEN,
				"id": "force_storylet",
				"use": "",
				"arg": String(day[0].id)
			}
		)
	)
	assert_str(taken).is_not_empty()
	assert_dict(tokens.peek_directive()).is_not_empty()


func test_a_scene_of_a_phase_a_token_cannot_steer_is_never_offered() -> void:
	var night := _repeatable(Phase.Id.NIGHT)
	assert_array(night).is_not_empty()
	_play(night[0])
	assert_bool(fixture.desk.picker.allows(night[0].id)).is_false()


func _synthetic(id: String, once: bool, conditions: Array[Dictionary] = []) -> HllStorylet:
	var storylet := HllStorylet.new()
	storylet.id = StringName(id)
	storylet.phase = Phase.Id.DAY
	storylet.once = once
	storylet.conditions = conditions
	storylet.text = "[b]Story %s[/b]\nSecond line." % id
	return storylet


func test_a_scene_that_plays_once_or_whose_conditions_stopped_holding_is_not_offered() -> void:
	var state := CampaignState.new()
	var made := HllStorySelector.new()
	var once := _synthetic("once_scene", true)
	var gated := _synthetic("gated_scene", false, [{"quality": &"gate", "op": ">=", "value": 5}])
	var plain := _synthetic("plain_scene", false)
	for storylet in [once, gated, plain]:
		made.add(storylet)
	state.set_q(&"gate", 9)
	for storylet in [once, gated, plain]:
		made.fire(state, storylet)
	var picker := HllScenePicker.new(func() -> CampaignState: return state, made)
	# The once scene has been told and will not be again; the others may be picked.
	assert_array(picker.offers()).is_equal([&"gated_scene", &"plain_scene"])
	state.set_q(&"gate", 1)
	assert_array(picker.offers()).is_equal([&"plain_scene"])
	assert_str(picker.scenes(4)[0]["text"]).is_equal("Story plain_scene")


func test_a_scene_list_is_capped_and_a_missing_campaign_lists_nothing() -> void:
	var state := CampaignState.new()
	var made := HllStorySelector.new()
	for n in 8:
		var storylet := _synthetic("scene_%d" % n, false)
		storylet.text = "x".repeat(200)
		made.add(storylet)
		made.fire(state, storylet)
	var picker := HllScenePicker.new(func() -> CampaignState: return state, made)
	assert_int(picker.offers().size()).is_equal(8)
	assert_int(picker.scenes(HllMemoryBox.MAX_SCENES).size()).is_equal(HllMemoryBox.MAX_SCENES)
	assert_int(picker.scenes(0).size()).is_equal(0)
	for scene in picker.scenes(3):
		assert_int(String(scene["text"]).length()).is_equal(HllScenePicker.MAX_TEXT)
	var none := HllScenePicker.new(Callable(), selector)
	assert_array(none.offers()).is_empty()
	assert_bool(none.allows(&"anything")).is_false()


func test_a_forced_scene_plays_next_in_the_story_engine() -> void:
	var state := CampaignState.new()
	state.rng_seed = 3
	var engine := HllStoryEngine.new(HllContent.shared(), state)
	engine.tokens = HllStoryTokens.new(HllSocialData.load_default())
	var day := _repeatable(Phase.Id.DAY)
	var target := day[day.size() - 1]
	selector.fire(state, target)
	var picker := HllScenePicker.new(func() -> CampaignState: return state, selector)
	assert_bool(picker.allows(target.id)).is_true()
	assert_bool(engine.tokens.set_force(target.id, state.day_index).ok()).is_true()
	var offer := engine.begin_phase(Phase.Id.DAY)
	assert_str(String(offer.storylet.id)).is_equal(String(target.id))
