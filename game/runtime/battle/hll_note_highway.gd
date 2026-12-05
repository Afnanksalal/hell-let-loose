class_name HllNoteHighway
extends Node2D
## The four-lane note phase: falling notes, receptors, hit bursts, grade
## popups and the growing combo counter. Presentation only.

const PANEL := Rect2(338, 74, 276, 440)
const LANE_W := 66.0
const TOP_Y := 110.0
const RECEPTOR_Y := 440.0
const APPROACH_SEC := 1.5
const DIRS: Array[Vector2] = [Vector2.LEFT, Vector2.DOWN, Vector2.UP, Vector2.RIGHT]
const GRADE_COLORS: Array[Color] = [Palette.MISS, Palette.OK, Palette.GOOD, Palette.PERFECT]

var run: HllChartRun
var clock: HllBattleClock
var title: String = ""
var defending: bool = false
var active: bool = false

var _time: float = 0.0
var _lane_flash: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _bursts: Array[Dictionary] = []
var _grade_text: String = ""
var _grade_color: Color = Color.WHITE
var _grade_age: float = 9.0
var _combo_pulse: float = 0.0
var _font: Font = ThemeDB.fallback_font


func begin(
	new_run: HllChartRun, new_clock: HllBattleClock, new_title: String, defend: bool
) -> void:
	run = new_run
	clock = new_clock
	title = new_title
	defending = defend
	active = true
	_grade_age = 9.0
	_bursts.clear()


func finish() -> void:
	active = false


func lane_x(lane: int) -> float:
	return PANEL.position.x + PANEL.size.x * 0.5 + (lane - 1.5) * LANE_W


func flash_lane(lane: int) -> void:
	_lane_flash[lane] = 1.0


func on_judged(grade: int, lane: int) -> void:
	_grade_text = HllRhythmJudge.grade_name(grade) + ("!" if grade >= 2 else "")
	_grade_color = GRADE_COLORS[grade]
	_grade_age = 0.0
	if grade != HllRhythmJudge.Grade.MISS:
		_combo_pulse = 1.0
	_bursts.append({"lane": lane, "age": 0.0, "grade": grade})


func _process(delta: float) -> void:
	_time += delta
	for i in 4:
		_lane_flash[i] = maxf(0.0, _lane_flash[i] - delta * 6.0)
	_grade_age += delta
	_combo_pulse = maxf(0.0, _combo_pulse - delta * 5.0)
	for b in _bursts:
		b["age"] += delta
	_bursts = _bursts.filter(func(b: Dictionary) -> bool: return b["age"] < 0.5)
	visible = active or not _bursts.is_empty()
	queue_redraw()


func _draw() -> void:
	if not active:
		return
	draw_rect(PANEL.grow(Palette.OUTLINE_PX), Palette.INK)
	draw_rect(PANEL, Color(Palette.NIGHT_BG, 0.93))
	for i in 4:
		var lane_rect := Rect2(
			lane_x(i) - LANE_W * 0.5 + 2.0, PANEL.position.y, LANE_W - 4.0, PANEL.size.y
		)
		draw_rect(lane_rect, Color(Palette.LANES[i], 0.10 + 0.25 * _lane_flash[i]))
	var now := clock.now()
	_draw_header(now)
	for i in 4:
		_draw_receptor(i)
	_draw_notes(now)
	for b in _bursts:
		_draw_burst(b)
	_draw_feedback()


func _draw_header(now: float) -> void:
	var color := Palette.NIGHT_HAUNT if defending else Palette.GOOD
	_text(Vector2(PANEL.position.x + PANEL.size.x * 0.5, 100), title, 20, color, 4)
	var first := run.times[0] if not run.times.is_empty() else 0.0
	if now < first and now > first - 4.0 * HllBattleClock.seconds_per_beat():
		var count := ceili((first - now) / HllBattleClock.seconds_per_beat())
		if count > 0:
			var frac := fmod((first - now) / HllBattleClock.seconds_per_beat(), 1.0)
			_text(
				Vector2(PANEL.position.x + PANEL.size.x * 0.5, 280),
				str(count),
				int(60 + 50 * frac),
				Palette.UI_HIGHLIGHT,
				8
			)


