class_name HllMoveMenu
extends Node2D
## The move cards. Left/right (lane keys or arrows) to browse, confirm to pick.
## Forgotten moves are greyed out and cannot be chosen. An item card (an entry with
## an "item" key) wakes a downed friend and is a free action.

## The entry that was picked, as it was passed to `open`.
signal picked(entry: Dictionary)

## The card art is 400 x 560 layout pixels; this many pixels per unit on screen.
const CARD_SCALE := 0.34
const CARD_NATURAL := Vector2(400, 560)
const CARD_SIZE := CARD_NATURAL * CARD_SCALE
const CARD_GAP := 8.0
const CARD_TOP := 338.0
## Text slots inside the card art, in layout pixels.
const NAME_CENTER := Vector2(200, 331)
const NAME_WIDTH := 280.0

var entries: Array[Dictionary] = []
var title: String = ""
var is_open: bool = false

var _index: int = 0
var _time: float = 0.0
var _shake: float = 0.0
var _font: Font = ThemeDB.fallback_font


## entries: [{move: HllMove, usable: bool}] and item cards
## {item: id, target: id, label, flavor, info, usable: true}
func open(new_entries: Array[Dictionary], new_title: String) -> void:
	entries = new_entries
	title = new_title
	_index = 0
	for i in entries.size():
		if entries[i]["usable"]:
			_index = i
			break
	is_open = true
	visible = true


func close() -> void:
	is_open = false
	visible = false


func _process(delta: float) -> void:
	_time += delta
	_shake = maxf(0.0, _shake - delta * 4.0)
	if is_open:
		queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open or event.is_echo():
		return
	if event.is_action_pressed(&"lane_left"):
		_index = posmod(_index - 1, entries.size())
	elif event.is_action_pressed(&"lane_right"):
		_index = posmod(_index + 1, entries.size())
	elif event.is_action_pressed(&"confirm"):
		if entries[_index]["usable"]:
			is_open = false
			visible = false
			picked.emit(entries[_index])
		else:
			_shake = 1.0
	get_viewport().set_input_as_handled()


func _draw() -> void:
	if not is_open:
		return
	var flavor := (
		String(entries[_index]["flavor"])
		if entries[_index].has("item")
		else (entries[_index]["move"] as HllMove).flavor
	)
	_text(Vector2(480, 296), "%s: pick a move" % title, 22, Palette.UI_HIGHLIGHT)
	_text(Vector2(480, 320), flavor, 14, Palette.UI_PANEL)
	var total := entries.size() * (CARD_SIZE.x + CARD_GAP) - CARD_GAP
	var x0 := 480.0 - total * 0.5
	for i in entries.size():
		if i != _index:
			_draw_card(i, Vector2(x0 + i * (CARD_SIZE.x + CARD_GAP), CARD_TOP))
	# The chosen card is drawn last so it overlaps its neighbours.
	_draw_card(_index, Vector2(x0 + _index * (CARD_SIZE.x + CARD_GAP), CARD_TOP))
	_text(Vector2(480, 534), "Left/Right to browse   Space to choose", 15, Palette.UI_PANEL)


func _draw_card(i: int, pos: Vector2) -> void:
	var is_item: bool = entries[i].has("item")
	var move: HllMove = null if is_item else entries[i]["move"]
	var usable: bool = entries[i]["usable"]
	var selected := i == _index
	var scale_up := 1.0
	if selected:
		pos.y -= 12.0 + sin(_time * 8.0) * 3.0
		pos.x += sin(_time * 90.0) * _shake * 6.0
		scale_up = 1.06
	var art := "move_card_selected" if selected else "move_card"
	if not usable:
		art = "move_card_forgotten"
	var path := HllBattleArt.ui_path(art)
	var size := CARD_SIZE * scale_up
	var origin := pos - (size - CARD_SIZE) * 0.5
	var k := CARD_SCALE * scale_up
	draw_texture_rect(HllBattleArt.tex(path, k), Rect2(origin, size), false)
	var ink := Palette.INK if usable else Palette.INK_SOFT
	var name_col := Palette.UI_PANEL if usable else Color("#d9d3e6")
	HllBattleArt.draw_fit_text(
		self,
		_font,
		origin + NAME_CENTER * k + Vector2(0, 5),
		String(entries[i]["label"]) if is_item else move.display_name,
		14,
		NAME_WIDTH * k,
		name_col,
		4
	)
	# A cream patch hides the card's placeholder text bars.
	var patch := Rect2(origin + Vector2(48.0, 362.0) * k, Vector2(284.0, 72.0) * k)
	draw_rect(patch, Palette.UI_PANEL if usable else Color("#e6e0ee"))
	var info := String(entries[i]["info"]) if is_item else move.kind_label()
	if not is_item and move.power > 0:
		info += "  PWR %d" % move.power
	var more := "FREE ACTION" if is_item else "%d notes" % move.chart.size()
	if not is_item and move.status_id != &"":
		more += "  +%s" % String(move.status_id).capitalize()
	_card_line(patch.position + Vector2(6, 11), patch.size.x - 12.0, info, ink)
	_card_line(patch.position + Vector2(6, 23), patch.size.x - 12.0, more, ink)
	if not usable:
		var c := origin + Vector2(CARD_SIZE.x * 0.5, 150.0 * k)
		draw_set_transform(c, -0.25, Vector2.ONE)
		_text(Vector2.ZERO, "FORGOTTEN", 17, Palette.MISS)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## One line of card text, shrunk to fit `width`.
func _card_line(at: Vector2, width: float, text: String, color: Color) -> void:
	var s := 11
	while s > 8 and _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x > width:
		s -= 1
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, width, s, color)


func _text(pos: Vector2, s: String, size: int, color: Color) -> void:
	var at := Vector2(pos.x - 400.0, pos.y)
	draw_string_outline(_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 800.0, size, 5, Palette.INK)
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 800.0, size, color)
