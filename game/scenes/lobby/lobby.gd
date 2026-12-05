class_name HllLobby
extends Control
## Lobby: type a name, host or join, watch babies bounce in, toggle ready, host presses Start.
##
## Demo: run this scene twice on one machine. The first instance clicks HOST, the second
## clicks JOIN with address 127.0.0.1. Uses the `Net` and `Session` autoloads when they
## exist, otherwise creates its own "Net" and "Session" children (same path on every peer).

signal game_started
signal back_pressed

const TILE_SIZE := Vector2(170, 210)

## Off for tests that run two lobbies in one process with their own Net and Session.
var use_autoloads: bool = true
var net: HllNet
var session: HllSession

var _name_edit: LineEdit
var _address_edit: LineEdit
var _port_edit: LineEdit
var _host_button: Button
var _join_button: Button
var _leave_button: Button
var _ready_button: Button
var _start_button: Button
var _back_button: Button
var _status: Label
var _connect_row: Control
var _tiles: Dictionary = {}
var _grid: HFlowContainer


func _ready() -> void:
	_resolve_net()
	_build_ui()
	net.peers_changed.connect(_refresh_peers)
	net.connection_failed.connect(_on_connection_failed)
	net.host_lost.connect(
		func() -> void: show_message("The host left the game. Back to the lobby.")
	)
	net.state_event.connect(_on_state_event)
	_refresh_peers()


## Shown in the status banner, e.g. after the host disappears.
func show_message(text: String) -> void:
	_status.text = text
	_status.pivot_offset = _status.size * 0.5
	_status.scale = Vector2(1.15, 1.15)
	create_tween().tween_property(_status, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK)
	_refresh_peers()


func _resolve_net() -> void:
	if use_autoloads:
		net = get_node_or_null("/root/Net")
		session = get_node_or_null("/root/Session")
	if net == null:
		net = HllNet.new()
		net.name = "Net"
		add_child(net)
	if session == null:
		session = HllSession.new()
		session.name = "Session"
		add_child(session)
	if session.net == null:
		session.setup(net)


# ---------------------------------------------------------------- UI building


func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Palette.DAY_BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 40)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 22)
	margin.add_child(column)

	var title := _label("HELL LET LOOSE", 64, Palette.DAY_ACCENT)
	title.add_theme_color_override("font_outline_color", Palette.INK)
	title.add_theme_constant_override("outline_size", 14)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	column.add_child(_connect_panel())
	_status = _label("Pick a name, then host or join.", 26, Palette.INK)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_status)

	var roster := _panel(Palette.UI_PANEL)
	roster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(roster)
	_grid = HFlowContainer.new()
	_grid.alignment = FlowContainer.ALIGNMENT_CENTER
	_grid.add_theme_constant_override("h_separation", 18)
	_grid.add_theme_constant_override("v_separation", 18)
	roster.add_child(_grid)
	column.add_child(_action_row())


func _connect_panel() -> Control:
	var panel := _panel(Palette.UI_PANEL)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	panel.add_child(row)
	_name_edit = _line_edit("Baby %d" % (randi() % 90 + 10), 240)
	_name_edit.max_length = HllNet.MAX_NAME_LENGTH
	row.add_child(_name_edit)
	_connect_row = HBoxContainer.new()
	_connect_row.add_theme_constant_override("separation", 14)
	row.add_child(_connect_row)
	_address_edit = _line_edit("127.0.0.1", 260)
	_connect_row.add_child(_address_edit)
	_port_edit = _line_edit(str(HllNet.DEFAULT_PORT), 130)
	_connect_row.add_child(_port_edit)
	_host_button = _button("HOST", Palette.DAY_ACCENT)
	_host_button.pressed.connect(_on_host_pressed)
	_connect_row.add_child(_host_button)
	_join_button = _button("JOIN", Palette.ONESIE[0])
	_join_button.pressed.connect(_on_join_pressed)
	_connect_row.add_child(_join_button)
	_leave_button = _button("LEAVE", Palette.MISS)
	_leave_button.pressed.connect(_on_leave_pressed)
	row.add_child(_leave_button)
	return panel


