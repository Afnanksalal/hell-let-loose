class_name HllMoveMenu
extends Node2D
## The move cards. Left/right (lane keys or arrows) to browse, confirm to pick.
## Forgotten moves are greyed out and cannot be chosen.

signal chosen(move: HllMove)

const CARD_SIZE := Vector2(222, 132)
const KIND_COLORS: Array[Color] = [
	Palette.DAY_ACCENT, Palette.GOOD, Palette.UI_HIGHLIGHT, Palette.NIGHT_HAUNT
]

var entries: Array[Dictionary] = []
var title: String = ""
var is_open: bool = false

var _index: int = 0
var _time: float = 0.0
var _shake: float = 0.0
var _font: Font = ThemeDB.fallback_font


## entries: [{move: HllMove, usable: bool}]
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
			chosen.emit(entries[_index]["move"])
		else:
			_shake = 1.0
	get_viewport().set_input_as_handled()


func _draw() -> void:
	if not is_open:
		return
	_text(Vector2(480, 372), "%s: pick a move" % title, 22, Palette.UI_HIGHLIGHT)
	var total := entries.size() * (CARD_SIZE.x + 12.0) - 12.0
	var x0 := 480.0 - total * 0.5
	for i in entries.size():
		_draw_card(i, Vector2(x0 + i * (CARD_SIZE.x + 12.0), 384.0))
	_text(Vector2(480, 534), "Left/Right to browse   Space to choose", 15, Palette.UI_PANEL)


func _draw_card(i: int, pos: Vector2) -> void:
	var move: HllMove = entries[i]["move"]
	var usable: bool = entries[i]["usable"]
	var selected := i == _index
	if selected:
		pos.y -= 10.0 + sin(_time * 8.0) * 3.0
		pos.x += sin(_time * 90.0) * _shake * 6.0
	var rect := Rect2(pos, CARD_SIZE)
	var kind_color := KIND_COLORS[move.kind] if usable else Color("#7b7391")
	draw_rect(rect.grow(Palette.OUTLINE_PX), Palette.UI_HIGHLIGHT if selected else Palette.INK)
	draw_rect(rect.grow(2.0), Palette.INK)
	draw_rect(rect, Palette.UI_PANEL if usable else Color("#b9b2c9"))
	draw_rect(Rect2(pos, Vector2(CARD_SIZE.x, 30)), kind_color)
	draw_line(pos + Vector2(0, 30), pos + Vector2(CARD_SIZE.x, 30), Palette.INK, 3.0)
	draw_string(
		_font,
		pos + Vector2(10, 22),
		move.display_name,
		HORIZONTAL_ALIGNMENT_LEFT,
		200.0,
		19,
		Palette.INK
	)
	var info := move.kind_label()
	if move.power > 0:
		info += "  PWR %d" % move.power
	if move.status_id != &"":
		info += "  +%s" % String(move.status_id).capitalize()
	draw_string(
		_font, pos + Vector2(10, 50), info, HORIZONTAL_ALIGNMENT_LEFT, 205.0, 13, Palette.INK_SOFT
	)
	draw_string(
		_font,
		pos + Vector2(10, 66),
		"%d notes" % move.chart.size(),
		HORIZONTAL_ALIGNMENT_LEFT,
		205.0,
		12,
		Palette.INK_SOFT
	)
	draw_multiline_string(
		_font,
		pos + Vector2(10, 84),
		move.flavor,
		HORIZONTAL_ALIGNMENT_LEFT,
		204.0,
		12,
		3,
		Palette.INK if usable else Palette.INK_SOFT
	)
	if not usable:
		var band := Rect2(pos + Vector2(0, CARD_SIZE.y - 38.0), Vector2(CARD_SIZE.x, 30.0))
		draw_rect(band.grow(3.0), Palette.INK)
		draw_rect(band, Palette.MISS)
		_text(
			Vector2(pos.x + CARD_SIZE.x * 0.5, band.position.y + 22.0), "FORGOTTEN", 20, Color.WHITE
		)


func _text(pos: Vector2, s: String, size: int, color: Color) -> void:
	var at := Vector2(pos.x - 400.0, pos.y)
	draw_string_outline(_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 800.0, size, 5, Palette.INK)
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 800.0, size, color)
