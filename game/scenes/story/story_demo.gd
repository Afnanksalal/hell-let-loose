extends Control
## Story engine demo. Click choices (or press 1 to 4), Space skips the typewriter.
## The right panel edits qualities live and lists which storylets are eligible.

const STORY_DIR := "res://game/data/story"
const CHARS_PER_SECOND := 55.0
const FLAG_KEYS: Array[StringName] = [
	&"has_flashlight", &"vase_broken", &"dog_friend", &"night_won", &"night_lost"
]
const NUMBER_KEYS: Array[StringName] = [
	&"suspicion", &"cookies_eaten", &"clue_count", &"haunt_level"
]

var _state := CampaignState.new()
var _selector: HllStorySelector
var _current: HllStorylet
var _phase: Phase.Id = Phase.Id.DAY
var _typing: Tween
var _buttons: Array[Button] = []

var _bg: ColorRect
var _panel: PanelContainer
var _phase_label: Label
var _narration: RichTextLabel
var _choice_box: VBoxContainer
var _eligible_label: Label
var _state_label: Label
var _checks: Dictionary = {}
var _spins: Dictionary = {}


func _ready() -> void:
	_state.rng_seed = 20260605
	_selector = HllStorySelector.load_dir(STORY_DIR)
	_build_ui()
	_sync_debug()
	_draw_storylet()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_SPACE:
		_finish_typing()
	elif key.keycode >= KEY_1 and key.keycode <= KEY_4:
		var i: int = key.keycode - KEY_1
		if i < _buttons.size() and _choice_box.visible:
			_buttons[i].pressed.emit()


# --- flow -------------------------------------------------------------------


func _draw_storylet() -> void:
	_current = _selector.begin(_state, _phase)
	if _current == null:
		_show_text("Nothing happens. It is suspiciously quiet.", [])
	else:
		_show_storylet(_current)
	_sync_debug()


func _show_storylet(storylet: HllStorylet) -> void:
	_current = storylet
	var text := storylet.render_text(_state)
	var echoes := HllNarrator.narrate(_state, _phase)
	if echoes != "":
		text += "\n\n[i]%s[/i]" % echoes
	var labels: Array[String] = []
	for c: Dictionary in storylet.choices:
		labels.append(String(c.get("label", "...")))
	_show_text(text, labels)


func _show_text(text: String, labels: Array[String]) -> void:
	_apply_phase_look()
	_narration.text = text
	_narration.visible_characters = 0
	_clear_choices()
	_choice_box.visible = false
	if labels.is_empty():
		labels = ["Next phase"]
	for i in labels.size():
		_add_choice(i, labels[i])
	if _typing:
		_typing.kill()
	var duration := maxf(0.2, float(_narration.get_total_character_count()) / CHARS_PER_SECOND)
	_typing = create_tween()
	_typing.tween_property(_narration, "visible_ratio", 1.0, duration)
	_typing.finished.connect(_reveal_choices)
	_pop(_panel)


func _finish_typing() -> void:
	if _typing and _typing.is_valid():
		_typing.kill()
	_narration.visible_ratio = 1.0
	_reveal_choices()


func _reveal_choices() -> void:
	if _choice_box.visible:
		return
	_choice_box.visible = true
	for i in _buttons.size():
		var b := _buttons[i]
		b.scale = Vector2.ZERO
		var t := create_tween()
		t.tween_interval(0.07 * i)
		t.tween_property(b, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(
			Tween.EASE_OUT
		)


func _on_choice(index: int) -> void:
	if _current == null or _current.choices.is_empty():
		_next_phase()
		return
	var storylet := _current
	var follow_up := _selector.apply_choice(_state, storylet, index)
	var next := _selector.find(follow_up) if follow_up != &"" else null
	_sync_debug()
	if next != null:
		_selector.fire(_state, next)
		_show_storylet(next)
		return
	# No follow-up: the chosen storylet ends here. Offer the next phase.
	_current = null
	var picked: String = storylet.choices[index].get("label", "")
	_show_text("[b]%s[/b]\n\nThe grown-ups notice nothing. Probably." % picked, [])


func _next_phase() -> void:
	_phase = Phase.next(_phase)
	if _phase == Phase.Id.RESULT:
		_phase = Phase.next(_phase)  # the result phase carries no storylets
	if _phase == Phase.Id.DAY:
		_state.day_index += 1
	_draw_storylet()


# --- ui ---------------------------------------------------------------------


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_bg)

	var root := HBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 16)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)
	margin.add_child(root)

	var stage := VBoxContainer.new()
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.add_theme_constant_override("separation", 12)
	root.add_child(stage)

	_phase_label = Label.new()
	_phase_label.add_theme_font_size_override("font_size", 34)
	stage.add_child(_phase_label)

	_panel = PanelContainer.new()
	_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.add_child(_panel)
	_narration = RichTextLabel.new()
	_narration.bbcode_enabled = true
	_narration.fit_content = false
	_narration.scroll_active = false
	_narration.add_theme_font_size_override("normal_font_size", 24)
	_narration.add_theme_font_size_override("italics_font_size", 20)
	_narration.add_theme_font_size_override("bold_font_size", 24)
	_panel.add_child(_narration)

	_choice_box = VBoxContainer.new()
	_choice_box.add_theme_constant_override("separation", 10)
	stage.add_child(_choice_box)

	root.add_child(_build_debug_panel())


