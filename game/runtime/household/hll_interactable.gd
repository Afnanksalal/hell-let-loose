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
		draw_arc(Vector2.ZERO, radius * 0.6 * pulse, 0.0, TAU, 28, Palette.UI_HIGHLIGHT, 3.0)
	match kind:
		&"vase":
			_draw_vase()
		&"dog":
			_draw_dog()
		&"cookie_jar":
			_draw_jar()
		&"toy_chest":
			_draw_chest()
		&"flashlight":
			_draw_flashlight()
		&"crib":
			_draw_crib()
		&"window":
			_draw_window()
		&"door":
			_draw_door()


func _outlined_rect(rect: Rect2, fill: Color) -> void:
	draw_rect(rect.grow(Palette.OUTLINE_PX * 0.5), Palette.INK)
	draw_rect(rect, fill)


func _draw_vase() -> void:
	_outlined_rect(Rect2(-34, -4, 68, 30), Palette.DAY_SHADOW)
	draw_set_transform(Vector2(0, -4), wobble, Vector2.ONE)
	if used:
		draw_colored_polygon(
			PackedVector2Array([Vector2(-16, 0), Vector2(-4, -8), Vector2(2, 0)]), Palette.GOOD
		)
		draw_colored_polygon(
			PackedVector2Array([Vector2(6, 0), Vector2(16, -6), Vector2(20, 2)]), Palette.GOOD
		)
	else:
		draw_circle(Vector2(0, -22), 20.0, Palette.INK)
		draw_circle(Vector2(0, -22), 16.0, Palette.GOOD)
		draw_rect(Rect2(-7, -52, 14, 16), Palette.INK)
		draw_rect(Rect2(-4, -50, 8, 14), Palette.GOOD)
		draw_circle(Vector2(-6, -26), 4.0, Color(Palette.UI_PANEL, 0.7))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_dog() -> void:
	var wag: float = sin(_t * 9.0) * 0.4 if highlighted or used else 0.0
	draw_set_transform(Vector2(0, 20), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, 38.0, Color(Palette.INK, 0.25))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_circle(Vector2(0, 0), 30.0, Palette.INK)
	draw_circle(Vector2(0, 0), 26.0, Palette.DAY_ACCENT.lightened(0.3))
	draw_circle(Vector2(-14, -22), 17.0, Palette.INK)
	draw_circle(Vector2(-14, -22), 13.0, Palette.DAY_FLOOR)
	draw_circle(Vector2(-18, -25), 2.6, Palette.INK)
	draw_circle(Vector2(-9, -25), 2.6, Palette.INK)
	draw_circle(Vector2(-14, -19), 3.6, Palette.INK)
	draw_set_transform(Vector2(26, -6), wag, Vector2.ONE)
	draw_rect(Rect2(0, -4, 22, 8), Palette.INK)
	draw_rect(Rect2(1, -2, 20, 4), Palette.DAY_FLOOR)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if used:
		draw_string(
			ThemeDB.fallback_font,
			Vector2(-8, -50 + sin(_t * 4.0) * 3.0),
			"<3",
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			22,
			Palette.MISS
		)


func _draw_jar() -> void:
	_outlined_rect(Rect2(-18, -26, 36, 48), Color(Palette.UI_PANEL, 0.9))
	_outlined_rect(Rect2(-22, -36, 44, 12), Palette.DAY_ACCENT)
	for p: Vector2 in [Vector2(-6, -4), Vector2(7, 6), Vector2(-3, 12), Vector2(6, -12)]:
		draw_circle(p, 5.0, Palette.INK)
		draw_circle(p, 3.4, Palette.DAY_FLOOR)


func _draw_chest() -> void:
	_outlined_rect(Rect2(-46, -20, 92, 52), Palette.ONESIE[2])
	_outlined_rect(Rect2(-50, -34, 100, 18), Palette.ONESIE[1])
	draw_rect(Rect2(-6, -8, 12, 14), Palette.INK)
	draw_circle(Vector2(-26, 2), 6.0, Palette.ONESIE[3])
	draw_circle(Vector2(26, 2), 6.0, Palette.ONESIE[4])
	if occupied:
		draw_circle(Vector2(-8, -22), 4.0, Palette.UI_PANEL)
		draw_circle(Vector2(8, -22), 4.0, Palette.UI_PANEL)
		draw_circle(Vector2(-8, -22), 2.0, Palette.INK)
		draw_circle(Vector2(8, -22), 2.0, Palette.INK)


func _draw_flashlight() -> void:
	if used:
		return
	var bob: float = sin(_t * 4.0) * 3.0
	draw_set_transform(Vector2(0, bob), -0.5, Vector2.ONE)
	_outlined_rect(Rect2(-6, -16, 12, 30), Palette.ONESIE[1])
	_outlined_rect(Rect2(-10, -26, 20, 12), Palette.ONESIE[0])
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	draw_circle(Vector2(0, -34 + bob), 4.0, Palette.PERFECT)


func _draw_crib() -> void:
	_outlined_rect(Rect2(-84, -50, 168, 108), Palette.UI_PANEL)
	_outlined_rect(Rect2(-72, -38, 144, 84), Palette.ONESIE[0])
	for i in range(8):
		draw_rect(Rect2(-78 + i * 22, -62, 6, 22), Palette.INK)
	draw_circle(Vector2(-40, -6), 14.0, Palette.UI_PANEL)


func _draw_window() -> void:
	_outlined_rect(
		Rect2(-44, -40, 88, 70), Palette.MOONLIGHT if highlighted else Palette.NIGHT_WALL
	)
	draw_rect(Rect2(-2, -40, 4, 70), Palette.INK)
	draw_rect(Rect2(-44, -6, 88, 4), Palette.INK)
	draw_circle(Vector2(-22, -24), 6.0, Palette.UI_PANEL)


func _draw_door() -> void:
	_outlined_rect(Rect2(-30, -70, 60, 140), Palette.DAY_ACCENT)
	draw_circle(Vector2(16, 4), 5.0, Palette.PERFECT)
	draw_rect(Rect2(-18, -56, 36, 34), Color(Palette.MOONLIGHT, 0.8))
