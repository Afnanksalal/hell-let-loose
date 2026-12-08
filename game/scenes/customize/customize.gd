class_name HllCustomize
extends Control
## Character customization: a preview, one row of choices per slot, colour swatches and a
## message line that says why a choice is not available. Everything can be reached and
## chosen with the keyboard or a controller: each row is a line of focusable buttons, up and
## down move between rows, left and right along a row, accept chooses and cancel leaves.
##
## A choice that does not fit the rest of the character is not hidden and not disabled
## (a disabled button cannot take focus, so its reason could never be read). It is dimmed,
## it names its reason as soon as it is focused or pressed, and the character stays as it
## was.
##
## Open with `open` (or let `_ready` load the player's own file). `finished` carries the
## look that was saved to the player's file; `cancelled` leaves the file alone.

signal finished(look: HllLook)
signal cancelled

const PREVIEW_SCALE: float = 1.25
const SWATCH_SIZE: Vector2 = Vector2(56, 56)
const OPTION_SIZE: Vector2 = Vector2(150, 52)
const REPLAY_SEC: float = 1.2
const ROOM: String = "res://assets/environments/room_nursery_day.svg"

var composer: HllComposer = null
var player: HllPlayerData = null
var player_path: String = HllPlayerData.PATH
## The character being edited. It becomes the player's look only when `done` succeeds.
var look: HllLook = HllLook.default_look()
## What the last `done` got back from writing the player file.
var save_error: Error = OK
## Seeded by tests; randomised in play.
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _opened: HllLook = HllLook.default_look()
var _view: HllCharacterView
var _feedback: Label
var _focus_rows: Array[Array] = []
var _options: Dictionary = {}
var _swatches: Dictionary = {}
var _pose_buttons: Dictionary = {}
var _stage: Control
var _built: bool = false
var _repaired: bool = false


func _ready() -> void:
	if theme == null:
		theme = HllUi.THEME
	if composer == null:
		composer = HllComposer.new()
	if player == null:
		player = HllPlayerData.load_or_default(player_path)
	rng.randomize()
	_begin(player.look)
	_build()
	_refresh()
	_say_repaired()
	_focus_first.call_deferred()


func _process(_delta: float) -> void:
	if _view == null or _view.pose_id in [HllPose.IDLE, HllPose.MOVE]:
		return
	if _view.elapsed > REPLAY_SEC:
		_view.set_pose(_view.pose_id)


## Starts from `p_player`'s look. A look that names parts this build does not have is
## repaired for the picker, and the screen says so.
func open(p_player: HllPlayerData, path: String = HllPlayerData.PATH) -> void:
	player = p_player
	player_path = path
	if composer == null:
		composer = HllComposer.new()
	_begin(player.look)
	if _built:
		_refresh()
		_say_repaired()


## Chooses `part_id` for `slot` (an empty id takes an optional part off). Returns an empty
## string when the character changed, or the reason it did not.
func select(slot: StringName, part_id: StringName) -> String:
	var reason := _refusal(slot, part_id)
	if not reason.is_empty():
		_say(reason)
		return reason
	look = look.with_part(slot, part_id)
	_refresh()
	_say(_chosen_text(slot, part_id))
	return ""


## Chooses colour `index` of `role`. Returns an empty string or the reason it was refused.
func select_color(role: StringName, index: int) -> String:
	if not HllLookColors.ROLES.has(role) or index < 0 or index >= HllLookColors.count(role):
		var reason := "That colour does not exist."
		_say(reason)
		return reason
	look = look.with_color(role, index)
	_refresh()
	_say("%s colour %d." % [_role_title(role), index + 1])
	return ""


## Gives the character a random allowed look.
func surprise() -> void:
	look = composer.random_look(rng)
	_refresh()
	_say("A new look. Keep it, or change anything you like.")


## Puts the character back as it was when the screen opened.
func reset() -> void:
	look = _opened.copy()
	_refresh()
	_say("Back to the saved character.")


## Saves the character to the player's file and leaves. Returns the write result; on an
## error the screen stays open and says so.
func done() -> Error:
	var checked := composer.check(look)
	if not checked.ok():
		_say(checked.first_message())
		return ERR_INVALID_DATA
	player.look = look.copy()
	save_error = player.save(player_path)
	if save_error != OK:
		_say("Could not save your character: %s" % error_string(save_error))
		return save_error
	finished.emit(look.copy())
	return OK


func cancel() -> void:
	cancelled.emit()


## The message line.
func feedback() -> String:
	return _feedback.text if _feedback != null else ""


## The button of a part choice (an empty id is the "none" choice), or null.
func option_button(slot: StringName, part_id: StringName) -> Button:
	return _options.get("%s:%s" % [slot, part_id]) as Button


func swatch_button(role: StringName, index: int) -> Button:
	return _swatches.get("%s:%d" % [role, index]) as Button


func pose_button(pose: StringName) -> Button:
	return _pose_buttons.get(pose) as Button


## The character view, so a test can read what is drawn.
func preview() -> HllCharacterView:
	return _view


