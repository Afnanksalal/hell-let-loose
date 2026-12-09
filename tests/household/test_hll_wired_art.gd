extends GdUnitTestSuite
## Layered baby look, the parent rig and HUD speech chips.


func test_look_for_seed_is_stable_and_in_range() -> void:
	var a: Dictionary = HllBabySprite.look_for_seed(77)
	var b: Dictionary = HllBabySprite.look_for_seed(77)
	assert_dict(a).is_equal(b)
	assert_int(int(a["skin"])).is_between(0, Palette.SKIN.size() - 1)
	assert_int(int(a["onesie"])).is_between(0, Palette.ONESIE.size() - 1)


func test_different_seeds_give_different_looks() -> void:
	var seen: Dictionary = {}
	for i in range(30):
		seen[str(HllBabySprite.look_for_seed(i))] = true
	assert_int(seen.size()).is_greater(10)


func test_baby_sprite_topper_toggles() -> void:
	var sprite: HllBabySprite = auto_free(HllBabySprite.new())
	add_child(sprite)
	sprite.set_topper("hat_beanie")
	assert_str(sprite.topper()).is_equal("hat_beanie")
	sprite.set_topper("")
	assert_str(sprite.topper()).is_equal("")


func test_parent_anim_follows_mode() -> void:
	var parent: HllParent = auto_free(HllParent.new())
	add_child(parent)
	assert_str(String(parent._anim())).is_equal("idle")
	parent._moving = true
	assert_str(String(parent._anim())).is_equal("patrol_walk")
	parent.alert(1.0)
	assert_str(String(parent._anim())).is_equal("alert")
	parent.catch_baby(1.0)
	assert_str(String(parent._anim())).is_equal("catch")
	parent.investigate(Vector2(100, 100))
	parent.night = true
	assert_str(String(parent._anim())).is_equal("flashlight_search")
	parent.night = false
	assert_str(String(parent._anim())).is_equal("suspicious_look")


func test_the_parent_on_duty_is_a_rig_and_dad_takes_the_night() -> void:
	var parent: HllParent = auto_free(HllParent.new())
	add_child(parent)
	parent._update_actor()
	assert_str(String(parent._actor.char_id)).is_equal("mom")
	assert_str(String(parent.voice_id())).is_equal("mum")
	parent.night = true
	parent._update_actor()
	assert_str(String(parent._actor.char_id)).is_equal("dad")
	assert_str(String(parent.voice_id())).is_equal("dad")


func test_hud_chip_shows_then_fades() -> void:
	var hud: HllHouseholdHud = auto_free(HllHouseholdHud.new())
	add_child(hud)
	hud.say("Hello", "cookie", Vector2(200, 300), 0.5)
	assert_bool(hud.is_saying()).is_true()
	hud._process(1.0)
	assert_bool(hud.is_saying()).is_false()
