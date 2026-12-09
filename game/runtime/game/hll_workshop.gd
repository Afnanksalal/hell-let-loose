class_name HllWorkshop
extends Control
## Where the household spends what the nights paid (D080): one row per upgrade, the balances
## on top. It only shows and asks: pressing a row sends `buy_requested` and the game puts the
## request to the host (HllGrowthFront.buy). A row that cannot be bought is dimmed, not
## disabled, so it stays focusable and says why when it is pressed or focused. Everything is
## reachable with the keyboard or a controller; cancel closes it.
##
## All text is a catalogue entry (`workshop.*`), so a language only needs its own file.

signal buy_requested(upgrade_id: StringName)
signal closed

var data: HllProgressData = HllProgressData.load_default()

var _progress: HllCampaignProgress = HllCampaignProgress.new()
var _rows: Dictionary = {}
var _balances: Label
var _message: Label
var _cost: Label
var _done: Button
var _column: VBoxContainer
var _built: bool = false
var _music_before: StringName = &""


## Shows the shop for `progress` (the household's resources and upgrades).
func show_shop(progress: HllCampaignProgress) -> void:
	_start_music()
	_progress = progress
	if not _built:
		_build()
	refresh(progress)
	_focus_first.call_deferred()


## The shop has its own theme; the music that played before comes back when it closes.
func _start_music() -> void:
	var audio := get_node_or_null("/root/Audio") as HllAudio
	if audio == null or audio.current_music == &"shop_theme":
		return
	_music_before = audio.current_music
	audio.play_cue(&"shop", 0.6)


func _exit_tree() -> void:
	var audio := get_node_or_null("/root/Audio") as HllAudio
	if audio != null and _music_before != &"" and audio.current_music == &"shop_theme":
		audio.request_music(_music_before, 0.6)


## Updates the balances and the rows after something was bought or the host's state changed.
func refresh(progress: HllCampaignProgress) -> void:
	_progress = progress
	if not _built:
		return
	var parts: Array[String] = []
	for resource in data.resources_owned_by(HllProgressData.OWNER_CAMPAIGN):
		parts.append(
			(
				HllContent.ui_text("workshop.balance")
				% [_resource_name(resource), progress.balance(resource)]
			)
		)
	_balances.text = "   ".join(parts)
	for upgrade_id: StringName in _rows:
		var row: Button = _rows[upgrade_id]
		var reason := reason_not_to_buy(upgrade_id)
		row.text = _upgrade_text(upgrade_id)
		row.modulate = Color.WHITE if reason.is_empty() else Color(1, 1, 1, 0.55)
		row.set_pressed_no_signal(progress.owns_upgrade(upgrade_id))
		row.set_meta(&"reason", reason)


## Why `upgrade_id` cannot be bought now, or "" when it can.
func reason_not_to_buy(upgrade_id: StringName) -> String:
	if _progress.owns_upgrade(upgrade_id):
		return HllContent.ui_text("workshop.owned")
	var entry := data.upgrade(upgrade_id)
	for required: StringName in entry.get("requires", []):
		if not _progress.owns_upgrade(required):
			return HllContent.ui_text("workshop.needs") % _upgrade_title(required)
	var cost: Dictionary = entry.get("cost", {})
	for resource: StringName in cost:
		if _progress.balance(resource) < int(cost[resource]):
			return HllContent.ui_text("workshop.short") % _resource_name(resource)
	return ""


## The row button of an upgrade (for tests and the shot tour), or null.
func row_button(upgrade_id: StringName) -> Button:
	return _rows.get(upgrade_id) as Button


func done_button() -> Button:
	return _done


## The message line.
func message() -> String:
	return _message.text if _message != null else ""


## Says something on the message line (the game reports the host's answer here).
func say(text: String) -> void:
	if _message != null:
		_message.text = text


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and is_visible_in_tree():
		get_viewport().set_input_as_handled()
		closed.emit()


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(Palette.INK, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HllUi.panel_box(false, 2.0))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(760, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 10)
	panel.add_child(_column)
	_column.add_child(HllUi.label(HllContent.ui_text("workshop.title"), 34, Palette.DAY_ACCENT, 10))
	_balances = _plain("", 22)
	_column.add_child(_balances)
	var ids := data.upgrade_ids()
	if ids.is_empty():
		_column.add_child(_plain(HllContent.ui_text("workshop.nothing"), 22))
	for upgrade_id in ids:
		var row := Button.new()
		row.toggle_mode = true
		row.focus_mode = Control.FOCUS_ALL
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.custom_minimum_size = Vector2(720, 64)
		row.add_theme_font_size_override("font_size", 22)
		row.icon = HllUi.icon_texture(String(upgrade_id))
		row.expand_icon = true
		row.add_theme_constant_override("icon_max_width", 44)
		row.pressed.connect(_on_row_pressed.bind(upgrade_id))
		row.focus_entered.connect(_on_row_focused.bind(upgrade_id))
		_column.add_child(row)
		_rows[upgrade_id] = row
	_cost = _plain("", 22)
	_column.add_child(_cost)
	_message = _plain("", 22)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.custom_minimum_size = Vector2(720, 34)
	_column.add_child(_message)
	_done = HllUi.button(
		HllContent.ui_text("workshop.done"), Palette.UI_HIGHLIGHT, Vector2(240, 56)
	)
	_done.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_done.pressed.connect(closed.emit)
	_column.add_child(_done)
	_wire_focus()
	_built = true


## Up and down walk the rows and the DONE button and wrap around.
func _wire_focus() -> void:
	var order: Array[Control] = []
	for upgrade_id: StringName in data.upgrade_ids():
		order.append(_rows[upgrade_id])
	order.append(_done)
	for i in order.size():
		var control := order[i]
		var above := order[posmod(i - 1, order.size())]
		var below := order[(i + 1) % order.size()]
		control.focus_neighbor_top = control.get_path_to(above)
		control.focus_neighbor_bottom = control.get_path_to(below)
		control.focus_previous = control.focus_neighbor_top
		control.focus_next = control.focus_neighbor_bottom


func _focus_first() -> void:
	var target: Control = _done
	for upgrade_id in data.upgrade_ids():
		target = _rows[upgrade_id]
		break
	if target.is_inside_tree():
		target.grab_focus()


func _on_row_pressed(upgrade_id: StringName) -> void:
	var reason := reason_not_to_buy(upgrade_id)
	if not reason.is_empty():
		say(reason)
		_rows[upgrade_id].set_pressed_no_signal(_progress.owns_upgrade(upgrade_id))
		return
	buy_requested.emit(upgrade_id)


func _on_row_focused(upgrade_id: StringName) -> void:
	_cost.text = HllContent.ui_text("workshop.cost") % _cost_text(upgrade_id)
	say(reason_not_to_buy(upgrade_id))


func _cost_text(upgrade_id: StringName) -> String:
	var cost: Dictionary = data.upgrade(upgrade_id).get("cost", {})
	var ids: Array = cost.keys()
	ids.sort()
	var parts: Array[String] = []
	for resource: StringName in ids:
		parts.append("%d %s" % [int(cost[resource]), _resource_name(resource)])
	return ", ".join(parts)


func _upgrade_text(upgrade_id: StringName) -> String:
	return HllContent.ui_text("workshop.upgrade.%s" % upgrade_id)


func _upgrade_title(upgrade_id: StringName) -> String:
	return _upgrade_text(upgrade_id).split(".")[0]


func _resource_name(resource: StringName) -> String:
	return HllContent.ui_text("workshop.resource.%s" % resource)


func _plain(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Palette.INK)
	label.add_theme_constant_override("outline_size", 0)
	return label
