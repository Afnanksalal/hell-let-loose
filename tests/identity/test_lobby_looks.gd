extends GdUnitTestSuite
## Looks in the lobby and in a group: every player's baby is drawn from the part ids the
## host kept, the customization screen opens from the lobby, and teammates look different.

const LOBBY := preload("res://game/scenes/lobby/lobby.tscn")

var _files: Array[String] = []


## These tests check the layered fallback art, which draws when no rig ships.
func before_test() -> void:
	HllCharacterView.default_rig_root = "res://tests/fixtures/no_rigs"


func after_test() -> void:
	HllCharacterView.default_rig_root = HllRigLibrary.CHAR_DIR
	for path: String in _files:
		HllSaveStore.delete(path)
	_files.clear()


func _wait(condition: Callable, timeout: float = 4.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await get_tree().process_frame
	return condition.call()


func _side(side_name: String, look: HllLook) -> HllLobby:
	var player := HllPlayerData.new()
	player.look = look
	var path := "user://test_lobby_looks_%s_player.json" % side_name
	_files.append(path)
	_files.append("user://test_lobby_looks_%s_checkpoint.json" % side_name)
	assert_int(player.save(path)).is_equal(OK)
	var side := Node.new()
	side.name = side_name
	var lobby: HllLobby = LOBBY.instantiate()
	lobby.use_autoloads = false
	lobby.player_path = path
	lobby.checkpoint_path = "user://test_lobby_looks_%s_checkpoint.json" % side_name
	side.add_child(lobby)
	add_child(side)
	get_tree().set_multiplayer(SceneMultiplayer.new(), side.get_path())
	return lobby


func _pair(host_look: HllLook, client_look: HllLook) -> Array[HllLobby]:
	var host_lobby := _side("HostSide", host_look)
	var client_lobby := _side("ClientSide", client_look)
	host_lobby.net.bind_address = "127.0.0.1"
	var port: int = 27000 + randi() % 2000
	host_lobby._port_edit.text = str(port)
	client_lobby._port_edit.text = str(port)
	host_lobby._on_host_pressed()
	client_lobby._on_join_pressed()
	var synced := func() -> bool:
		return client_lobby._tiles.size() == 2 and host_lobby._tiles.size() == 2
	assert_bool(await _wait(synced)).is_true()
	return [host_lobby, client_lobby]


func _tile_look(lobby: HllLobby, peer_id: int) -> HllLook:
	return (lobby._tiles[peer_id]["badge"] as HllBabyBadge).look


func _leave(pair: Array[HllLobby]) -> void:
	for lobby in pair:
		lobby.net.leave()


# --- the lobby ----------------------------------------------------------------------


func test_each_lobby_draws_every_player_from_their_part_ids() -> void:
	var host_look := HllLook.default_look().with_part(&"hair", &"hair_tuft_1").with_color(
		&"skin", 1
	)
	var client_look := HllLook.default_look().with_part(&"body", &"body_chunky").with_part(
		&"face", &"face_sneaky"
	)
	var pair := await _pair(host_look, client_look)
	var host_lobby := pair[0]
	var client_lobby := pair[1]
	var client_id: int = client_lobby.net.local_id()
	assert_bool(_tile_look(host_lobby, HllNet.HOST_ID).equals(host_look)).is_true()
	assert_bool(_tile_look(host_lobby, client_id).equals(client_look)).is_true()
	assert_bool(_tile_look(client_lobby, HllNet.HOST_ID).equals(host_look)).is_true()
	assert_bool(_tile_look(client_lobby, client_id).equals(client_look)).is_true()
	var badge: HllBabyBadge = host_lobby._tiles[client_id]["badge"]
	assert_bool(badge.view().plan().art_ids().has(&"baby_face_sneaky")).is_true()
	assert_bool(badge.view().plan().art_ids().has(&"hair_tuft_1")).is_false()
	_leave(pair)


func test_the_badge_moves_faster_when_ready_and_keeps_the_look() -> void:
	var badge: HllBabyBadge = auto_free(HllBabyBadge.new())
	add_child(badge)
	badge.look = HllLook.default_look().with_part(&"hair", &"hair_tuft_2")
	var art_before := badge.view().plan().art_ids()
	badge.is_ready = true
	assert_str(badge.view().pose_id).is_equal("move")
	badge.is_ready = false
	assert_str(badge.view().pose_id).is_equal("idle")
	assert_array(badge.view().plan().art_ids()).is_equal(art_before)


func test_setting_the_same_look_again_does_not_redraw_and_null_gives_the_default() -> void:
	var badge: HllBabyBadge = auto_free(HllBabyBadge.new())
	add_child(badge)
	var first := badge.view().get_child(0)
	badge.look = HllLook.default_look()
	assert_object(badge.view().get_child(0)).is_same(first)
	badge.look = null
	assert_bool(badge.look.equals(HllLook.default_look())).is_true()


func test_dress_up_opens_the_screen_saves_the_choice_and_tells_the_host() -> void:
	var pair := await _pair(HllLook.default_look(), HllLook.default_look())
	var host_lobby := pair[0]
	var client_lobby := pair[1]
	var client_id: int = client_lobby.net.local_id()
	client_lobby._on_dress_up_pressed()
	var screen := client_lobby._customize
	assert_object(screen).is_not_null()
	client_lobby._on_dress_up_pressed()
	assert_object(client_lobby._customize).is_same(screen)
	screen.select(&"hair", &"hair_tuft_3")
	screen.select_color(&"hair", 3)
	assert_int(screen.done()).is_equal(OK)
	assert_object(client_lobby._customize).is_null()
	var expected := HllLook.default_look().with_part(&"hair", &"hair_tuft_3").with_color(&"hair", 3)
	var seen := func() -> bool: return _tile_look(host_lobby, client_id).equals(expected)
	assert_bool(await _wait(seen)).is_true()
	assert_bool(_tile_look(client_lobby, client_id).equals(expected)).is_true()
	(
		assert_bool(HllPlayerData.load_or_default(client_lobby.player_path).look.equals(expected))
		. is_true()
	)
	_leave(pair)


func test_dress_up_works_before_hosting_and_the_look_is_presented_when_joining() -> void:
	var lobby := _side("Solo", HllLook.default_look())
	lobby._on_dress_up_pressed()
	lobby._customize.select(&"outfit", &"outfit_pajamas")
	assert_int(lobby._customize.done()).is_equal(OK)
	assert_str(lobby.net.local_look["parts"]["outfit"]).is_equal("outfit_pajamas")
	lobby.net.bind_address = "127.0.0.1"
	lobby._port_edit.text = str(27100 + randi() % 800)
	lobby._on_host_pressed()
	(
		assert_str(HllLook.parse(lobby.net.peers[HllNet.HOST_ID]["look"]).look.part_id(&"outfit"))
		. is_equal("outfit_pajamas")
	)
	lobby.net.leave()


func test_cancelling_dress_up_changes_nothing() -> void:
	var lobby := _side("Quit", HllLook.default_look())
	lobby._on_dress_up_pressed()
	lobby._customize.select(&"outfit", &"outfit_pajamas")
	lobby._customize.cancel()
	assert_object(lobby._customize).is_null()
	assert_str(HllPlayerData.load_or_default(lobby.player_path).look.part_id(&"outfit")).is_equal(
		"outfit_onesie"
	)


func test_a_look_the_host_refuses_is_explained_in_the_lobby() -> void:
	var pair := await _pair(HllLook.default_look(), HllLook.default_look())
	var client_lobby := pair[1]
	var refused := HllLook.default_look().with_part(&"headwear", &"hat_bow")
	client_lobby.net.local_look = refused.to_wire()
	client_lobby.net.request_action(HllNet.LOOK_KIND, client_lobby.net.local_look)
	(
		assert_bool(
			await _wait(func() -> bool: return client_lobby._status.text.contains("bow needs hair"))
		)
		. is_true()
	)
	_leave(pair)


# --- telling teammates apart --------------------------------------------------------


func _picture(look: HllLook) -> String:
	var composer := HllIdentityFixture.shipped()
	var bits: PackedStringArray = []
	for layer in composer.build_safe(look).plan.layers:
		bits.append("%s@%s*%s#%s" % [layer.art, layer.position, layer.scale, layer.tint.to_html()])
	return "|".join(bits)


func test_a_party_of_three_with_different_choices_looks_different_in_each_slot_they_changed(
) -> void:
	var looks: Array[HllLook] = [
		HllLook.default_look().with_color(&"clothing", 0).with_color(&"skin", 0),
		HllLook.default_look().with_color(&"clothing", 1).with_color(&"skin", 0),
		HllLook.default_look().with_part(&"hair", &"hair_tuft_1"),
	]
	var pictures: Dictionary = {}
	for look in looks:
		pictures[_picture(look)] = true
	assert_int(pictures.size()).is_equal(3)


func test_each_single_choice_makes_a_visible_difference() -> void:
	# Changing any one slot or colour of a character changes how it is drawn, so each
	# choice a player makes can be seen by their teammates.
	var composer := HllIdentityFixture.shipped()
	var base := HllLook.default_look().with_part(&"hair", &"hair_tuft_1")
	var base_picture := _picture(base)
	for slot in HllPart.SLOTS:
		for option in composer.options(base, slot):
			if option.part == null or option.selected or not option.available:
				continue
			(
				assert_str(_picture(base.with_part(slot, option.part.id)))
				. override_failure_message("%s in %s draws like the base" % [option.part.id, slot])
				. is_not_equal(base_picture)
			)
	for role in [&"skin", &"clothing", &"hair"]:
		for index in range(1, HllLookColors.count(role)):
			(
				assert_str(_picture(base.with_color(role, index)))
				. override_failure_message("%s colour %d draws like the base" % [role, index])
				. is_not_equal(base_picture)
			)


func test_a_co_op_party_is_drawn_from_the_peers_looks_and_told_apart() -> void:
	var peers: Dictionary = {}
	var composer := HllIdentityFixture.shipped()
	var wanted: Array[HllLook] = [
		HllLook.default_look().with_color(&"clothing", 2),
		HllLook.default_look().with_part(&"body", &"body_chunky").with_color(&"clothing", 4),
		HllLook.default_look().with_part(&"hair", &"hair_tuft_3").with_color(&"hair", 2),
	]
	for i in wanted.size():
		peers[i + 1] = {
			"name": "P%d" % i, "color": i, "ready": false, "pid": i + 1, "look": wanted[i].to_wire()
		}
	var party: Array = HllLoopRules.party_coop(peers)["party"]
	var views: Array[HllCharacterView] = []
	var pictures: Dictionary = {}
	for i in party.size():
		var parsed := HllLook.parse(party[i]["look"])
		assert_bool(parsed.look.equals(wanted[i])).is_true()
		var view: HllCharacterView = auto_free(HllCharacterView.new(composer))
		view.auto_advance = false
		add_child(view)
		view.show_look(parsed.look)
		views.append(view)
		pictures[_picture(parsed.look)] = true
	assert_int(pictures.size()).is_equal(3)
	assert_int(views[1].layer_count()).is_equal(5)
	assert_int(views[2].layer_count()).is_equal(6)
	assert_that(views[0].sprite_at(1).modulate).is_not_equal(views[1].sprite_at(1).modulate)
