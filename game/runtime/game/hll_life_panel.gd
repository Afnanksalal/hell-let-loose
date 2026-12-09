class_name HllLifePanel
extends Control
## A small modal panel of rows (D228): a title, a status line, one toggle button per row, a
## message line and the action buttons. The sticker stand and the crafting table are built on
## it. A row that cannot be used now is dimmed, not disabled, so it stays focusable and says
## why. Up and down walk every button and wrap; cancel closes the panel. Every text it shows is
## a catalogue entry or a name the content holds.

signal row_pressed(id: String)
signal action_pressed(id: String)
signal closed

var _title: Label
var _status: Label
var _message: Label
var _rows_box: VBoxContainer
var _actions_box: HBoxContainer
var _rows: Dictionary = {}
var _actions: Dictionary = {}
var _order: Array[String] = []


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(Palette.INK, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HllUi.panel_box(false, 2.0))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(780, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	panel.add_child(column)
	_title = HllUi.label("", 32, Palette.DAY_ACCENT, 10)
	column.add_child(_title)
	_status = _plain(20)
	column.add_child(_status)
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 6)
	column.add_child(_rows_box)
	_message = _plain(20)
	_message.custom_minimum_size = Vector2(740, 30)
	column.add_child(_message)
	_actions_box = HBoxContainer.new()
	_actions_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_actions_box.add_theme_constant_override("separation", 16)
	column.add_child(_actions_box)


func set_title(text: String) -> void:
	_title.text = text


func set_status(text: String) -> void:
	_status.text = text


func status() -> String:
	return _status.text


func say(text: String) -> void:
	_message.text = text


func message() -> String:
	return _message.text


## Replaces the rows: each {id, text, on, ready, why} (`why` is said when a dimmed row is
## pressed or focused). The focus stays on the row it was on when that row is still there.
func set_rows(rows: Array[Dictionary]) -> void:
	var focused := ""
	for id: String in _rows:
		if (_rows[id] as Button).has_focus():
			focused = id
	for child in _rows_box.get_children():
		child.visible = false
		child.queue_free()
	_rows.clear()
	for row in rows:
		var button := Button.new()
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_ALL
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.custom_minimum_size = Vector2(740, 46)
		button.add_theme_font_size_override("font_size", 20)
		button.text = String(row["text"])
		var icon: Texture2D = row.get("icon") as Texture2D
		if icon != null:
			button.icon = icon
			button.expand_icon = true
			button.add_theme_constant_override("icon_max_width", 40)
		button.set_pressed_no_signal(bool(row.get("on", false)))
		var ready := bool(row.get("ready", true))
		button.modulate = Color.WHITE if ready else Color(1, 1, 1, 0.55)
		var id := String(row["id"])
		button.pressed.connect(_on_row.bind(id, ready, String(row.get("why", ""))))
		_rows_box.add_child(button)
		_rows[id] = button
	_wire()
	if _rows.has(focused) and is_inside_tree():
		(_rows[focused] as Button).grab_focus()


## Sets the action buttons, in order: [{id, text}]. The last one closes the panel.
func set_actions(actions: Array[Dictionary]) -> void:
	for child in _actions_box.get_children():
		child.visible = false
		child.queue_free()
	_actions.clear()
	for i in actions.size():
		var id := String(actions[i]["id"])
		var button := HllUi.button(
			String(actions[i]["text"]), Palette.UI_HIGHLIGHT, Vector2(220, 52)
		)
		if i == actions.size() - 1:
			button.pressed.connect(closed.emit)
		else:
			button.pressed.connect(action_pressed.emit.bind(id))
		_actions_box.add_child(button)
		_actions[id] = button
	_wire()


func row_button(id: String) -> Button:
	return _rows.get(id) as Button


func action_button(id: String) -> Button:
	return _actions.get(id) as Button


## Gives the focus to the first row, or to the first action when there is no row.
func focus_first() -> void:
	if not is_inside_tree():
		return
	var target: Control = null
	for id: String in _order:
		target = _control(id)
		break
	if target != null:
		target.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		closed.emit()


func _on_row(id: String, ready: bool, why: String) -> void:
	if not ready:
		say(why)
		var button := _rows.get(id) as Button
		if button != null:
			button.set_pressed_no_signal(not button.button_pressed)
		return
	row_pressed.emit(id)


func _control(id: String) -> Control:
	if _rows.has(id):
		return _rows[id]
	return _actions.get(id.trim_prefix("@")) as Control


## Up and down walk the rows and then the actions, and wrap; left and right walk the actions.
func _wire() -> void:
	_order.clear()
	for id: String in _rows:
		_order.append(id)
	for id: String in _actions:
		_order.append("@" + id)
	var count := _order.size()
	for i in count:
		var control := _control(_order[i])
		var above := _control(_order[posmod(i - 1, count)])
		var below := _control(_order[(i + 1) % count])
		control.focus_neighbor_top = control.get_path_to(above)
		control.focus_neighbor_bottom = control.get_path_to(below)
		control.focus_previous = control.focus_neighbor_top
		control.focus_next = control.focus_neighbor_bottom
		if _order[i].begins_with("@"):
			control.focus_neighbor_left = control.focus_neighbor_top
			control.focus_neighbor_right = control.focus_neighbor_bottom


func _plain(font_size: int) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palette.INK)
	label.add_theme_constant_override("outline_size", 0)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label
