extends GdUnitTestSuite
## Logic checks for HllFx and the shared theme.


func test_pop_text_adds_outlined_label() -> void:
	var root: Node2D = auto_free(Node2D.new())
	add_child(root)
	var label: Label = HllFx.pop_text(root, "PERFECT", Palette.PERFECT, Vector2(10, 20))
	assert_int(root.get_child_count()).is_equal(1)
	assert_str(label.text).is_equal("PERFECT")
	assert_that(label.get_theme_color("font_outline_color")).is_equal(Palette.INK)
	root.queue_free()


func test_spawn_burst_adds_one_shot_particles() -> void:
	var root: Node2D = auto_free(Node2D.new())
	add_child(root)
	var p: CPUParticles2D = HllFx.spawn_burst(root, Vector2(5, 5), Palette.GOOD, 12)
	assert_int(root.get_child_count()).is_equal(1)
	assert_bool(p.one_shot).is_true()
	assert_int(p.amount).is_equal(12)
	assert_bool(p.emitting).is_true()
	root.queue_free()


func test_squash_stretch_returns_to_base_scale() -> void:
	var node: Node2D = auto_free(Node2D.new())
	node.scale = Vector2(2, 2)
	add_child(node)
	var tween: Tween = HllFx.squash_stretch(node, 0.3, 0.1)
	await tween.finished
	assert_vector(node.scale).is_equal_approx(Vector2(2, 2), Vector2(0.001, 0.001))


func test_punch_scale_returns_to_base_scale() -> void:
	var node: Node2D = auto_free(Node2D.new())
	add_child(node)
	var tween: Tween = HllFx.punch_scale(node, 0.5, 0.1)
	await tween.finished
	assert_vector(node.scale).is_equal_approx(Vector2.ONE, Vector2(0.001, 0.001))


func test_screen_shake_restores_camera_offset() -> void:
	var cam: Camera2D = auto_free(Camera2D.new())
	cam.offset = Vector2(3, 4)
	add_child(cam)
	var tween: Tween = HllFx.screen_shake(cam, 20.0, 0.1)
	await tween.finished
	assert_vector(cam.offset).is_equal(Vector2(3, 4))


func test_hit_stop_slows_then_restores_time_scale() -> void:
	HllFx.hit_stop(get_tree(), 0.05)
	assert_float(Engine.time_scale).is_less(0.5)
	await get_tree().create_timer(0.2, true, false, true).timeout
	assert_float(Engine.time_scale).is_equal(1.0)


func test_theme_has_rounded_plum_panel_and_big_font() -> void:
	var theme: Theme = load("res://game/ui/theme/hll_theme.tres")
	var box: StyleBoxFlat = theme.get_stylebox("panel", "PanelContainer")
	assert_that(box.border_color).is_equal(Palette.INK)
	assert_int(box.border_width_left).is_equal(int(Palette.OUTLINE_PX))
	assert_int(box.corner_radius_top_left).is_greater(10)
	assert_int(theme.default_font_size).is_greater_equal(24)


func test_showcase_toggles_night_and_cycles_look() -> void:
	var scene: PackedScene = load("res://game/scenes/art_showcase.tscn")
	var show: HllArtShowcase = auto_free(scene.instantiate())
	add_child(show)
	assert_bool(show.is_night).is_false()
	show.toggle_night()
	assert_bool(show.is_night).is_true()
	show._cycle(1, 1)
	assert_int(show.onesie_index).is_equal(1)
	assert_int(show.expression_index).is_equal(1)