## Rows of focusable controls, top to bottom. Each row is ordered left to right.
func focus_rows() -> Array[Array]:
	return _focus_rows


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		cancel()


# --- state --------------------------------------------------------------------------


func _begin(from: HllLook) -> void:
	var built := composer.build_safe(from)
	look = built.plan.look.copy() if not built.plan.is_empty() else HllLook.default_look()
	_opened = look.copy()
	_repaired = not built.repairs.is_empty()


func _say_repaired() -> void:
	if _repaired:
		_say("Some parts of your saved character are gone, so they were replaced.")


func _refusal(slot: StringName, part_id: StringName) -> String:
	if not HllPart.SLOTS.has(slot):
		return "There is nowhere to wear that."
	if part_id == &"":
		if HllPart.REQUIRED_SLOTS.has(slot):
			return "A character needs its %s." % slot
		for problem in composer.check(look.with_part(slot, &"")).problems:
			if problem.code in [HllComposer.Code.BLOCKED, HllComposer.Code.MISSING_REQUIREMENT]:
				return problem.message
		return ""
	return composer.check_equip(look, slot, part_id).first_message()


func _chosen_text(slot: StringName, part_id: StringName) -> String:
	if part_id == &"":
		return "%s taken off." % _slot_title(slot)
	var part := composer.part_of(part_id)
	return "%s chosen." % (_label_of(part) if part != null else String(part_id))


func _slot_title(slot: StringName) -> String:
	return HllContent.ui_text("customize.slot.%s" % slot)


func _role_title(role: StringName) -> String:
	return HllContent.ui_text("customize.role.%s" % role)


func _say(text: String) -> void:
	if _feedback != null:
		_feedback.text = text


func _label_of(part: HllPart) -> String:
	return HllContent.locale().text(
		HllRegistry.loc_key(HllIdentityCatalog.KIND_PART, part.id, "name"), part.display_name
	)


# --- building -----------------------------------------------------------------------


func _build() -> void:
	var background := TextureRect.new()
	background.texture = HllHouseArt.texture(ROOM)
	background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	background.stretch_mode = TextureRect.STRETCH_SCALE
	background.modulate = Color(0.85, 0.8, 0.9)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	add_child(margin)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	margin.add_child(columns)
	columns.add_child(_preview_panel())
	columns.add_child(_choices_panel())
	_wire_focus()
	_built = true


func _preview_panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HllUi.panel_box(false, -14.0))
	panel.custom_minimum_size = Vector2(380, 0)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)
	column.add_child(HllUi.label(HllContent.ui_text("customize.title"), 36, Palette.DAY_ACCENT, 10))
	_stage = Control.new()
	_stage.custom_minimum_size = Vector2(340, 340)
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_stage)
	_view = HllCharacterView.new(composer)
	_view.scale = Vector2.ONE * PREVIEW_SCALE
	_stage.add_child(_view)
	_stage.resized.connect(_center_preview)
	_center_preview()
	var poses := HBoxContainer.new()
	poses.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(poses)
	var pose_row: Array[Control] = []
	for pose in [HllPose.IDLE, HllPose.MOVE, HllPose.INTERACT, HllPose.ATTACK]:
		var button := _small_button(HllContent.ui_text("customize.pose.%s" % pose))
		button.toggle_mode = true
		button.pressed.connect(_on_pose_pressed.bind(pose))
		poses.add_child(button)
		_pose_buttons[pose] = button
		pose_row.append(button)
	_focus_rows.append(pose_row)
	return panel


func _choices_panel() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", HllUi.panel_box(false, -14.0))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 10)
	scroll.add_child(rows)
	for slot in HllPart.SLOTS:
		rows.add_child(_slot_row(slot))
	for role in HllLookColors.ROLES:
		rows.add_child(_color_row(role))
	_feedback = Label.new()
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_feedback.custom_minimum_size = Vector2(0, 56)
	_feedback.add_theme_font_size_override("font_size", 22)
	_feedback.add_theme_color_override("font_color", Palette.INK)
	column.add_child(_feedback)
	column.add_child(_action_row())
	return panel


func _slot_row(slot: StringName) -> Control:
	var box := VBoxContainer.new()
	box.add_child(HllUi.label(_slot_title(slot), 26, Palette.INK, 0))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 8)
	box.add_child(flow)
	var row: Array[Control] = []
	if not HllPart.REQUIRED_SLOTS.has(slot):
		var none := _option_button(HllContent.ui_text("customize.none"), slot, &"")
		flow.add_child(none)
		row.append(none)
	for part in composer.parts_in_slot(slot):
		var button := _option_button(_label_of(part), slot, part.id)
		flow.add_child(button)
		row.append(button)
	if not row.is_empty():
		_focus_rows.append(row)
	return box


func _option_button(text: String, slot: StringName, part_id: StringName) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.custom_minimum_size = OPTION_SIZE
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(_on_option_pressed.bind(slot, part_id))
	button.focus_entered.connect(_on_option_focused.bind(slot, part_id))
	_options["%s:%s" % [slot, part_id]] = button
	return button


