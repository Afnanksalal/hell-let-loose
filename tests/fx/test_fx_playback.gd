extends GdUnitTestSuite
## HllFxPlayer and HllFx's pool: playback, the concurrency cap, and the game's event tables.


## Stands in for HllBattleStage, which needs a whole battle to draw.
class FakeStage:
	extends Node2D
	var intent_text: String = ""


func after_test() -> void:
	HllFx.stop_all()
	HllFx.max_active = HllFx.DEFAULT_MAX_ACTIVE


func _root() -> Node2D:
	var root: Node2D = auto_free(Node2D.new())
	add_child(root)
	return root


# --- playback ---------------------------------------------------------------------


func test_a_player_shows_each_frame_then_ends_and_parks() -> void:
	var root := _root()
	var player := HllFx.play(root, &"hit_light", Vector2(10, 20))
	var ended := [false]
	player.finished.connect(func() -> void: ended[0] = true)
	var sheet := player.sheet
	assert_bool(player.visible).is_true()
	assert_vector(player.offset).is_equal(-sheet.anchor)
	assert_that(player.region_rect).is_equal(sheet.region(0))
	player.advance(1.0 / sheet.fps)
	assert_that(player.region_rect).is_equal(sheet.region(1))
	player.advance(sheet.duration())
	assert_bool(ended[0]).is_true()
	assert_bool(player.playing).is_false()
	assert_bool(player.visible).is_false()
	assert_int(HllFx.active_count()).is_equal(0)
	assert_int(HllFx.idle_count()).is_greater_equal(1)
	root.queue_free()


func test_a_loop_sheet_played_once_runs_two_passes() -> void:
	var root := _root()
	var player := HllFx.play(root, &"ko_stars", Vector2.ZERO)
	var pass_time := player.sheet.duration()
	player.advance(pass_time * 1.5)
	assert_bool(player.playing).is_true()
	player.advance(pass_time)
	assert_bool(player.playing).is_false()
	root.queue_free()


func test_an_attached_effect_follows_its_node_until_its_time_is_up() -> void:
	var baby := _root()
	var player := HllFx.attach(baby, &"sweat_drops", Vector2(0, -50), 2.0)
	assert_object(player.get_parent()).is_same(baby)
	assert_bool(player.looping).is_true()
	player.advance(1.9)
	assert_bool(player.playing).is_true()
	player.advance(0.2)
	assert_bool(player.playing).is_false()
	baby.queue_free()


func test_additive_effects_get_the_add_material() -> void:
	var root := _root()
	var player := HllFx.play(root, &"hit_light", Vector2.ZERO)
	assert_object(player.material).is_null()
	var add := HllFxSheet.new()
	add.texture = player.sheet.texture
	add.frames = 2
	add.fps = 12
	add.columns = 2
	add.frame_size = Vector2i(16, 16)
	add.blend = "add"
	player.start(add, false)
	var mat := player.material as CanvasItemMaterial
	assert_int(mat.blend_mode).is_equal(CanvasItemMaterial.BLEND_MODE_ADD)
	root.queue_free()


# --- pooling ----------------------------------------------------------------------


func test_finished_players_are_reused() -> void:
	var root := _root()
	var first := HllFx.play(root, &"note_good", Vector2.ZERO)
	first.stop()
	var children := root.get_child_count()
	var second := HllFx.play(root, &"note_perfect", Vector2.ZERO)
	assert_object(second).is_same(first)
	assert_int(root.get_child_count()).is_equal(children)
	assert_str(String(second.sheet.id)).is_equal("note_perfect")
	root.queue_free()


func test_the_cap_cuts_the_oldest_one_shot() -> void:
	HllFx.max_active = 3
	var root := _root()
	var loop := HllFx.attach(root, &"sweat_drops")
	var first := HllFx.play(root, &"hit_light", Vector2.ZERO)
	var cut := [false]
	first.finished.connect(func() -> void: cut[0] = true, CONNECT_ONE_SHOT)
	for i in 4:
		HllFx.play(root, &"hit_light", Vector2(i + 1, 0))
	assert_int(HllFx.active_count()).is_equal(3)
	assert_bool(cut[0]).is_true()
	assert_bool(loop.playing).is_true()
	root.queue_free()


