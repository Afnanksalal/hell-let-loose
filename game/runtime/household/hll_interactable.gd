class_name HllInteractable
extends Node2D
## A thing in the house the baby can use with `interact`. Draws itself from
## simple outlined shapes. Behaviour lives in HllHousehold and HllHouseholdRules.

var kind: StringName = &""
var prompt: String = ""
var radius: float = 60.0
## Inactive objects are hidden and ignored (for example at bedtime).
var active: bool = true
## Visible but not usable right now (decor at bedtime).
var usable: bool = true
## Used up: flashlight taken, vase smashed.
var used: bool = false
var highlighted: bool = false
## Vase wobble angle in radians.
var wobble: float = 0.0
## A baby is hiding in this chest.
var occupied: bool = false
var busy: bool = false

var _t: float = 0.0


func setup(p_kind: StringName, p_prompt: String, p_radius: float = 60.0) -> HllInteractable:
	kind = p_kind
	prompt = p_prompt
	radius = p_radius
	return self


func _process(delta: float) -> void:
	_t += delta
	visible = active
	queue_redraw()


func _draw() -> void:
	if not active:
		return
	if highlighted:
		var pulse: float = 1.0 + 0.08 * sin(_t * 8.0)
		draw_set_transform(Vector2(0, 8), 0.0, Vector2(1.0, 0.42))
		draw_circle(Vector2.ZERO, radius * 0.62 * pulse, Color(Palette.UI_HIGHLIGHT, 0.25))
		draw_arc(Vector2.ZERO, radius * 0.62 * pulse, 0.0, TAU, 32, Palette.UI_HIGHLIGHT, 5.0)
		draw_arc(Vector2.ZERO, radius * 0.62 * pulse, 0.0, TAU, 32, Palette.INK, 1.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	match kind:
		&"vase":
			_draw_vase()
		&"dog":
			_draw_dog()
		&"cookie_jar":
			HllHouseArt.draw_prop(self, &"cookie_jar", Vector2(0, -50), 0.85)
			if highlighted:
				_sparkle(Vector2(0, -90))
		&"toy_chest":
			_draw_chest()
		&"flashlight":
			_draw_flashlight()
		&"crib":
			HllHouseArt.draw_prop(self, &"crib", Vector2(0, 56))
		&"window":
			_draw_exit_marker(Vector2(0, -6), -PI * 0.5)
		&"door":
			_draw_exit_marker(Vector2(-20, 0), 0.0)


func _sparkle(at: Vector2) -> void:
	var s: float = 5.0 + 2.0 * sin(_t * 9.0)
	draw_line(at + Vector2(-s, 0), at + Vector2(s, 0), Palette.UI_HIGHLIGHT, 3.0)
	draw_line(at + Vector2(0, -s), at + Vector2(0, s), Palette.UI_HIGHLIGHT, 3.0)


func _draw_vase() -> void:
	HllHouseArt.draw_prop(self, &"vase_table", Vector2(0, 20))
	var base := Vector2(0, -32)
	if used:
		HllHouseArt.draw_prop(self, &"vase_broken", base + Vector2(0, 10))
		return
	draw_set_transform(base, wobble, Vector2.ONE)
	draw_texture_rect(HllHouseArt.prop(&"vase"), Rect2(-22, -68, 44, 70), false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_dog() -> void:
	var happy: bool = highlighted or used
	var rock: float = sin(_t * 10.0) * 0.07 if happy else 0.0
	var breathe: float = 1.0 + 0.025 * sin(_t * 2.4)
	var scale_px: float = 0.42
	var size := Vector2(256.0, 208.0) * scale_px
	draw_set_transform(Vector2(0, 26), rock, Vector2(1.0 / breathe, breathe))
	var rect := Rect2(Vector2(-size.x * 0.5, -196.0 * scale_px), size)
	draw_texture_rect(HllHouseArt.character(&"dog", scale_px), rect, false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if used:
		var rise: float = fposmod(_t * 0.8, 1.0)
		HllHouseArt.draw_heart(self, Vector2(-22, -48 - rise * 22.0), 20.0, Palette.MISS)
		HllHouseArt.draw_heart(
			self, Vector2(12, -40 - fposmod(_t * 0.8 + 0.5, 1.0) * 22.0), 14.0, Palette.UI_HIGHLIGHT
		)


func _draw_chest() -> void:
	var wiggle: float = sin(_t * 30.0) * 0.03 if occupied else 0.0
	draw_set_transform(Vector2(0, 30), wiggle, Vector2.ONE)
	HllHouseArt.draw_prop(self, &"toy_chest", Vector2.ZERO, 0.85)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if occupied:
		for dx: float in [-11.0, 11.0]:
			draw_circle(Vector2(dx, -18), 7.0, Palette.INK)
			draw_circle(Vector2(dx, -18), 5.0, Palette.UI_PANEL)
			draw_circle(Vector2(dx + 1.0, -17), 2.4, Palette.INK)


func _draw_flashlight() -> void:
	if used:
		return
	var bob: float = sin(_t * 4.0) * 4.0
	var glow: float = 0.18 + 0.08 * sin(_t * 5.0)
	draw_circle(Vector2(0, -8 + bob), 34.0, Color(Palette.PERFECT, glow))
	draw_circle(Vector2(0, -8 + bob), 22.0, Color(Palette.PERFECT, glow))
	draw_set_transform(Vector2(0, bob), -0.5, Vector2.ONE)
	HllHouseArt.draw_prop(self, &"flashlight", Vector2(0, 14), 0.9)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_sparkle(Vector2(18, -34 + bob))


## A glowing marker with a bouncing arrow, shown at bedtime on the way out.
func _draw_exit_marker(at: Vector2, angle: float) -> void:
	var beat: float = 0.5 + 0.5 * sin(_t * 4.0)
	var glow: Color = Palette.NIGHT_GLOW
	draw_set_transform(at, 0.0, Vector2(1.0, 0.8))
	for i in range(4):
		draw_circle(Vector2.ZERO, 70.0 - i * 14.0 + beat * 8.0, Color(glow, 0.1 + 0.05 * i))
	draw_arc(Vector2.ZERO, 48.0 + beat * 6.0, 0.0, TAU, 40, Color(glow, 0.9), 4.0)
	draw_set_transform(at, angle, Vector2.ONE)
	var hop: float = absf(sin(_t * 5.0)) * 10.0
	var tip := Vector2(36.0 + hop, 0)
	var tri := PackedVector2Array([tip, tip + Vector2(-26, -20), tip + Vector2(-26, 20)])
	draw_colored_polygon(tri, Palette.INK)
	var inner := PackedVector2Array(
		[tip + Vector2(-5, 0), tip + Vector2(-22, -12), tip + Vector2(-22, 12)]
	)
	draw_colored_polygon(inner, glow)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