func _color_row(role: StringName) -> Control:
	var box := VBoxContainer.new()
	box.add_child(HllUi.label(_role_title(role), 26, Palette.INK, 0))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 8)
	box.add_child(flow)
	var row: Array[Control] = []
	for index in HllLookColors.count(role):
		var button := Button.new()
		button.toggle_mode = true
		button.custom_minimum_size = SWATCH_SIZE
		button.focus_mode = Control.FOCUS_ALL
		button.tooltip_text = "%s %d" % [_role_title(role), index + 1]
		var fill := HllLookColors.color(role, index)
		for state: String in ["normal", "hover", "pressed", "focus"]:
			button.add_theme_stylebox_override(state, _swatch_box(fill, state))
		button.pressed.connect(_on_swatch_pressed.bind(role, index))
		flow.add_child(button)
		_swatches["%s:%d" % [role, index]] = button
		row.append(button)
	_focus_rows.append(row)
	return box


func _swatch_box(fill: Color, state: String) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(14)
	var selected := state in ["pressed", "focus"]
	box.set_border_width_all(6 if selected else 3)
	box.border_color = Palette.UI_HIGHLIGHT if state == "focus" else Palette.INK
	return box


func _action_row() -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	var actions: Array[Control] = []
	for entry: Array in [
		[HllContent.ui_text("customize.done"), Palette.GOOD, done],
		[HllContent.ui_text("customize.surprise"), Palette.DAY_ACCENT, surprise],
		[HllContent.ui_text("customize.reset"), Palette.UI_HIGHLIGHT, reset],
		[HllContent.ui_text("customize.back"), Palette.DAY_SHADOW, cancel],
	]:
		var button := HllUi.button(entry[0], entry[1], Vector2(180, 56))
		button.focus_mode = Control.FOCUS_ALL
		button.pressed.connect(entry[2])
		row.add_child(button)
		actions.append(button)
	_focus_rows.append(actions)
	return row


func _small_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(84, 44)
	button.focus_mode = Control.FOCUS_ALL
	return button


func _center_preview() -> void:
	if _view != null and _stage != null:
		_view.position = _stage.size * 0.5


## Explicit focus neighbours: left and right wrap along a row, up and down go to the same
## position (or the last one) of the next row and wrap from the last row to the first.
func _wire_focus() -> void:
	var flat: Array[Control] = []
	for row: Array in _focus_rows:
		for control: Control in row:
			flat.append(control)
	var at := 0
	for r in _focus_rows.size():
		var row: Array = _focus_rows[r]
		var above: Array = _focus_rows[posmod(r - 1, _focus_rows.size())]
		var below: Array = _focus_rows[(r + 1) % _focus_rows.size()]
		for c in row.size():
			var control: Control = row[c]
			control.focus_neighbor_left = control.get_path_to(row[posmod(c - 1, row.size())])
			control.focus_neighbor_right = control.get_path_to(row[(c + 1) % row.size()])
			control.focus_neighbor_top = control.get_path_to(above[mini(c, above.size() - 1)])
			control.focus_neighbor_bottom = control.get_path_to(below[mini(c, below.size() - 1)])
			# Tab walks every control in reading order, so no row is skipped.
			control.focus_next = control.get_path_to(flat[(at + 1) % flat.size()])
			control.focus_previous = control.get_path_to(flat[posmod(at - 1, flat.size())])
			at += 1


func _focus_first() -> void:
	var target := option_button(HllPart.SLOT_BODY, look.part_id(HllPart.SLOT_BODY))
	if target != null and target.is_inside_tree():
		target.grab_focus()


# --- refresh ------------------------------------------------------------------------


func _refresh() -> void:
	if _view != null:
		var elapsed := _view.elapsed
		_view.show_look(look)
		_view.elapsed = elapsed
	if not _built:
		return
	for slot in HllPart.SLOTS:
		for option in composer.options(look, slot):
			var key := "%s:%s" % [slot, option.part.id if option.part != null else &""]
			var button: Button = _options.get(key)
			if button == null:
				continue
			button.set_pressed_no_signal(option.selected)
			button.modulate = Color.WHITE if option.available else Color(1, 1, 1, 0.5)
			button.tooltip_text = option.reason
			button.set_meta(&"reason", option.reason)
	for role in HllLookColors.ROLES:
		for index in HllLookColors.count(role):
			var swatch: Button = _swatches.get("%s:%d" % [role, index])
			if swatch != null:
				swatch.set_pressed_no_signal(int(look.colors.get(role, 0)) == index)
	for pose: StringName in _pose_buttons:
		(_pose_buttons[pose] as Button).set_pressed_no_signal(pose == _view.pose_id)


# --- signals ------------------------------------------------------------------------


func _on_option_pressed(slot: StringName, part_id: StringName) -> void:
	select(slot, part_id)


func _on_option_focused(slot: StringName, part_id: StringName) -> void:
	var reason := _refusal(slot, part_id)
	if not reason.is_empty():
		_say(reason)


func _on_swatch_pressed(role: StringName, index: int) -> void:
	select_color(role, index)


func _on_pose_pressed(pose: StringName) -> void:
	_view.set_pose(pose)
	_refresh()
