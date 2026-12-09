class_name HllTitle
extends Control
## The title screen: big logo, a bobbing baby and the main buttons.

signal continue_pressed
signal solo_pressed
signal coop_pressed
signal quit_pressed

const ROOM := "res://assets/environments/room_nursery_day.svg"
const SPARKLE := "res://assets/environments/house/sparkle.svg"
const LOGO := "res://assets/ui/logo.svg"
const SPARKLE_COUNT := 20

## Set before adding to the tree.
var has_save: bool = false
var buttons: Array[Button] = []
var message: String = ""

var _time: float = 0.0
var _logo: TextureRect
var _tagline: Label
var _baby: HllBabySprite
var _notice: Label
var _sparkles: Array[Dictionary] = []
var _logo_settled: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for i in SPARKLE_COUNT:
		(
			_sparkles
			. append(
				{
					"pos": Vector2(rng.randf_range(0, 960), rng.randf_range(0, 540)),
					"speed": rng.randf_range(8.0, 26.0),
					"size": rng.randf_range(0.3, 0.8),
					"phase": rng.randf() * TAU,
				}
			)
		)
	_build_logo()
	_build_baby(rng)
	_build_buttons()
	_notice = HllUi.label(message, 22, Palette.UI_HIGHLIGHT, 6)
	_notice.position = Vector2(40, 500)
	add_child(_notice)


func _process(delta: float) -> void:
	_time += delta
	if _logo_settled:
		_logo.rotation = deg_to_rad(-2.0 + sin(_time * 1.6) * 1.2)
		_logo.position.y = 6.0 + sin(_time * 2.0) * 4.0
	_tagline.position.y = 214.0 + sin(_time * 2.0 + 1.0) * 3.0
	for s in _sparkles:
		s["pos"].y = fposmod(float(s["pos"].y) - float(s["speed"]) * delta + 40.0, 580.0) - 40.0
	queue_redraw()


func _draw() -> void:
	var room: Texture2D = HllHouseArt.texture(ROOM)
	draw_texture_rect(room, Rect2(Vector2.ZERO, Vector2(960, 540)), false)
	# The room, with a few props, dimmed so the logo and buttons pop.
	HllHouseArt.draw_prop(self, &"rug_round", Vector2(250, 495), 1.0)
	HllHouseArt.draw_prop(self, &"bookshelf", Vector2(60, 400), 1.0)
	HllHouseArt.draw_prop(self, &"toy_chest", Vector2(440, 450), 0.8)
	HllHouseArt.draw_prop(self, &"toy_duck", Vector2(400, 470), 0.8)
	draw_rect(Rect2(Vector2.ZERO, Vector2(960, 540)), Color(Palette.INK, 0.28))
	_draw_shadow(Vector2(230, 452))
	var spark: Texture2D = HllHouseArt.texture(SPARKLE)
	var natural: Vector2 = HllHouseArt.natural(SPARKLE)
	for s in _sparkles:
		var twinkle: float = 0.5 + 0.5 * sin(_time * 2.6 + float(s["phase"]))
		var k: float = float(s["size"]) * (0.6 + 0.6 * twinkle)
		var pos: Vector2 = s["pos"] + Vector2(sin(_time + float(s["phase"])) * 14.0, 0.0)
		draw_set_transform(pos, _time * 0.4 + float(s["phase"]), Vector2.ONE * k)
		draw_texture_rect(
			spark, Rect2(-natural * 0.5, natural), false, Color(1, 1, 1, 0.55 + 0.45 * twinkle)
		)
	draw_set_transform(Vector2.ZERO)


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
	_logo = TextureRect.new()
	_logo.texture = HllHouseArt.texture(LOGO, HllSkinBox.ART_SCALE)
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.size = Vector2(600, 200)
	_logo.position = Vector2(180, -240)
	_logo.pivot_offset = Vector2(300, 120)
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_logo)
	_tagline = HllUi.label("Tiny babies. Huge duties.", 30, Palette.UI_PANEL, 8)
	_tagline.position = Vector2(110, 214)
	_tagline.size = Vector2(740, 40)
	_tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_tagline)
	_drop_logo()


## The logo falls in, lands with a squash, then rebounds into its idle bob.
func _drop_logo() -> void:
	_logo.scale = Vector2(0.85, 1.2)
	var tween := create_tween()
	tween.tween_property(_logo, "position:y", 6.0, 0.55).set_trans(Tween.TRANS_BOUNCE).set_ease(
		Tween.EASE_OUT
	)
	(
		tween
		. parallel()
		. tween_property(_logo, "scale", Vector2(1.0, 1.0), 0.8)
		. set_trans(Tween.TRANS_ELASTIC)
		. set_ease(Tween.EASE_OUT)
	)
	tween.tween_callback(func() -> void: _logo_settled = true)


func _build_baby(rng: RandomNumberGenerator) -> void:
	_baby = HllBabySprite.new()
	_baby.position = Vector2(230, 335)
	_baby.scale = Vector2(1.15, 1.15)
	_baby.dress(rng.randi_range(0, 7), rng.randi_range(0, 3))
	_baby.set_face(HllBabySprite.FACES[rng.randi_range(0, 3)])
	add_child(_baby)
	var timer := Timer.new()
	timer.wait_time = 1.7
	timer.autostart = true
	timer.timeout.connect(_baby.hop)
	_baby.add_child(timer)


func _build_buttons() -> void:
	var column := VBoxContainer.new()
	column.position = Vector2(540, 262)
	column.add_theme_constant_override("separation", 4)
	add_child(column)
	if has_save:
		_add_button(column, "Continue", Palette.GOOD, continue_pressed, "heart")
	_add_button(column, "Play solo", Palette.UI_HIGHLIGHT, solo_pressed, "play")
	_add_button(column, "Play together", Palette.ONESIE[0], coop_pressed, "players")
	_add_button(column, "Quit", Palette.DAY_ACCENT, quit_pressed, "back")
	# Keyboard and controller players start on the first choice.
	buttons[0].grab_focus.call_deferred()


func _add_button(
	parent: Control, text: String, color: Color, target: Signal, icon_name: String
) -> void:
	var b := HllUi.button(text, color, Vector2(360, 60), icon_name)
	b.pressed.connect(target.emit)
	parent.add_child(b)
	buttons.append(b)
	_pop_in_later.call_deferred(b, 0.08 * buttons.size())


## Pops a button in once the frame is laid out. The button is a plain Variant here: a title
## that is closed first frees it, and a typed parameter would turn that into an engine error.
func _pop_in_later(button: Variant, delay: float) -> void:
	if is_instance_valid(button) and (button as Control).is_inside_tree():
		HllUi.pop_in(button as Control, delay)