func _action_row() -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	_ready_button = _button("READY!", Palette.GOOD)
	_ready_button.toggle_mode = true
	_ready_button.toggled.connect(func(on: bool) -> void: net.set_ready(on))
	row.add_child(_ready_button)
	_start_button = _button("START", Palette.UI_HIGHLIGHT)
	_start_button.pressed.connect(_on_start_pressed)
	row.add_child(_start_button)
	_back_button = _button("BACK", Palette.DAY_SHADOW)
	_back_button.pressed.connect(_on_back_pressed)
	row.add_child(_back_button)
	return row


func _panel(fill: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_border_width_all(int(Palette.OUTLINE_PX))
	box.border_color = Palette.INK
	box.set_corner_radius_all(28)
	box.set_content_margin_all(22)
	box.shadow_color = Color(Palette.INK, 0.35)
	box.shadow_size = 0
	box.shadow_offset = Vector2(0, 8)
	box.shadow_size = 1
	panel.add_theme_stylebox_override("panel", box)
	return panel


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _line_edit(text: String, width: float) -> LineEdit:
	var edit := LineEdit.new()
	edit.text = text
	edit.custom_minimum_size = Vector2(width, 64)
	edit.add_theme_font_size_override("font_size", 28)
	edit.add_theme_color_override("font_color", Palette.INK)
	var box := StyleBoxFlat.new()
	box.bg_color = Color.WHITE
	box.set_border_width_all(int(Palette.OUTLINE_PX))
	box.border_color = Palette.INK
	box.set_corner_radius_all(16)
	box.set_content_margin_all(12)
	edit.add_theme_stylebox_override("normal", box)
	edit.add_theme_stylebox_override("focus", box)
	return edit


func _button(text: String, color: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(190, 70)
	button.add_theme_font_size_override("font_size", 32)
	button.add_theme_color_override("font_color", Palette.INK)
	button.add_theme_color_override("font_hover_color", Palette.INK)
	button.add_theme_color_override("font_pressed_color", Palette.INK)
	button.add_theme_color_override("font_hover_pressed_color", Palette.INK)
	button.add_theme_color_override("font_disabled_color", Color(Palette.INK, 0.4))
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var box := StyleBoxFlat.new()
		var shade := color
		if state == "hover" or state == "hover_pressed":
			shade = color.lightened(0.2)
		elif state == "pressed":
			shade = color.darkened(0.15)
		elif state == "disabled":
			shade = color.darkened(0.1).lerp(Color.GRAY, 0.6)
		box.bg_color = shade
		box.set_border_width_all(int(Palette.OUTLINE_PX))
		box.border_color = Palette.INK
		box.set_corner_radius_all(22)
		box.set_content_margin_all(10)
		box.shadow_color = Color(Palette.INK, 0.4)
		box.shadow_offset = Vector2(0, 0 if state == "pressed" else 6)
		box.shadow_size = 1
		button.add_theme_stylebox_override(state, box)
	button.button_down.connect(_squish.bind(button, 0.92))
	button.button_up.connect(_squish.bind(button, 1.0))
	button.mouse_entered.connect(_squish.bind(button, 1.06))
	button.mouse_exited.connect(_squish.bind(button, 1.0))
	button.resized.connect(func() -> void: button.pivot_offset = button.size * 0.5)
	return button


func _squish(button: Button, target: float) -> void:
	var tween := button.create_tween()
	tween.tween_property(button, "scale", Vector2.ONE * target, 0.12).set_trans(Tween.TRANS_BACK)


# ---------------------------------------------------------------- behavior


func _port() -> int:
	var text := _port_edit.text.strip_edges()
	return text.to_int() if text.is_valid_int() else -1


func _on_host_pressed() -> void:
	net.local_name = _name_edit.text
	var err: Error = net.host(_port())
	if err == OK:
		show_message("Hosting on port %d. Tell friends to join!" % _port())
	else:
		show_message("Could not host: %s" % error_string(err))


func _on_join_pressed() -> void:
	net.local_name = _name_edit.text
	var err: Error = net.join(_address_edit.text, _port())
	if err == OK:
		show_message("Connecting...")
	else:
		show_message("Could not join: %s" % error_string(err))


func _on_leave_pressed() -> void:
	net.leave()
	_ready_button.set_pressed_no_signal(false)
	show_message("You left the game.")


func _on_connection_failed() -> void:
	show_message("Could not reach the host. Check the address and port.")


func _on_back_pressed() -> void:
	net.leave()
	back_pressed.emit()


func _on_start_pressed() -> void:
	if not net.is_host():
		return
	if session != null:
		session.start()
	net.broadcast_event(&"start_game")


func _on_state_event(kind: StringName, _payload: Dictionary) -> void:
	if kind == &"start_game":
		game_started.emit()


func _refresh_peers() -> void:
	var online: bool = net.mode != HllNet.Mode.OFFLINE
	_connect_row.visible = not online
	_name_edit.editable = not online
	_leave_button.visible = online
	_ready_button.visible = online
	_start_button.visible = net.is_host()
	_start_button.disabled = not _others_ready()
	for id: int in _tiles.keys():
		if not net.peers.has(id):
			_remove_tile(id)
	for id: int in net.peers:
		_update_tile(id, net.peers[id])


## The host may start once every other player is ready (alone is fine too).
func _others_ready() -> bool:
	for id: int in net.peers:
		if id != HllNet.HOST_ID and not bool(net.peers[id]["ready"]):
			return false
	return true


func _update_tile(id: int, info: Dictionary) -> void:
	var is_new := not _tiles.has(id)
	if is_new:
		_tiles[id] = _make_tile()
		_grid.add_child(_tiles[id]["root"])
		_bounce_in(_tiles[id]["root"])
	var tile: Dictionary = _tiles[id]
	var color_index: int = int(info["color"])
	var badge: HllBabyBadge = tile["badge"]
	badge.onesie = Palette.ONESIE[color_index % Palette.ONESIE.size()]
	badge.skin = Palette.SKIN[color_index % Palette.SKIN.size()]
	badge.is_ready = bool(info["ready"])
	var suffix := " (host)" if id == HllNet.HOST_ID else ""
	suffix += " (you)" if id == net.local_id() else ""
	tile["name"].text = str(info["name"]) + suffix
	tile["state"].text = "READY!" if bool(info["ready"]) else "waiting..."
	tile["state"].add_theme_color_override(
		"font_color", Color("#1f9d63") if bool(info["ready"]) else Color(Palette.INK, 0.6)
	)


func _make_tile() -> Dictionary:
	var root := PanelContainer.new()
	root.custom_minimum_size = TILE_SIZE
	root.pivot_offset = TILE_SIZE * 0.5
	var box := StyleBoxFlat.new()
	box.bg_color = Color.WHITE
	box.set_border_width_all(int(Palette.OUTLINE_PX))
	box.border_color = Palette.INK
	box.set_corner_radius_all(24)
	box.set_content_margin_all(10)
	root.add_theme_stylebox_override("panel", box)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	root.add_child(column)
	var badge := HllBabyBadge.new()
	column.add_child(badge)
	var name_label := _label("", 24, Palette.INK)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(name_label)
	var state_label := _label("", 22, Palette.INK)
	state_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(state_label)
	return {"root": root, "badge": badge, "name": name_label, "state": state_label}


func _bounce_in(root: Control) -> void:
	root.scale = Vector2.ZERO
	var tween := root.create_tween()
	tween.tween_property(root, "scale", Vector2.ONE, 0.7).set_trans(Tween.TRANS_ELASTIC).set_ease(
		Tween.EASE_OUT
	)


func _remove_tile(id: int) -> void:
	var root: Control = _tiles[id]["root"]
	_tiles.erase(id)
	var tween := root.create_tween()
	tween.tween_property(root, "scale", Vector2.ZERO, 0.2).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_IN
	)
	tween.tween_callback(root.queue_free)
