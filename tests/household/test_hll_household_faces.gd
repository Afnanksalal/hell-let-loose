extends GdUnitTestSuite
## Baby expressions, parent speech bubble and alert state, HUD banner.


func test_baby_face_priority() -> void:
	var baby: HllBaby = auto_free(HllBaby.new())
	add_child(baby)
	assert_str(String(baby.current_face())).is_equal("happy")
	baby.rush_left = 1.0
	assert_str(String(baby.current_face())).is_equal("determined")
	baby.sneaking = true
	assert_str(String(baby.current_face())).is_equal("sneaky")
	baby.show_face(&"scared", 1.0)
	assert_str(String(baby.current_face())).is_equal("scared")


func test_baby_face_expires() -> void:
	var baby: HllBaby = auto_free(HllBaby.new())
	add_child(baby)
	baby.show_face(&"scared", 0.05)
	baby._physics_process(0.2)
	assert_str(String(baby.current_face())).is_equal("happy")


func test_parent_say_sets_bubble_line() -> void:
	var parent: HllParent = auto_free(HllParent.new())
	add_child(parent)
	parent.say("Gotcha!", 1.5)
	assert_str(parent._line).is_equal("Gotcha!")
	assert_float(parent._line_left).is_equal_approx(1.5, 0.001)
	parent._process(2.0)
	assert_float(parent._line_left).is_less_equal(0.0)


func test_parent_alert_sets_react_mode() -> void:
	var parent: HllParent = auto_free(HllParent.new())
	add_child(parent)
	assert_bool(parent.is_alerted()).is_false()
	parent.alert(1.0)
	assert_bool(parent.is_alerted()).is_true()


func test_hud_banner_shows_then_expires() -> void:
	var hud: HllHouseholdHud = auto_free(HllHouseholdHud.new())
	add_child(hud)
	hud.show_banner("Hi", 0.5)
	assert_str(hud.banner).is_equal("Hi")
	assert_float(hud._banner_left).is_equal_approx(0.5, 0.001)
	hud._process(1.0)
	assert_float(hud._banner_left).is_equal(0.0)
