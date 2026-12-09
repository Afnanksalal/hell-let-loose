class_name HllInteractable
extends Node2D
## A thing in the house the baby can use with `interact`. Draws itself from
## the house SVG art. Behaviour lives in HllHousehold and HllHouseholdRules.

const HEART: String = "res://assets/environments/night/fx/heal_heart.svg"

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
## Skin of the baby peeking out of the toy chest.
var peek_skin: Color = Palette.SKIN[0]
## Bedtime art variants (crib, toy chest, dog asleep).
var night: bool = false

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
		var ring: Texture2D = HllHouseArt.prop(&"interact_ring", 1.0)
		var w: float = radius * 1.3 * pulse
		draw_texture_rect(
			ring, Rect2(Vector2(-w * 0.5, 8.0 - w * 0.21), Vector2(w, w * 0.42)), false
		)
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
		&"craft_table":
			_draw_craft_table()
		&"memory_box":
			_draw_memory_box()
		&"flashlight":
			_draw_flashlight()
		&"crib":
			HllHouseArt.draw_prop(self, HllHouseArt.variant(&"crib", night), Vector2(0, 56))
		&"blanket":
			if not used:
				_draw_blanket()
		&"window":
			_draw_exit_marker(Vector2(0, -6), -PI * 0.5)
		&"door":
			_draw_exit_marker(Vector2(-20, 0), 0.0)


## A folded blanket on the floor: a soft rounded patch with a stitched edge.
func _draw_blanket() -> void:
	var tint: Color = Palette.ONESIE[2].lerp(Color.WHITE, 0.35)
	var corners := PackedVector2Array(
		[
			Vector2(-26, -6),
			Vector2(-14, -16),
			Vector2(18, -14),
			Vector2(28, -2),
			Vector2(22, 12),
			Vector2(-20, 14)
		]
	)
	draw_colored_polygon(corners, tint)
	draw_polyline(corners + PackedVector2Array([corners[0]]), Palette.INK_SOFT, 2.0)
	if highlighted:
		_sparkle(Vector2(0, -34))


## A low play table with a glue pot and a crooked tower of bits on it.
func _draw_craft_table() -> void:
	var top := Rect2(-38, -30, 76, 14)
	draw_rect(Rect2(-32, -16, 8, 26), Palette.INK_SOFT)
	draw_rect(Rect2(24, -16, 8, 26), Palette.INK_SOFT)
	draw_rect(top, Palette.DAY_ACCENT)
	draw_rect(top, Palette.INK_SOFT, false, 2.0)
	draw_rect(Rect2(-24, -44, 14, 14), Palette.ONESIE[1])
	draw_rect(Rect2(-20, -56, 10, 12), Palette.ONESIE[3])
	draw_circle(Vector2(18, -38), 8.0, Palette.UI_PANEL)
	draw_arc(Vector2(18, -38), 8.0, 0.0, TAU, 16, Palette.INK_SOFT, 2.0)
	if highlighted:
		_sparkle(Vector2(0, -70))


## A shoebox with a heart on the lid and a sock hanging out of it.
func _draw_memory_box() -> void:
	var body := Rect2(-30, -30, 60, 34)
	draw_rect(body, Palette.ONESIE[2])
	draw_rect(body, Palette.INK_SOFT, false, 2.0)
	var lid := Rect2(-34, -40, 68, 12)
	draw_rect(lid, Palette.DAY_ACCENT)
	draw_rect(lid, Palette.INK_SOFT, false, 2.0)
	draw_circle(Vector2(-4, -34), 4.0, Palette.MISS)
	draw_circle(Vector2(4, -34), 4.0, Palette.MISS)
	draw_colored_polygon(
		PackedVector2Array([Vector2(-8, -33), Vector2(8, -33), Vector2(0, -25)]), Palette.MISS
	)
	draw_rect(Rect2(18, -28, 8, 18), Palette.ONESIE[0])
	if highlighted:
		_sparkle(Vector2(0, -64))


