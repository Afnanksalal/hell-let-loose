extends GdUnitTestSuite
## The cast of the game is made of rigs: who uses which rig and voice, rig actors fitted to a
## height, the minion rig dressed from part ids, lip-sync from the Voice autoload and portraits.

const MINION_PARTS: Array[String] = [
	"body_sock", "trait_fuzzy", "ability_lint_lob", "weak_binky_blast", "quirk_grump"
]


func test_the_parent_on_duty_follows_the_clock() -> void:
	assert_str(String(HllCast.parent_rig(false))).is_equal("mom")
	assert_str(String(HllCast.parent_rig(true))).is_equal("dad")
	assert_str(String(HllCast.parent_voice(false))).is_equal("mum")
	assert_str(String(HllCast.parent_voice(true))).is_equal("dad")


func test_every_cast_rig_is_valid() -> void:
	var ids: Array[StringName] = [HllCast.MOM, HllCast.DAD, HllCast.DOG]
	ids.append_array(HllCast.NEIGHBOUR_RIGS)
	ids.append_array(HllCast.VISITOR_RIGS)
	ids.append_array(HllCast.ELDER_BY_TRAIT.values())
	for id in ids:
		assert_object(HllRigLibrary.rig(id)).override_failure_message(String(id)).is_not_null()


func test_a_visitor_id_finds_its_rig_or_a_stable_neighbour() -> void:
	assert_str(String(HllCast.visitor_rig(&"visitor_grandma"))).is_equal("visitor_grandma")
	assert_str(String(HllCast.visitor_rig(&"visitor_neighbour_borrow"))).is_equal(
		"neighbour_borrow"
	)
	assert_str(String(HllCast.visitor_rig(&"neighbour_parrot"))).is_equal("neighbour_parrot")
	var stranger := HllCast.visitor_rig(&"mrs_nobody")
	assert_array(HllCast.NEIGHBOUR_RIGS).contains([stranger])
	assert_str(String(HllCast.visitor_rig(&"mrs_nobody"))).is_equal(String(stranger))


func test_an_elder_gets_the_rig_of_its_strongest_trait() -> void:
	var elder := HllElder.new()
	elder.traits = {"warmth": 80, "wit": 20}
	assert_str(String(HllCast.elder_rig(elder))).is_equal("elder_soft")
	elder.traits = {"order": 90, "mischief": 10}
	assert_str(String(HllCast.elder_rig(elder))).is_equal("elder_stern")
	elder.traits = {"mischief": 70, "order": 5}
	assert_str(String(HllCast.elder_rig(elder))).is_equal("elder_wild")
	assert_str(String(HllCast.elder_rig(null))).is_equal("elder_soft")
	assert_str(String(HllCast.elder_voice(&"elder_stern"))).is_equal("elder_gramps")
	assert_str(String(HllCast.elder_voice(&"elder_wild"))).is_equal("elder_gran")


func test_a_mentor_archetype_has_a_rig() -> void:
	assert_str(String(HllCast.mentor_rig(&"gossip_granny"))).is_equal("mentor_gossip_granny")
	assert_str(String(HllCast.mentor_rig(&"nobody"))).is_empty()


func test_an_actor_is_fitted_to_its_height_with_its_feet_at_the_origin() -> void:
	var actor: HllRigActor = auto_free(HllRigActor.create(&"mom", 120.0))
	assert_object(actor).is_not_null()
	var box := actor.bounds()
	assert_float(box.size.y).is_equal_approx(120.0, 1.0)
	assert_float(box.end.y).is_between(-8.0, 12.0)
	assert_object(HllRigActor.create(&"no_such_character")).is_null()


func test_an_actor_plays_the_first_anim_it_has() -> void:
	var actor: HllRigActor = auto_free(HllRigActor.create(&"biscuit", 70.0))
	assert_bool(actor.play_first([&"no_such", &"sleep"])).is_true()
	assert_str(String(actor.rig.anim_name)).is_equal("sleep")
	assert_bool(actor.play_first([&"no_such"])).is_false()
	assert_bool(actor.play(&"no_such")).is_true()
	assert_str(String(actor.rig.anim_name)).is_equal("idle")


func test_the_voice_moves_the_mouth_of_the_speaker_only() -> void:
	var voice := HllVoice.get_voice()
	assert_object(voice).is_not_null()
	var mom: HllRigActor = auto_free(
		HllRigActor.create(&"mom", 100.0, [HllCast.MOM_VOICE] as Array[StringName])
	)
	var dad: HllRigActor = auto_free(
		HllRigActor.create(&"dad", 100.0, [HllCast.DAD_VOICE] as Array[StringName])
	)
	add_child(mom)
	add_child(dad)
	voice.line_started.emit(&"mum", "narrator/none", [[0.0, "open"], [0.2, "o"], [0.4, "closed"]])
	assert_int(mom.lip_sync.started).is_equal(1)
	assert_bool(mom.rig.is_speaking()).is_true()
	assert_int(dad.lip_sync.started).is_equal(0)
	assert_bool(dad.rig.is_speaking()).is_false()
	voice.line_finished.emit(&"mum", "narrator/none")
	assert_bool(mom.rig.is_speaking()).is_false()


func test_the_minion_rig_is_dressed_from_part_ids() -> void:
	var parts := PackedStringArray(MINION_PARTS)
	var actor: HllRigActor = auto_free(HllMinionRig.create(parts, 200.0))
	assert_object(actor).is_not_null()
	assert_str(String(actor.rig.swap_of(&"body"))).is_equal("body_sock")
	assert_str(String(actor.rig.swap_of(&"trait"))).is_equal("trait_fuzzy")
	assert_str(String(actor.rig.swap_of(&"quirk"))).is_equal("quirk_grump")
	assert_str(String(actor.rig.swap_of(&"weak"))).is_equal("closed")
	HllMinionRig.show_weak(actor, parts, true)
	assert_str(String(actor.rig.swap_of(&"weak"))).is_equal("weak_binky_blast")
	HllMinionRig.show_weak(actor, parts, false)
	assert_str(String(actor.rig.swap_of(&"weak"))).is_equal("closed")
	# The body decides where the limbs hang.
	var anchors: Dictionary = HllMinionRig.body_anchors()["body_sock"]
	actor.rig.stop()
	var arm := actor.rig.bone_node(&"arm_r")
	assert_float(arm.position.x).is_equal_approx(float(anchors["arm_r"][0]), 0.01)


func test_parts_that_are_not_frames_of_the_minion_rig_are_refused() -> void:
	var bad := PackedStringArray(["body_nope", "trait_fuzzy", "x", "y", "z"])
	assert_object(HllMinionRig.create(bad, 100.0)).is_null()
	assert_object(HllMinionRig.create(PackedStringArray(["body_sock"]), 100.0)).is_null()


func test_portraits_resolve_for_babies_and_the_cast() -> void:
	for age in HllRigLibrary.AGES:
		(
			assert_object(HllPortraits.baby(&"happy", age))
			. override_failure_message(String(age))
			. is_not_null()
		)
	assert_object(HllPortraits.for_speaker(&"narrator")).is_not_null()
	assert_object(HllPortraits.for_speaker(&"parent")).is_not_null()
	assert_object(HllPortraits.for_speaker(&"dog")).is_not_null()
	assert_object(HllPortraits.for_speaker(&"baby_sneaky")).is_not_null()
	assert_object(HllPortraits.grownup(&"mom", &"angry")).is_not_null()
	assert_object(HllPortraits.grownup(&"nobody")).is_null()
