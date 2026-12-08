extends GdUnitTestSuite
## Keyboard and controller reach, focus visibility, locale keys and subtitle contrast for
## every screen the game has. The audit instantiates each scene and each overlay the way the
## game does and walks its controls (HllUiAudit).
##
## Text that does not come from the locale catalogue is recorded in `ui_text_baseline.json`.
## The test fails when a screen gains such a text, and when the baseline lists a text that
## no longer appears, so the list only shrinks. After moving a text into the catalogue,
## regenerate it with `HLL_UI_AUDIT_OUT=tests/release/ui_text_baseline.json` set.

const SCENE_DIR: String = "res://game/scenes"
const BASELINE: String = "res://tests/release/ui_text_baseline.json"
const OUT_ENV: String = "HLL_UI_AUDIT_OUT"
## Scenes that are developer tools, not screens a player sees. Their text is not localized
## and is not in the baseline; their controls are still audited for focus.
const DEVELOPER_SCENES: Array[String] = [
	"art_showcase", "audio_demo", "first_room", "story_demo", "memory_debug"
]
const LOBBY_CHECKPOINT: String = "user://test_ui_audit_checkpoint.json"
const FRAMES: int = 6
## Screens and overlays a scene file does not show on its own.
const EXTRA_STATES: Array[String] = [
	"pause_menu",
	"pause_settings",
	"story_bubble",
	"results_card",
	"title_continue",
	"house_day",
	"battle_round",
	"workshop",
	"craft_table",
	"sticker_stand",
	"memory_box",
]

static var _results: Dictionary = {}


func _screens() -> Dictionary:
	if not _results.is_empty():
		return _results
	var audit := HllUiAudit.new()
	for path in _scene_paths():
		var name := path.get_file().get_basename()
		var node: Node = (load(path) as PackedScene).instantiate()
		if name == "lobby":
			# RESUME shows only when a checkpoint exists, so the audit gives the lobby one of its
			# own instead of depending on what a player's or another test's run left behind.
			var stub := FileAccess.open(LOBBY_CHECKPOINT, FileAccess.WRITE)
			stub.store_string("{}")
			stub.close()
			node.set("checkpoint_path", LOBBY_CHECKPOINT)
		add_child(node)
		await _frames()
		_results[name] = audit.audit(node, get_viewport(), not name in DEVELOPER_SCENES)
		DirAccess.remove_absolute(LOBBY_CHECKPOINT)
		node.queue_free()
		await _frames()
	for extra in EXTRA_STATES:
		var overlay: Node = _workshop() if extra == "workshop" else null
		if extra in ["craft_table", "sticker_stand", "memory_box"]:
			overlay = _life_panel(extra)
		elif overlay == null:
			overlay = _overlay(extra)
		add_child(overlay)
		await _frames()
		if extra == "pause_settings":
			(overlay as HllPauseMenu)._show_settings()
			await _frames()
		_results[extra] = audit.audit(overlay, get_viewport())
		overlay.queue_free()
		await _frames()
	_write_findings()
	return _results


func _overlay(kind: String) -> Node:
	match kind:
		"pause_menu", "pause_settings":
			return HllPauseMenu.new()
		"story_bubble":
			var bubble := HllStoryBubble.new()
			bubble.instant = true
			var locale := HllContent.locale()
			var line := locale.text("narration.ep1_n_laundry.text")
			var labels: Array[String] = [
				locale.text("storylet.night_open_sock_monster.choice_0_label"),
				locale.text("storylet.night_open_sock_monster.choice_1_label"),
			]
			bubble.tree_entered.connect(
				func() -> void: bubble.show_story.call_deferred(line, labels)
			)
			return bubble
		"results_card":
			var card := HllResultsCard.new()
			var summary := HllLoopRules.build_summary(
				{"q": {}},
				CampaignState.new(),
				HllMemory.new(),
				HllMemory.new(HllLoopRules.habit_config()),
				"won",
				[] as Array[String]
			)
			card.tree_entered.connect(func() -> void: card.show_summary.call_deferred(summary, ""))
			return card
	if kind == "house_day":
		var house: HllHousehold = (
			(load("res://game/scenes/house/house.tscn") as PackedScene).instantiate()
		)
		house.auto_start = true
		return house
	if kind == "battle_round":
		var battle: HllBattle = (
			(load("res://game/scenes/battle/battle.tscn") as PackedScene).instantiate()
		)
		battle.tree_entered.connect(
			func() -> void:
				battle.start.call_deferred(
					CampaignState.new(), HllBattleDemo.PARTY, &"sock_monster", {}
				)
		)
		return battle
	var title := HllTitle.new()
	title.has_save = true
	return title


