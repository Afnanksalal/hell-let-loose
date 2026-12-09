class_name HllNoteHighway
extends Node2D
## The four-lane note phase: falling notes, receptors, hit bursts, grade
## popups and the growing combo counter. Presentation only.

const PANEL := Rect2(338, 74, 276, 440)
const LANE_W := 66.0
const TOP_Y := 110.0
const RECEPTOR_Y := 440.0
const APPROACH_SEC := 1.5
const LANE_ACTIONS: Array[StringName] = [&"lane_left", &"lane_down", &"lane_up", &"lane_right"]
## Arrow, note and receptor art is 128 svg units, drawn this many pixels wide.
const ARROW_PX := 64.0
const ARROW_NATURAL := Vector2(128, 128)
const GRADE_NATURAL := Vector2(800, 320)
const GRADE_PX := 150.0
const SPARK_NATURAL := Vector2(256, 256)

var run: HllChartRun
var clock: HllBattleClock
var title: String = ""
var defending: bool = false
var active: bool = false

var _time: float = 0.0
var _lane_flash: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _bursts: Array[Dictionary] = []
var _held: Array[bool] = [false, false, false, false]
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
	_bursts.clear()


func finish() -> void:
	active = false


func lane_x(lane: int) -> float:
	return PANEL.position.x + PANEL.size.x * 0.5 + (lane - 1.5) * LANE_W


func flash_lane(lane: int) -> void:
	_lane_flash[lane] = 1.0


func on_judged(grade: int, lane: int) -> void:
	if grade != HllRhythmJudge.Grade.MISS:
		_combo_pulse = 1.0
	_bursts.append({"lane": lane, "age": 0.0, "grade": grade})
	HllFx.on_note(self, grade, Vector2(lane_x(lane), RECEPTOR_Y))


func _process(delta: float) -> void:
	_time += delta
	for i in 4:
		_lane_flash[i] = maxf(0.0, _lane_flash[i] - delta * 6.0)
	for i in 4:
		_held[i] = Input.is_action_pressed(LANE_ACTIONS[i])
	_combo_pulse = maxf(0.0, _combo_pulse - delta * 5.0)
	for b in _bursts:
		b["age"] += delta
	_bursts = _bursts.filter(func(b: Dictionary) -> bool: return b["age"] < 0.5)
	visible = active or not _bursts.is_empty()
	queue_redraw()


func _draw() -> void:
	if not active:
		return
	_draw_panel_frame()
	for i in 4:
		var lane_rect := Rect2(
			lane_x(i) - LANE_W * 0.5 + 2.0,
			PANEL.position.y + 22.0,
			LANE_W - 4.0,
			PANEL.size.y - 44.0
		)
		draw_rect(lane_rect, Color(Palette.LANES[i], 0.08 + 0.22 * _lane_flash[i]))
	var now := clock.now()
	_draw_header(now)
	for i in 4:
		_draw_receptor(i)
	_draw_notes(now)
	for b in _bursts:
		_draw_burst(b)
	_draw_feedback()


## The night panel is nine-sliced at 2x, so its 24 px margins stay sharp.
func _draw_panel_frame() -> void:
	var box := StyleBoxTexture.new()
	box.texture = HllBattleArt.tex(HllBattleArt.ui_path("panel_night"), 0.5)
	box.texture_margin_left = 48.0
	box.texture_margin_top = 48.0
	box.texture_margin_right = 48.0
	box.texture_margin_bottom = 48.0
	draw_set_transform(PANEL.position, 0.0, Vector2(0.5, 0.5))
	draw_style_box(box, Rect2(Vector2.ZERO, PANEL.size * 2.0))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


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


## The empty slot, or the lit one while the key is held or just hit.
func _draw_receptor(lane: int) -> void:
	var c := Vector2(lane_x(lane), RECEPTOR_Y)
	var glow := _lane_flash[lane]
	var lit: bool = _held[lane] or glow > 0.25
	var art := HllBattleArt.DIRS[lane]
	var path := HllBattleArt.ui_path("receptor_%s_pressed" % art if lit else "arrow_%s" % art)
	var size := ARROW_PX * (1.0 + 0.12 * glow) * (1.1 if lit else 1.0)
	HllBattleArt.draw_centered(self, path, ARROW_NATURAL, c, size)


func _draw_notes(now: float) -> void:
	for i in run.times.size():
		if run.grades[i] != HllChartRun.PENDING:
			continue
		var dt: float = run.times[i] - now
		if dt > APPROACH_SEC:
			continue
		var y := RECEPTOR_Y - dt / APPROACH_SEC * (RECEPTOR_Y - TOP_Y)
		var lane: int = run.lanes[i]
		var pulse := 1.0 + 0.06 * sin(_time * 14.0 + i)
		var path := HllBattleArt.ui_path("note_%s" % HllBattleArt.DIRS[lane])
		HllBattleArt.draw_centered(
			self, path, ARROW_NATURAL, Vector2(lane_x(lane), y), ARROW_PX * pulse
		)


func _draw_burst(b: Dictionary) -> void:
	var t: float = b["age"] / 0.5
	var c := Vector2(lane_x(b["lane"]), RECEPTOR_Y)
	_draw_grade_sticker(c, b["grade"], t)
	if b["grade"] == HllRhythmJudge.Grade.MISS:
		return
	var big: bool = b["grade"] == HllRhythmJudge.Grade.PERFECT
	var art := "star_burst" if big else "hit_spark"
	var size := (130.0 if big else 96.0) * (0.5 + 0.7 * ease(minf(1.0, t * 2.5), 0.25))
	draw_set_transform(c, float(b["lane"]) + t, Vector2.ONE)
	HllBattleArt.draw_centered(
		self,
		HllBattleArt.fx_path(StringName(art)),
		SPARK_NATURAL,
		Vector2.ZERO,
		size,
		Color(1, 1, 1, 1.0 - t * t)
	)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The grade sticker pops in above the receptor, rises and fades out.
func _draw_grade_sticker(receptor: Vector2, grade: int, t: float) -> void:
	var pos := receptor + Vector2(0, -62.0 - 30.0 * ease(t, 0.3))
	var pop := 0.6 + 0.5 * ease(minf(1.0, t * 5.0), 0.25) - 0.1 * t
	var alpha := 1.0 - maxf(0.0, (t - 0.6) / 0.4)
	var path := HllBattleArt.ui_path("grade_%s" % HllBattleArt.GRADES[grade])
	HllBattleArt.draw_centered(
		self, path, GRADE_NATURAL, pos, GRADE_PX * pop, Color(1, 1, 1, alpha)
	)


func _draw_feedback() -> void:
	var mid := PANEL.position.x + PANEL.size.x * 0.5
	if run.combo >= 2:
		var size := int(24 + minf(run.combo, 40) * 0.9 + 14.0 * _combo_pulse)
		var col := Palette.PERFECT if run.combo >= 10 else Palette.UI_PANEL
		_text(Vector2(mid, 500.0), "x%d" % run.combo, size, col, 6)


func _text(pos: Vector2, s: String, size: int, color: Color, outline: int) -> void:
	var at := Vector2(pos.x - 200.0, pos.y)
	draw_string_outline(
		_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 400.0, size, outline, Palette.INK
	)
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 400.0, size, color)