func _build_debug_panel() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(300, 0)
	panel.add_theme_stylebox_override("panel", _box(Palette.UI_PANEL, Palette.INK))
	var box := VBoxContainer.new()
	panel.add_child(box)

	var title := Label.new()
	title.text = "Debug: qualities"
	title.add_theme_color_override("font_color", Palette.INK)
	box.add_child(title)

	for key in FLAG_KEYS:
		var check := CheckBox.new()
		check.text = String(key)
		check.add_theme_color_override("font_color", Palette.INK)
		check.toggled.connect(func(on: bool) -> void: _debug_set(key, on))
		box.add_child(check)
		_checks[key] = check
	for key in NUMBER_KEYS:
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = String(key)
		label.add_theme_color_override("font_color", Palette.INK)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var spin := SpinBox.new()
		spin.max_value = 100
		spin.value_changed.connect(func(value: float) -> void: _debug_set(key, value))
		row.add_child(spin)
		box.add_child(row)
		_spins[key] = spin

	var phase_row := HBoxContainer.new()
	for p: Phase.Id in Phase.ORDER:
		var b := Button.new()
		b.text = Phase.label(p).left(3)
		b.pressed.connect(func() -> void: _jump_phase(p))
		phase_row.add_child(b)
	box.add_child(phase_row)

	var redraw := Button.new()
	redraw.text = "Draw storylet for this phase"
	redraw.pressed.connect(_draw_storylet)
	box.add_child(redraw)
	var reseed := Button.new()
	reseed.text = "New random seed"
	reseed.pressed.connect(
		func() -> void:
			_state.rng_seed = randi()
			_sync_debug()
	)
	box.add_child(reseed)

	_eligible_label = Label.new()
	_eligible_label.add_theme_color_override("font_color", Palette.INK)
	_eligible_label.add_theme_font_size_override("font_size", 14)
	box.add_child(_eligible_label)
	_state_label = Label.new()
	_state_label.add_theme_color_override("font_color", Palette.INK_SOFT)
	_state_label.add_theme_font_size_override("font_size", 13)
	box.add_child(_state_label)
	return panel


func _add_choice(index: int, label: String) -> void:
	var b := Button.new()
	b.text = "%d. %s" % [index + 1, label]
	b.add_theme_font_size_override("font_size", 22)
	b.custom_minimum_size = Vector2(0, 52)
	var normal := _box(Palette.DAY_ACCENT, Palette.INK)
	var hover := _box(Palette.UI_HIGHLIGHT, Palette.INK)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", hover)
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(color_name, Palette.INK)
	b.resized.connect(func() -> void: b.pivot_offset = b.size / 2.0)
	b.mouse_entered.connect(func() -> void: _bounce(b, Vector2(1.04, 1.04)))
	b.mouse_exited.connect(func() -> void: _bounce(b, Vector2.ONE))
	b.pressed.connect(
		func() -> void:
			_squash(b)
			_on_choice(index)
	)
	_choice_box.add_child(b)
	_buttons.append(b)


func _clear_choices() -> void:
	for b in _buttons:
		b.queue_free()
	_buttons.clear()


func _apply_phase_look() -> void:
	var night := _phase == Phase.Id.NIGHT or _phase == Phase.Id.BEDTIME
	_bg.color = Palette.NIGHT_BG if night else Palette.DAY_BG
	var fill := Palette.UI_PANEL_NIGHT if night else Palette.UI_PANEL
	_panel.add_theme_stylebox_override("panel", _box(fill, Palette.INK, 24))
	var text_color := Palette.UI_TEXT_NIGHT if night else Palette.UI_TEXT
	for n in ["default_color", "font_selected_color"]:
		_narration.add_theme_color_override(n, text_color)
	_phase_label.add_theme_color_override(
		"font_color", Palette.NIGHT_GLOW if night else Palette.INK
	)
	_phase_label.text = "Day %d, %s" % [_state.day_index + 1, Phase.label(_phase)]


func _box(fill: Color, border: Color, margin: int = 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(int(Palette.OUTLINE_PX))
	s.set_corner_radius_all(18)
	s.set_content_margin_all(margin)
	return s


# --- juice ------------------------------------------------------------------


func _pop(node: Control) -> void:
	node.pivot_offset = node.size / 2.0
	node.scale = Vector2(0.96, 0.96)
	var t := create_tween()
	t.tween_property(node, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)


func _bounce(node: Control, target: Vector2) -> void:
	var t := create_tween()
	t.tween_property(node, "scale", target, 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(
		Tween.EASE_OUT
	)


func _squash(node: Control) -> void:
	node.scale = Vector2(1.15, 0.8)
	_bounce(node, Vector2.ONE)


# --- debug ------------------------------------------------------------------


func _debug_set(key: StringName, value: Variant) -> void:
	_state.set_q(key, value)
	_sync_debug()


func _jump_phase(p: Phase.Id) -> void:
	_phase = p
	_draw_storylet()


func _sync_debug() -> void:
	for key in FLAG_KEYS:
		(_checks[key] as CheckBox).set_pressed_no_signal(_state.has_flag(key))
	for key in NUMBER_KEYS:
		(_spins[key] as SpinBox).set_value_no_signal(float(_state.get_q(key, 0)))
	var lines: Array[String] = ["Eligible now (%s):" % Phase.label(_phase)]
	for s in _selector.eligible(_state, _phase):
		lines.append("  p%d %s" % [s.priority, s.id])
	_eligible_label.text = "\n".join(lines)
	_state_label.text = (
		"seed %d  day %d  journal %d\nnight_enemy: %s"
		% [
			_state.rng_seed,
			_state.day_index,
			_state.journal.size(),
			_state.get_q(&"night_enemy", "-")
		]
	)