## The morning workshop with some toy parts to spend.
func _workshop() -> HllWorkshop:
	var shop := HllWorkshop.new()
	var progress := HllCampaignProgress.new()
	progress.balances[&"toy_parts"] = 5
	shop.tree_entered.connect(func() -> void: shop.show_shop.call_deferred(progress))
	return shop


## The crafting table (two ingredients and a skill), the sticker stand (stickers to spend) or
## the memory box (keepsakes and story tokens), opened by the life desk over a holder the way
## the game opens them.
func _life_panel(kind: String) -> Control:
	if kind == "memory_box":
		var box := HllBoxFixture.make(
			"user://test_audit_box_progress.json", "user://test_audit_box_player.json"
		)
		# Two scenes the party has played, so "Make it Happen" has rows to pick from.
		var selector := HllStorySelector.from_registry(HllContent.shared())
		for storylet in selector.eligible(CampaignState.new(), Phase.Id.DAY).slice(0, 2):
			selector.fire(box.growth.campaign_state, storylet)
		box.growth.life.social.tokens.balance = 6
		var shelf := Control.new()
		shelf.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		shelf.set_meta(&"desk", box.desk)
		shelf.set_meta(&"rows", box.desk.box.rows_now().size())
		shelf.tree_entered.connect(func() -> void: box.desk.on_panel.call_deferred("box", shelf))
		return shelf
	var growth := HllGrowthFront.new()
	growth.personal_path = "user://test_audit_progress.json"
	growth.player_path = "user://test_audit_player.json"
	var state := CampaignState.new()
	state.rng_seed = 7
	var memory := HllMemory.new()
	var actors: Array[StringName] = [&"ana"]
	growth.begin(state, memory, HllMemory.new(HllLoopRules.habit_config()), actors)
	growth.life.gear.add_ingredient(&"sock", 2)
	growth.life.gear.add_ingredient(&"wooden_spoon", 1)
	growth.personal.balances[&"stickers"] = 3
	var seat := func() -> HllGrowthSeat:
		var here := HllGrowthSeat.new()
		here.actors = actors
		here.me = &"ana"
		return here
	var desk := HllLifeDesk.new(growth, Net, seat)
	var holder := Control.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.set_meta(&"desk", desk)
	if kind == "craft_table":
		holder.tree_entered.connect(func() -> void: desk.open_table.call_deferred(holder))
	else:
		var card := HllResultsCard.new()
		holder.add_child(card)
		holder.tree_entered.connect(func() -> void: desk.open_stand.call_deferred(card))
	return holder


func _frames() -> void:
	for i in FRAMES:
		await get_tree().process_frame


func _scene_paths() -> Array[String]:
	var found: Array[String] = []
	_scan(SCENE_DIR, found)
	found.sort()
	return found


func _scan(dir: String, out: Array[String]) -> void:
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".tscn"):
			out.append("%s/%s" % [dir, file])
	for sub in DirAccess.get_directories_at(dir):
		_scan("%s/%s" % [dir, sub], out)


func _write_findings() -> void:
	var target := OS.get_environment(OUT_ENV)
	if target.is_empty():
		return
	var out: Dictionary = {}
	for name: String in _results:
		if not name in DEVELOPER_SCENES and not (_results[name]["text"] as Array).is_empty():
			out[name] = _results[name]["text"]
	var file := FileAccess.open(
		ProjectSettings.globalize_path("res://" + target.trim_prefix("res://")), FileAccess.WRITE
	)
	file.store_string(JSON.stringify(out, "\t", true) + "\n")
	file.close()


func test_every_scene_file_is_audited_and_the_overlays_too() -> void:
	var screens := await _screens()
	for path in _scene_paths():
		assert_bool(screens.has(path.get_file().get_basename())).is_true()
	for extra in EXTRA_STATES:
		assert_bool(screens.has(extra)).is_true()
	assert_int(_scene_paths().size()).is_greater(5)


func test_the_screens_have_controls_to_audit() -> void:
	var screens := await _screens()
	assert_int(screens["pause_menu"]["interactive"]).is_equal(3)
	assert_int(screens["pause_settings"]["interactive"]).is_greater_equal(5)
	assert_int(screens["story_bubble"]["interactive"]).is_equal(2)
	# The morning card has the workshop, the sticker stand and the next-day buttons.
	assert_int(screens["results_card"]["interactive"]).is_equal(3)
	assert_int(screens["title_continue"]["interactive"]).is_equal(4)
	assert_int(screens["lobby"]["interactive"]).is_greater_equal(4)
	# One row per upgrade and DONE.
	assert_int(screens["workshop"]["interactive"]).is_equal(4)
	# Two ingredients, NEXT VERB, MAKE IT and DONE.
	assert_int(screens["craft_table"]["interactive"]).is_equal(5)
	# Today's offers and DONE.
	assert_int(screens["sticker_stand"]["interactive"]).is_equal(HllStickerOffers.PER_DAY + 1)
	# The memory box: keepsake uses, token spends (two scenes to pick from, a mentor to call) and
	# the done button.
	assert_int(screens["memory_box"]["interactive"]).is_greater_equal(5)