func _sparkle(at: Vector2, size: float = 22.0) -> void:
	var s: float = size * (1.0 + 0.2 * sin(_t * 9.0))
	draw_set_transform(at, _t * 1.5, Vector2.ONE)
	draw_texture_rect(
		HllHouseArt.prop(&"sparkle", 1.0), Rect2(Vector2(-s, -s) * 0.5, Vector2(s, s)), false
	)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_vase() -> void:
	HllHouseArt.draw_prop(self, &"vase_table", Vector2(0, 20))
	var base := Vector2(0, -32)
	if used:
		HllHouseArt.draw_prop(self, &"vase_broken", base + Vector2(0, 10))
		return
	draw_set_transform(base, wobble, Vector2.ONE)
	draw_texture_rect(HllHouseArt.prop(&"vase"), Rect2(-22, -68, 44, 70), false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if highlighted:
		_sparkle(Vector2(16, -92))


func _draw_dog() -> void:
	var happy: bool = highlighted or used
	var rock: float = sin(_t * 10.0) * 0.07 if happy else 0.0
	var breathe: float = 1.0 + 0.025 * sin(_t * 2.4)
	var scale_px: float = 0.42
	var size := Vector2(256.0, 208.0) * scale_px
	var art: StringName = &"dog_sleep" if night else (&"dog_happy" if happy else &"dog")
	HllHouseArt.draw_prop(self, &"dog_bed", Vector2(0, 30), 0.9)
	draw_set_transform(Vector2(0, 26), rock, Vector2(1.0 / breathe, breathe))
	var rect := Rect2(Vector2(-size.x * 0.5, -196.0 * scale_px), size)
	draw_texture_rect(HllHouseArt.character(art, scale_px), rect, false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if used:
		var heart: Texture2D = HllHouseArt.texture(HEART, 0.16)
		for k in range(2):
			var rise: float = fposmod(_t * 0.8 + 0.5 * k, 1.0)
			var s: float = 26.0 - 8.0 * k
			var pos := Vector2(-22.0 + 34.0 * k, -48.0 - rise * 22.0)
			draw_texture_rect(
				heart,
				Rect2(pos - Vector2(s, s) * 0.5, Vector2(s, s)),
				false,
				Color(Color.WHITE, 1.0 - rise * 0.6)
			)


func _draw_chest() -> void:
	var wiggle: float = sin(_t * 30.0) * 0.03 if occupied else 0.0
	draw_set_transform(Vector2(0, 30), wiggle, Vector2.ONE)
	if occupied:
		# The baby's head pokes up behind the open chest.
		var side: float = 256.0 * 0.2
		var rect := Rect2(Vector2(-side * 0.5, -side * 0.62 - 38.0), Vector2(side, side))
		draw_texture_rect(HllHouseArt.character(&"baby_head", 0.2), rect, false, peek_skin)
		draw_texture_rect(HllHouseArt.character(&"skin_shading", 0.2), rect, false)
		draw_texture_rect(HllHouseArt.character(&"baby_face_sneaky", 0.2), rect, false)
	HllHouseArt.draw_prop(self, HllHouseArt.variant(&"toy_chest", night), Vector2.ZERO, 0.85)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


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
	_sparkle(Vector2(18, -34 + bob), 26.0)


## A glowing marker with a bouncing arrow, shown at bedtime on the way out.
func _draw_exit_marker(at: Vector2, angle: float) -> void:
	var beat: float = 0.5 + 0.5 * sin(_t * 4.0)
	var glow: Color = Palette.NIGHT_GLOW
	draw_set_transform(at, 0.0, Vector2(1.0, 0.8))
	for i in range(4):
		draw_circle(Vector2.ZERO, 70.0 - i * 14.0 + beat * 8.0, Color(glow, 0.1 + 0.05 * i))
	var ring: Texture2D = HllHouseArt.prop(&"interact_ring", 1.0)
	var w: float = 120.0 + beat * 14.0
	draw_texture_rect(ring, Rect2(Vector2(-w, -w) * 0.5, Vector2(w, w)), false, glow)
	var hop: float = absf(sin(_t * 5.0)) * 10.0
	draw_set_transform(at, angle, Vector2.ONE)
	var arrow: Texture2D = HllHouseArt.texture("res://assets/ui/arrow_right.svg", 0.5)
	draw_texture_rect(arrow, Rect2(Vector2(10.0 + hop, -22.0), Vector2(44, 44)), false)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
