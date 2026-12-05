class_name HllBabyBadge
extends Control
## A round baby portrait drawn in code: onesie color picks the player, thick plum outline.

var onesie: Color = Palette.ONESIE[0]
var skin: Color = Palette.SKIN[0]
var is_ready: bool = false:
	set(value):
		if value != is_ready:
			is_ready = value
			_hop()

var _time: float = 0.0
var _hop_offset: float = 0.0
var _squash: float = 1.0


func _init() -> void:
	custom_minimum_size = Vector2(120, 120)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


## Cheerful squash and stretch hop, used when the ready flag flips.
func _hop() -> void:
	var tween := create_tween()
	tween.tween_property(self, "_squash", 0.8, 0.08)
	tween.tween_property(self, "_squash", 1.15, 0.1)
	tween.tween_property(self, "_squash", 1.0, 0.2).set_trans(Tween.TRANS_BACK)
	var jump := create_tween()
	jump.tween_property(self, "_hop_offset", -18.0, 0.18).set_ease(Tween.EASE_OUT)
	jump.tween_property(self, "_hop_offset", 0.0, 0.22).set_trans(Tween.TRANS_BOUNCE)


func _draw() -> void:
	var bob: float = sin(_time * (6.0 if is_ready else 2.5)) * (4.0 if is_ready else 2.0)
	var c := Vector2(size.x * 0.5, size.y * 0.55 + bob + _hop_offset)
	var sx: float = 1.0 / _squash
	var sy: float = _squash
	draw_set_transform(c, 0.0, Vector2(sx, sy))
	var o: float = Palette.OUTLINE_PX
	# Onesie body.
	var body := Vector2(0, 30)
	draw_circle(body, 34.0 + o, Palette.INK)
	draw_circle(body, 34.0, onesie)
	draw_circle(body + Vector2(0, 8), 7.0, onesie.lightened(0.35))
	# Head.
	var head := Vector2(0, -14)
	draw_circle(head, 32.0 + o, Palette.INK)
	draw_circle(head, 32.0, skin)
	# Hair tuft.
	draw_arc(head + Vector2(0, -30), 9.0, PI * 1.1, PI * 1.9, 12, Palette.INK, o)
	# Cheeks, eyes, mouth.
	draw_circle(head + Vector2(-20, 8), 6.0, Color(1.0, 0.55, 0.6, 0.55))
	draw_circle(head + Vector2(20, 8), 6.0, Color(1.0, 0.55, 0.6, 0.55))
	var blink: bool = fmod(_time, 3.0) > 2.88
	for side in [-1.0, 1.0]:
		var eye: Vector2 = head + Vector2(side * 12.0, -2.0)
		if blink:
			draw_line(eye + Vector2(-5, 0), eye + Vector2(5, 0), Palette.INK, 3.0)
		else:
			draw_circle(eye, 6.0, Palette.INK)
			draw_circle(eye + Vector2(-2, -2), 2.0, Color.WHITE)
	if is_ready:
		draw_arc(head + Vector2(0, 8), 10.0, 0.15, PI - 0.15, 12, Palette.INK, 3.0)
	else:
		draw_circle(head + Vector2(0, 14), 4.0, Palette.INK)
	draw_set_transform(Vector2.ZERO)