func test_players_freed_with_their_parent_are_forgotten() -> void:
	var root := Node2D.new()
	add_child(root)
	HllFx.play(root, &"hit_light", Vector2.ZERO)
	assert_int(HllFx.active_count()).is_equal(1)
	root.free()
	assert_int(HllFx.active_count()).is_equal(0)


# --- the game's events --------------------------------------------------------------


func test_battle_events_pick_their_effects() -> void:
	assert_str(String(HllFx.battle_fx({"type": &"damage", "amount": 3}))).is_equal("hit_light")
	assert_str(String(HllFx.battle_fx({"type": &"damage", "amount": 30}))).is_equal("hit_heavy")
	assert_str(String(HllFx.battle_fx({"type": &"crit"}))).is_equal("hit_crit")
	assert_str(String(HllFx.battle_fx({"type": &"downed"}))).is_equal("ko_burst")
	assert_str(String(HllFx.battle_fx({"type": &"diaper_bomb"}))).is_equal("diaper_splat")
	var sleepy := {"type": &"status_applied", "ref": &"sleepy"}
	assert_str(String(HllFx.battle_fx(sleepy))).is_equal("status_sleepy")
	var odd := {"type": &"status_applied", "ref": &"wobbly"}
	assert_str(String(HllFx.battle_fx(odd))).is_equal(String(HllFx.STATUS_FALLBACK))
	var gas := {"type": &"move_used", "ref": &"dp_gas"}
	assert_str(String(HllFx.battle_fx(gas))).is_equal("toot_cloud")
	var swing := {"type": &"move_used", "ref": &"pillow_swing"}
	assert_str(String(HllFx.battle_fx(swing))).is_equal("")


func test_every_status_with_a_color_has_a_pop() -> void:
	for status: StringName in HllBattleStage.STATUS_COLORS:
		assert_bool(HllFx.STATUS_FX.has(status)).override_failure_message(String(status)).is_true()


func test_note_judgements_burst_on_the_receptor() -> void:
	var lane := _root()
	var miss := HllFx.on_note(lane, HllRhythmJudge.Grade.MISS, Vector2(5, 440))
	assert_str(String(miss.sheet.id)).is_equal("note_miss")
	assert_vector(miss.position).is_equal(Vector2(5, 440))
	var perfect := HllFx.on_note(lane, HllRhythmJudge.Grade.PERFECT, Vector2.ZERO)
	assert_str(String(perfect.sheet.id)).is_equal("note_perfect")
	lane.queue_free()


func test_footsteps_sit_under_the_actors() -> void:
	var house := _root()
	var step := HllFx.on_house_event(house, &"step", Vector2.ZERO)
	assert_str(String(step.sheet.id)).is_equal("footstep_puff")
	assert_int(step.z_index).is_less(0)
	var alert := HllFx.on_house_event(house, &"caught", Vector2.ZERO)
	assert_int(alert.z_index).is_greater(0)
	assert_object(HllFx.on_house_event(house, &"nothing_here", Vector2.ZERO)).is_null()
	house.queue_free()


func test_a_new_intent_flashes_the_telegraph_once() -> void:
	var stage: FakeStage = auto_free(FakeStage.new())
	add_child(stage)
	HllFx.on_intent(stage, "Big swing!")
	assert_str(stage.intent_text).is_equal("Big swing!")
	assert_int(HllFx.active_count()).is_equal(1)
	HllFx.on_intent(stage, "Big swing!")
	assert_int(HllFx.active_count()).is_equal(1)
	HllFx.on_intent(stage, "")
	assert_str(stage.intent_text).is_equal("")
	assert_int(HllFx.active_count()).is_equal(1)
	stage.queue_free()
