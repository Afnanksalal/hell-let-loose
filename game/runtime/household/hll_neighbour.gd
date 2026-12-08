class_name HllNeighbour
extends Node2D
## The visiting neighbour in the house scene (D243): a simple grown-up figure drawn from
## shapes (swappable for art later), with their name and the line they say. It only shows what
## the household's view says (HllHouseLink.view["visitor"]); where they stand comes from the
## host, and the figure walks to it so the route looks smooth between two views.

const SPEED: float = 260.0
const BODY: Color = Color("6f9be0")
const FOND: Color = Color("ffb3c7")
const ANNOYED: Color = Color("ff6b5e")
const HAIR: Color = Color("8a6a4a")
const LINE_WIDTH: float = 260.0

var neighbour_id: StringName = &""
var mood: StringName = HllVisitor.MOOD_CALM
var speech: String = ""
var title: String = ""

var _target: Vector2 = Vector2.ZERO
var _bob: float = 0.0
var _label: Label
var _line: Label


func _ready() -> void:
	_label = HllUi.label("", 18, Palette.UI_TEXT_NIGHT, 6)
	_label.position = Vector2(-80, -170)
	_label.size = Vector2(160, 24)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_label)
	_line = HllUi.label("", 20, Palette.PERFECT, 5)
	_line.position = Vector2(-LINE_WIDTH * 0.5, -230)
	_line.size = Vector2(LINE_WIDTH, 60)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_line)
	visible = false


## Follows the household's view of the neighbour: {id, name, x, y, mood, line}. A view that is
## empty or damaged shows nobody.
func follow(view: Dictionary) -> void:
	if not _fits(view):
		visible = false
		neighbour_id = &""
		return
	var at := Vector2(float(view["x"]), float(view["y"]))
	if neighbour_id != StringName(String(view["id"])) or not visible:
		position = at  # a neighbour who just came in starts at the door
	neighbour_id = StringName(String(view["id"]))
	_target = at
	title = String(view["name"])
	mood = StringName(String(view["mood"]))
	speech = String(view["line"])
	visible = true
	if _label != null:
		_label.text = title
		_line.text = speech


## True when the view has every field of a neighbour, of the right type and in range.
static func _fits(view: Dictionary) -> bool:
	for key: String in ["id", "name", "mood", "line"]:
		if not view.get(key) is String:
			return false
	for key: String in ["x", "y"]:
		var value: Variant = view.get(key)
		if not (value is float or value is int) or not is_finite(float(value)):
			return false
	return HllVisitor.MOODS.has(StringName(String(view["mood"])))


## Where the household says the neighbour stands now.
func target() -> Vector2:
	return _target


func _process(delta: float) -> void:
	if not visible:
		return
	position = position.move_toward(_target, SPEED * delta)
	_bob += delta * 6.0 if position != _target else 0.0
	queue_redraw()


func _draw() -> void:
	var lift := absf(sin(_bob)) * 5.0
	var tint := BODY
	if mood == HllVisitor.MOOD_FOND:
		tint = FOND
	elif mood == HllVisitor.MOOD_ANNOYED:
		tint = ANNOYED
	draw_ellipse_shadow(Vector2(0, 6))
	draw_rect(Rect2(-22, -92 - lift, 44, 70), Palette.INK)
	draw_rect(Rect2(-18, -88 - lift, 36, 62), tint)
	draw_rect(Rect2(-16, -26 - lift, 12, 26), Palette.INK)
	draw_rect(Rect2(4, -26 - lift, 12, 26), Palette.INK)
	draw_circle(Vector2(0, -116 - lift), 27, Palette.INK)
	draw_circle(Vector2(0, -116 - lift), 23, Palette.SKIN[1])
	draw_rect(Rect2(-23, -142 - lift, 46, 14), HAIR)
	draw_circle(Vector2(-8, -118 - lift), 3, Palette.INK)
	draw_circle(Vector2(8, -118 - lift), 3, Palette.INK)
	if mood == HllVisitor.MOOD_ANNOYED:
		draw_line(Vector2(-10, -104 - lift), Vector2(10, -108 - lift), Palette.INK, 3.0)
	else:
		draw_arc(Vector2(0, -108 - lift), 8.0, 0.2, PI - 0.2, 8, Palette.INK, 3.0)


func draw_ellipse_shadow(at: Vector2) -> void:
	draw_set_transform(at, 0.0, Vector2(1.0, 0.3))
	draw_circle(Vector2.ZERO, 30.0, Color(Palette.INK, 0.3))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
