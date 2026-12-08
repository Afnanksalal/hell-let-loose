class_name HllMemoryDebug
extends Control
## Debug view: simulates 30 days of memory strength for three habits.
## Left/Right changes the starting age so the faster fade of age shows.

const DAYS: int = 30
const STEP_AGE: float = 10.0
const SERIES: Array[Dictionary] = [
	{"id": &"daily_habit", "label": "Used every day", "every": 1, "color": Palette.GOOD},
	{"id": &"old_friend", "label": "Used every 4 days", "every": 4, "color": Palette.PERFECT},
	{"id": &"unused_skill", "label": "Never used", "every": 0, "color": Palette.MISS},
]

var start_age: float = 0.0
var curves: Dictionary = {}

var _config: HllAgingConfig


func _ready() -> void:
	_config = HllMemory.new().config
	_simulate()


func _unhandled_key_input(event: InputEvent) -> void:
	var key_event := event as InputEventKey
	if key_event == null or not key_event.pressed:
		return
	if key_event.keycode == KEY_RIGHT:
		start_age = minf(start_age + STEP_AGE, 60.0)
	elif key_event.keycode == KEY_LEFT:
		start_age = maxf(start_age - STEP_AGE, 0.0)
	else:
		return
	_simulate()


func _simulate() -> void:
	var schedule: Dictionary = {}
	for row: Dictionary in SERIES:
		schedule[row["id"]] = row["every"]
	curves = HllMemory.simulate(_config, DAYS, schedule, start_age)
	queue_redraw()


func _draw() -> void:
	var font: Font = ThemeDB.fallback_font
	draw_rect(Rect2(Vector2.ZERO, size), Palette.UI_PANEL)
	var plot := Rect2(80, 90, size.x - 260.0, size.y - 170.0)
	draw_rect(plot.grow(Palette.OUTLINE_PX), Palette.INK)
	draw_rect(plot, Palette.DAY_WALL)
	for i in range(5):
		var y: float = plot.end.y - plot.size.y * float(i) / 4.0
		draw_line(
			Vector2(plot.position.x, y), Vector2(plot.end.x, y), Color(Palette.INK, 0.15), 1.0
		)
		draw_string(
			font,
			Vector2(30, y + 5),
			"%.2f" % (float(i) / 4.0),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			14,
			Palette.INK
		)
	draw_string(
		font,
		Vector2(80, 50),
		"Memory strength over 30 days",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		28,
		Palette.INK
	)
	draw_string(
		font,
		Vector2(80, 76),
		"Start age: %d days   (Left/Right to change)" % int(start_age),
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		16,
		Palette.INK_SOFT
	)
	var legend_y: float = 110.0
	for row: Dictionary in SERIES:
		var points := PackedVector2Array()
		var values: Array[float] = curves[row["id"]]
		points.append(_point(plot, 0, _config.start_strength))
		for day in range(values.size()):
			points.append(_point(plot, day + 1, values[day]))
		draw_polyline(points, Palette.INK, 9.0)
		draw_polyline(points, row["color"], 5.0)
		draw_rect(Rect2(plot.end.x + 24, legend_y, 20, 20), Palette.INK)
		draw_rect(Rect2(plot.end.x + 27, legend_y + 3, 14, 14), row["color"])
		draw_string(
			font,
			Vector2(plot.end.x + 52, legend_y + 16),
			row["label"],
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			15,
			Palette.INK
		)
		var forgot: int = values.find(0.0)
		if forgot >= 0:
			draw_string(
				font,
				Vector2(plot.end.x + 52, legend_y + 36),
				"forgotten on day %d" % (forgot + 1),
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				14,
				Palette.INK_SOFT
			)
		legend_y += 64.0
	for d in range(0, DAYS + 1, 5):
		draw_string(
			font,
			_point(plot, d, 0.0) + Vector2(-6, 22),
			str(d),
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			14,
			Palette.INK
		)


func _point(plot: Rect2, day: int, strength: float) -> Vector2:
	return Vector2(
		plot.position.x + plot.size.x * float(day) / float(DAYS),
		plot.end.y - plot.size.y * clampf(strength, 0.0, 1.0)
	)