func test_every_interactive_control_can_be_reached_and_seen_with_the_keyboard() -> void:
	var screens := await _screens()
	var problems: Array[String] = []
	for name: String in screens:
		for problem: String in screens[name]["focus"]:
			problems.append("%s: %s" % [name, problem])
	assert_array(problems).is_empty()


func test_screen_text_that_is_not_in_the_catalogue_only_shrinks() -> void:
	var screens := await _screens()
	var baseline: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
	var added: Array[String] = []
	var stale: Array[String] = []
	for name: String in screens:
		if name in DEVELOPER_SCENES:
			continue
		var known: Array = baseline.get(name, [])
		var found: Array = screens[name]["text"]
		for text: String in found:
			if not known.has(text):
				added.append("%s: %s" % [name, text])
		for text: String in known:
			if not found.has(text):
				stale.append("%s: %s" % [name, text])
	for name: String in baseline:
		assert_bool(screens.has(name)).is_true()
	assert_array(added).is_empty()
	assert_array(stale).is_empty()


func test_text_the_player_can_change_is_in_the_catalogue() -> void:
	var screens := await _screens()
	var settings: Array = screens["pause_settings"]["text"]
	for text: String in settings:
		assert_bool(text.contains("ubtitle")).is_false()


func test_the_audit_flags_a_control_that_cannot_take_focus() -> void:
	var root := Control.new()
	var button := Button.new()
	button.text = "Hidden from the keyboard"
	button.focus_mode = Control.FOCUS_NONE
	root.add_child(button)
	add_child(root)
	await _frames()
	var result := HllUiAudit.new().audit(root, get_viewport())
	assert_int(result["interactive"]).is_equal(1)
	assert_array(result["focus"]).is_not_empty()
	assert_array(result["text"]).contains(["Hidden from the keyboard"])
	root.queue_free()


func test_the_audit_flags_a_screen_that_opens_with_nothing_focused() -> void:
	var root := VBoxContainer.new()
	for i in 3:
		var button := Button.new()
		button.text = "Choice %d" % i
		root.add_child(button)
	add_child(root)
	await _frames()
	var result := HllUiAudit.new().audit(root, get_viewport())
	var focus: Array = result["focus"]
	assert_bool(focus.any(func(p: String) -> bool: return p.contains("nothing focused"))).is_true()
	assert_bool(focus.any(func(p: String) -> bool: return p.contains("not reached"))).is_false()
	root.queue_free()


func test_a_catalogue_text_with_placeholders_counts_as_keyed() -> void:
	var audit := HllUiAudit.new()
	assert_bool(audit.is_keyed("Teething Chomp on Sock Monster")).is_true()
	assert_bool(audit.is_keyed("High-contrast subtitles")).is_true()
	assert_bool(audit.is_keyed("Subtitle size")).is_true()
	assert_bool(audit.is_keyed("Typed straight into a label")).is_false()


func test_every_gameplay_action_has_a_keyboard_and_a_controller_binding() -> void:
	var missing: Array[String] = []
	for action in InputMap.get_actions():
		if String(action).begins_with("ui_") or String(action).begins_with("spatial_editor"):
			continue
		var keys := 0
		var pads := 0
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				keys += 1
			elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
				pads += 1
		if keys == 0:
			missing.append("%s has no keyboard binding" % action)
		if pads == 0:
			missing.append("%s has no controller binding" % action)
	assert_array(missing).is_empty()


func test_subtitle_colors_meet_their_contrast_targets() -> void:
	for night in [false, true]:
		var normal := HllSubtitleStyle.contrast_ratio(
			HllSubtitleStyle.text_color(night, false),
			HllSubtitleStyle.background_color(night, false)
		)
		assert_float(normal).is_greater_equal(HllSubtitleStyle.MIN_RATIO_NORMAL)
		var high := HllSubtitleStyle.contrast_ratio(
			HllSubtitleStyle.text_color(night, true), HllSubtitleStyle.background_color(night, true)
		)
		assert_float(high).is_greater_equal(HllSubtitleStyle.MIN_RATIO_HIGH)
