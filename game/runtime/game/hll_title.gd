class_name HllTitle
extends Control
## The title screen: big logo, a bobbing baby and the main buttons.

signal continue_pressed
signal solo_pressed
signal coop_pressed
signal quit_pressed

## Set before adding to the tree.
var has_save: bool = false

var buttons: Array[Button] = []
var message: String = ""

var _time: float = 0.0
var _logo: Label
var _tagline: Label
var _baby: HllBabySprite
var _notice: Label
var _confetti: Array[Dictionary] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rng := RandomNumberGenerator.new()
	rng.seed = 64
	for i in 26:
		(
			_confetti
			. append(
				{
					"pos": Vector2(rng.randf_range(0, 960), rng.randf_range(0, 540)),
					"speed": rng.randf_range(10.0, 36.0),
					"size": rng.randf_range(5.0, 12.0),
					"color": Palette.LANES[i % 4].lightened(0.2),
					"phase": rng.randf() * TAU,
				}
			)
		)
	_build_logo()
	_build_baby()
	_build_buttons()
	_notice = HllUi.label(message, 22, Palette.UI_HIGHLIGHT, 6)
	_notice.position = Vector2(40, 500)
	add_child(_notice)


func _process(delta: float) -> void:
	_time += delta
	_logo.rotation = deg_to_rad(-3.0 + sin(_time * 1.6) * 1.4)
	_logo.scale = Vector2.ONE * (1.0 + sin(_time * 2.4) * 0.015)
	_tagline.position.y = 162.0 + sin(_time * 2.0 + 1.0) * 3.0
	for c in _confetti:
		c["pos"].y = fposmod(float(c["pos"].y) + float(c["speed"]) * delta, 560.0)
	queue_redraw()


func _draw() -> void:
	var size_now := Vector2(960, 540)
	draw_rect(Rect2(Vector2.ZERO, size_now), Palette.DAY_BG)
	draw_rect(Rect2(0, 0, 960, 180), Palette.DAY_BG.lightened(0.25))
	for i in 12:
		var a := TAU * i / 12.0 + _time * 0.15
		var p := Vector2(820, 90)
		var tip1 := p + Vector2(cos(a - 0.1), sin(a - 0.1)) * 900.0
		var tip2 := p + Vector2(cos(a + 0.1), sin(a + 0.1)) * 900.0
		draw_colored_polygon(PackedVector2Array([p, tip1, tip2]), Color(Palette.PERFECT, 0.12))
	draw_circle(Vector2(820, 90), 64.0, Palette.INK)
	draw_circle(Vector2(820, 90), 58.0, Palette.PERFECT)
	draw_rect(Rect2(0, 410, 960, 130), Palette.DAY_FLOOR)
	draw_rect(Rect2(0, 404, 960, 8), Palette.INK)
	for x in range(-40, 1000, 120):
		draw_line(Vector2(x, 412), Vector2(x - 60, 540), Palette.DAY_SHADOW, 4.0)
	_draw_shadow(Vector2(230, 452))
	for c in _confetti:
		var pos: Vector2 = c["pos"] + Vector2(sin(_time + float(c["phase"])) * 14.0, 0.0)
		var r: float = c["size"]
		draw_circle(pos, r + 2.0, Palette.INK)
		draw_circle(pos, r, c["color"])


func _draw_shadow(c: Vector2) -> void:
	var pts := PackedVector2Array()
	for k in 28:
		var a := TAU * k / 28.0
		pts.append(c + Vector2(cos(a) * 118.0, sin(a) * 22.0))
	draw_colored_polygon(pts, Color(Palette.INK, 0.28))


func show_notice(text: String) -> void:
	message = text
	if _notice != null:
		_notice.text = text


func _build_logo() -> void:
	_logo = HllUi.label("Hell Let Loose", 92, Palette.DAY_ACCENT, 20)
	_logo.position = Vector2(110, 28)
	_logo.size = Vector2(740, 120)
	_logo.pivot_offset = _logo.size * 0.5
	_logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_logo)
	_tagline = HllUi.label("Tiny babies. Huge duties.", 30, Palette.UI_PANEL, 8)
	_tagline.position = Vector2(110, 162)
	_tagline.size = Vector2(740, 40)
	_tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_tagline)


func _build_baby() -> void:
	_baby = HllBabySprite.new()
	_baby.position = Vector2(230, 300)
	_baby.scale = Vector2(1.15, 1.15)
	_baby.dress(1, 1)
	add_child(_baby)
	var timer := Timer.new()
	timer.wait_time = 1.7
	timer.autostart = true
	timer.timeout.connect(_baby.hop)
	_baby.add_child(timer)


func _build_buttons() -> void:
	var column := VBoxContainer.new()
	column.position = Vector2(540, 232)
	column.add_theme_constant_override("separation", 14)
	add_child(column)
	if has_save:
		_add_button(column, "Continue", Palette.GOOD, continue_pressed)
	_add_button(column, "Play solo", Palette.UI_HIGHLIGHT, solo_pressed)
	_add_button(column, "Play together", Palette.ONESIE[0], coop_pressed)
	_add_button(column, "Quit", Palette.DAY_ACCENT, quit_pressed)


func _add_button(parent: Control, text: String, color: Color, target: Signal) -> void:
	var b := HllUi.button(text, color, Vector2(360, 62))
	b.pressed.connect(target.emit)
	parent.add_child(b)
	buttons.append(b)
	HllUi.pop_in.call_deferred(b, 0.08 * buttons.size())
