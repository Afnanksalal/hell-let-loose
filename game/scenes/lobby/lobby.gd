class_name HllLobby
extends Control
## Lobby: type a name, host or join, watch babies bounce in, toggle ready, host presses Start.
##
## Demo: run this scene twice on one machine. The first instance clicks HOST, the second
## clicks JOIN with address 127.0.0.1. Uses the `Net` and `Session` autoloads when they
## exist, otherwise creates its own "Net" and "Session" children (same path on every peer).

signal game_started
signal back_pressed
## The host resumed a game from a checkpoint. The payload holds the saved items, which the
## game restores into its own item ledger.
signal resumed(checkpoint: Dictionary)

const TILE_SIZE := Vector2(160, 150)
const ROOM := "res://assets/environments/room_nursery_day.svg"

## Off for tests that run two lobbies in one process with their own Net and Session.
var use_autoloads: bool = true
var net: HllNet
var session: HllSession
## This player's own file (name, looks, unlocks). It is never sent to the host: only the
## name and looks the player presents in the lobby are.
var player_path: String = HllPlayerData.PATH
var player: HllPlayerData = HllPlayerData.new()
## Where a client writes the agreed progress when the host is lost, and where RESUME reads.
var checkpoint_path: String = HllCheckpoint.PATH
## What the last attempt to write the player file returned.
var profile_save_error: Error = OK

var _name_edit: LineEdit
var _address_edit: LineEdit
var _port_edit: LineEdit
var _host_button: Button
var _join_button: Button
var _leave_button: Button
var _resume_button: Button
var _resumed: bool = false
var _ready_button: Button
var _start_button: Button
var _back_button: Button
var _look_button: Button
var _customize: HllCustomize = null
var _status: Label
var _connect_row: Control
var _tiles: Dictionary = {}
var _grid: HFlowContainer


func _ready() -> void:
	if theme == null:
		theme = HllUi.THEME
	player = HllPlayerData.load_or_default(player_path)
	_resolve_net()
	_build_ui()
	net.peers_changed.connect(_refresh_peers)
	net.connection_failed.connect(_on_connection_failed)
	net.host_lost.connect(_on_host_lost)
	net.join_refused.connect(show_message)
	net.action_rejected.connect(_on_action_rejected)
	net.lobby_state_changed.connect(func(_state: int) -> void: _refresh_peers())
	net.state_event.connect(_on_state_event)
	_refresh_peers()
	_host_button.grab_focus.call_deferred()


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
	net.checkpoint_path = checkpoint_path


# ---------------------------------------------------------------- UI building


func _build_ui() -> void:
	var bg := TextureRect.new()
	bg.texture = HllHouseArt.texture(ROOM)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.modulate = Color(0.85, 0.8, 0.9)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 10)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)

	var header := HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 14)
	header.add_child(HllUi.icon("players", 48.0))
	header.add_child(HllUi.label("LOBBY", 48, Palette.DAY_ACCENT, 12))
	column.add_child(header)
	column.add_child(_connect_panel())
	_status = _label("Pick a name, then host or join.", 22, Palette.INK)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_status)

	var roster := _panel(-14.0)
	roster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(roster)
	_grid = HFlowContainer.new()
	_grid.alignment = FlowContainer.ALIGNMENT_CENTER
	_grid.add_theme_constant_override("h_separation", 18)
	_grid.add_theme_constant_override("v_separation", 18)
	roster.add_child(_grid)
	column.add_child(_action_row())


func _connect_panel() -> Control:
	var panel := _panel()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	panel.add_child(row)
	_name_edit = _line_edit(_starting_name(), 240)
	_name_edit.max_length = HllNet.MAX_NAME_LENGTH
	row.add_child(_name_edit)
	_connect_row = HBoxContainer.new()
	_connect_row.add_theme_constant_override("separation", 14)
	row.add_child(_connect_row)
	_address_edit = _line_edit("127.0.0.1", 260)
	_connect_row.add_child(_address_edit)
	_port_edit = _line_edit(str(HllNet.DEFAULT_PORT), 130)
	_connect_row.add_child(_port_edit)
	_host_button = _button("HOST", Palette.DAY_ACCENT, "play")
	_host_button.pressed.connect(_on_host_pressed)
	_connect_row.add_child(_host_button)
	_join_button = _button("JOIN", Palette.ONESIE[0], "players")
	_join_button.pressed.connect(_on_join_pressed)
	_connect_row.add_child(_join_button)
	_resume_button = _button("RESUME", Palette.UI_HIGHLIGHT, "heart")
	_resume_button.pressed.connect(_on_resume_pressed)
	_connect_row.add_child(_resume_button)
	_leave_button = _button("LEAVE", Palette.MISS, "back")
	_leave_button.pressed.connect(_on_leave_pressed)
	row.add_child(_leave_button)
	return panel