func _draw_receptor(lane: int) -> void:
	var c := Vector2(lane_x(lane), RECEPTOR_Y)
	var glow := _lane_flash[lane]
	draw_circle(c, 36.0 + 8.0 * glow, Color(Palette.LANES[lane], 0.25 * glow))
	_arrow(c, lane, 26.0, Color(Palette.LANES[lane], 0.25 + 0.75 * glow), 4.0)


func _draw_notes(now: float) -> void:
	for i in run.times.size():
		if run.grades[i] != HllChartRun.PENDING:
			continue
		var dt: float = run.times[i] - now
		if dt > APPROACH_SEC:
			continue
		var y := RECEPTOR_Y - dt / APPROACH_SEC * (RECEPTOR_Y - TOP_Y)
		var lane: int = run.lanes[i]
		var pulse := 1.0 + 0.08 * sin(_time * 14.0 + i)
		_arrow(Vector2(lane_x(lane), y), lane, 28.0 * pulse, Palette.LANES[lane], 5.0)


func _draw_burst(b: Dictionary) -> void:
	var t: float = b["age"] / 0.5
	var c := Vector2(lane_x(b["lane"]), RECEPTOR_Y)
	var col: Color = Palette.LANES[b["lane"]]
	col.a = 1.0 - t
	var big: bool = b["grade"] == HllRhythmJudge.Grade.PERFECT
	_draw_grade_word(c, b["grade"], t)
	if b["grade"] == HllRhythmJudge.Grade.MISS:
		return
	draw_arc(c, 30.0 + 60.0 * ease(t, 0.3), 0.0, TAU, 24, col, 8.0 * (1.0 - t) + 1.0)
	for k in 14 if big else 8:
		var a: float = TAU * k / (14.0 if big else 8.0) + float(b["lane"])
		var d := 20.0 + 70.0 * ease(t, 0.25)
		draw_circle(
			c + Vector2(cos(a), sin(a)) * d,
			6.0 * (1.0 - t) + 1.0,
			Palette.PERFECT if k % 2 == 0 else col
		)


## The grade word rises from the receptor: PERFECT, GOOD, OK or MISS.
func _draw_grade_word(receptor: Vector2, grade: int, t: float) -> void:
	var col: Color = GRADE_COLORS[grade]
	col.a = 1.0 - maxf(0.0, (t - 0.6) / 0.4)
	var pos := receptor + Vector2(0, -52.0 - 34.0 * ease(t, 0.3))
	var size := int(15 + 7 * ease(minf(1.0, t * 5.0), 0.3))
	_text(pos, HllRhythmJudge.grade_name(grade), size, col, 5)


func _draw_feedback() -> void:
	var mid := PANEL.position.x + PANEL.size.x * 0.5
	if run.combo >= 2:
		var size := int(24 + minf(run.combo, 40) * 0.9 + 14.0 * _combo_pulse)
		var col := Palette.PERFECT if run.combo >= 10 else Palette.UI_PANEL
		_text(Vector2(mid, 500.0), "x%d" % run.combo, size, col, 6)


func _arrow(c: Vector2, lane: int, size: float, fill: Color, outline: float) -> void:
	var d := DIRS[lane]
	var perp := Vector2(-d.y, d.x)
	var pts := PackedVector2Array(
		[
			c + d * size,
			c - d * size * 0.7 + perp * size * 0.95,
			c - d * size * 0.7 - perp * size * 0.95
		]
	)
	draw_colored_polygon(pts, fill)
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, Palette.INK, outline, true)


func _text(pos: Vector2, s: String, size: int, color: Color, outline: int) -> void:
	var at := Vector2(pos.x - 200.0, pos.y)
	draw_string_outline(
		_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 400.0, size, outline, Palette.INK
	)
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 400.0, size, color)