func _action_row() -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	_ready_button = _button("READY!", Palette.GOOD, "heart")
	_ready_button.toggle_mode = true
	_ready_button.toggled.connect(func(on: bool) -> void: net.set_ready(on))
	row.add_child(_ready_button)
	_start_button = _button("START", Palette.UI_HIGHLIGHT, "play")
	_start_button.pressed.connect(_on_start_pressed)
	row.add_child(_start_button)
	_look_button = _button(HllContent.ui_text("lobby.dress_up"), Palette.DAY_ACCENT, "heart")
	_look_button.focus_mode = Control.FOCUS_ALL
	_look_button.pressed.connect(_on_dress_up_pressed)
	row.add_child(_look_button)
	_back_button = _button("BACK", Palette.DAY_SHADOW, "back")
	_back_button.pressed.connect(_on_back_pressed)
	row.add_child(_back_button)
	return row


func _panel(pad: float = -10.0) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HllUi.panel_box(false, pad))
	return panel


func _label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_constant_override("outline_size", 0)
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


func _button(text: String, color: Color, icon_name: String = "") -> Button:
	return HllUi.button(text, color, Vector2(190, 60), icon_name)


# ---------------------------------------------------------------- behavior


func _port() -> int:
	var text := _port_edit.text.strip_edges()
	return text.to_int() if text.is_valid_int() else -1


func _on_host_pressed() -> void:
	_present_player()
	var err: Error = net.host(_port())
	if err == OK:
		show_message("Hosting on port %d. Tell friends to join!" % _port())
	else:
		show_message("Could not host: %s" % error_string(err))


func _on_join_pressed() -> void:
	_present_player()
	var err: Error = net.join(_address_edit.text, _port())
	if err == OK:
		show_message("Connecting...")
	else:
		show_message("Could not join: %s" % error_string(err))


func _on_leave_pressed() -> void:
	net.leave()
	_ready_button.set_pressed_no_signal(false)
	show_message("You left the game.")


## The name and looks this player presents. The player's own file is saved with them.
func _present_player() -> void:
	var shown := _name_edit.text.strip_edges()
	player.display_name = (shown if not shown.is_empty() else HllPlayerData.DEFAULT_NAME).substr(
		0, HllPlayerData.MAX_NAME_LENGTH
	)
	net.local_name = player.display_name
	net.local_look = player.look.to_wire()
	profile_save_error = player.save(player_path)


func _starting_name() -> String:
	if player.display_name != HllPlayerData.DEFAULT_NAME:
		return player.display_name
	return "Baby %d" % (randi() % 90 + 10)


func _on_resume_pressed() -> void:
	var loaded := HllCheckpoint.load_result(checkpoint_path)
	if not loaded.ok():
		show_message("The saved game cannot be used: %s" % loaded.message)
		return
	_present_player()
	var err: Error = net.host(_port())
	if err != OK:
		show_message("Could not host: %s" % error_string(err))
		return
	var problem := HllCheckpoint.apply_to_host(loaded.payload, net, session)
	if not problem.is_empty():
		net.leave()
		show_message("The saved game cannot be used: %s" % problem)
		return
	net.allow_late_join = true
	_resumed = true
	show_message("Hosting the saved game on port %d. Friends can join again." % _port())
	resumed.emit(loaded.payload)


func _on_host_lost() -> void:
	_resumed = false
	var saved := not checkpoint_path.is_empty() and HllCheckpoint.exists(checkpoint_path)
	show_message(
		(
			HllSession.HOST_LOST_MESSAGE
			+ (" Your progress was saved. Press RESUME to host it." if saved else "")
		)
	)


func _on_action_rejected(kind: StringName, reason: String) -> void:
	if kind == &"ready" or kind == &"look":
		show_message(reason)


func _on_connection_failed() -> void:
	show_message("Could not reach the host. Check the address and port.")


## Opens the customization screen over the lobby. A look chosen there is saved to the player's
## own file and presented to the host, which checks it like any other.
func _on_dress_up_pressed() -> void:
	if _customize != null:
		return
	_customize = (load("res://game/scenes/customize/customize.tscn") as PackedScene).instantiate()
	_customize.player = player
	_customize.player_path = player_path
	_customize.finished.connect(_on_look_finished)
	_customize.cancelled.connect(_close_customize)
	add_child(_customize)


func _on_look_finished(look: HllLook) -> void:
	net.local_look = look.to_wire()
	if net.mode != HllNet.Mode.OFFLINE:
		net.request_action(HllNet.LOOK_KIND, net.local_look)
	profile_save_error = _customize.save_error if _customize != null else OK
	_close_customize()
	show_message("Your baby looks great.")


func _close_customize() -> void:
	if _customize != null:
		_customize.queue_free()
		_customize = null
	if _look_button != null:
		_look_button.grab_focus()


func _on_back_pressed() -> void:
	net.leave()
	back_pressed.emit()


func _on_start_pressed() -> void:
	if not net.is_host():
		return
	if _resumed:
		if not _others_ready():
			show_message("Everyone must be ready.")
			return
	else:
		var reason := net.can_begin()
		if not reason.is_empty():
			show_message(reason)
			return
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
	_resume_button.visible = (not online and HllCheckpoint.exists(checkpoint_path) and not _resumed)
	_start_button.disabled = (
		not _others_ready() or (net.is_host() and not _resumed and not net.can_begin().is_empty())
	)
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
	var badge: HllBabyBadge = tile["badge"]
	var parsed := HllLook.parse(info.get("look"))
	badge.look = parsed.look if parsed.ok() else HllLook.default_look()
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
	root.add_theme_stylebox_override("panel", HllUi.panel_box(false, -18.0))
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
