class_name HllBaby
extends CharacterBody2D
## The player's baby: waddles with squash and stretch, crawls quietly while
## `sneak` is held, leaves dust puffs. Collision layer 2, walls are layer 1.

const WALK_SPEED: float = 150.0
const SNEAK_SPEED: float = 62.0
const RUSH_MULT: float = 1.8
const RADIUS: float = 14.0

var onesie: Color = Palette.ONESIE[0]
var skin: Color = Palette.SKIN[0]
var sneaking: bool = false
var hiding: bool = false
var input_enabled: bool = true
var facing: Vector2 = Vector2.DOWN
## Seconds left of sugar rush speed.
var rush_left: float = 0.0
## Seconds the baby cannot move (after a plop).
var frozen_left: float = 0.0
## Seconds left in which being seen counts as mischief.
var mischief_left: float = 0.0

var _phase: float = 0.0
var _pop: float = 0.0
var _dust_timer: float = 0.0
var _speed_now: float = 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = RADIUS
	shape.shape = circle
	shape.position = Vector2(0, 8)
	add_child(shape)


func current_speed() -> float:
	var base: float = SNEAK_SPEED if sneaking else WALK_SPEED
	return base * (RUSH_MULT if rush_left > 0.0 else 1.0)


## A quick squash-and-stretch pop for feedback.
func pop(strength: float = 1.0) -> void:
	_pop = strength


func _physics_process(delta: float) -> void:
	rush_left = maxf(rush_left - delta, 0.0)
	mischief_left = maxf(mischief_left - delta, 0.0)
	frozen_left = maxf(frozen_left - delta, 0.0)
	_pop = move_toward(_pop, 0.0, delta * 3.0)
	var dir := Vector2.ZERO
	if input_enabled and frozen_left <= 0.0 and not hiding:
		dir = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		sneaking = Input.is_action_pressed("sneak")
	velocity = dir * current_speed()
	move_and_slide()
	_speed_now = velocity.length()
	if dir != Vector2.ZERO:
		facing = facing.lerp(dir.normalized(), 1.0 - exp(-14.0 * delta)).normalized()
		_phase += _speed_now * delta * (0.09 if not sneaking else 0.12)
		_dust_timer -= delta
		if _dust_timer <= 0.0 and not sneaking:
			_dust_timer = 0.22
			HllHouseFx.puff(get_parent(), position + Vector2(0, 20), Palette.DAY_SHADOW, 4, 34.0)
	visible = not hiding
	queue_redraw()


func _draw() -> void:
	var moving: float = clampf(_speed_now / WALK_SPEED, 0.0, 1.5)
	var wave: float = sin(_phase)
	var crawl: float = 0.8 if sneaking else 1.0
	var sx: float = 1.0 + 0.09 * wave * moving + 0.35 * _pop
	var sy: float = (1.0 - 0.09 * wave * moving - 0.3 * _pop) * crawl
	var tilt: float = 0.12 * wave * moving
	var alpha: float = 0.85 if sneaking else 1.0
	var ink := Color(Palette.INK, alpha)
	# Ground shadow.
	draw_set_transform(Vector2(0, 22), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, 16.0, Color(Palette.INK, 0.28))
	# Body, anchored at the feet so squash stays on the floor.
	draw_set_transform(Vector2(0, 22), tilt, Vector2(sx, sy))
	var body_c := Vector2(0, -14)
	var head_c := Vector2(0, -34)
	draw_circle(body_c, 15.0 + Palette.OUTLINE_PX * 0.5, ink)
	draw_circle(head_c, 14.0 + Palette.OUTLINE_PX * 0.5, ink)
	draw_circle(body_c, 15.0, Color(onesie, alpha))
	draw_circle(head_c, 14.0, Color(skin, alpha))
	# Diaper bump, cheeks, eyes.
	draw_circle(Vector2(0, -6), 9.0, Color(Palette.UI_PANEL, alpha))
	draw_circle(head_c + Vector2(-8, 4), 3.0, Color(Palette.DAY_ACCENT, 0.7 * alpha))
	draw_circle(head_c + Vector2(8, 4), 3.0, Color(Palette.DAY_ACCENT, 0.7 * alpha))
	var look: Vector2 = facing * 3.0
	draw_circle(head_c + Vector2(-5, -1) + look, 2.6, ink)
	draw_circle(head_c + Vector2(5, -1) + look, 2.6, ink)
	# Single tuft of hair.
	draw_arc(head_c + Vector2(0, -13), 5.0, PI, TAU, 8, ink, 2.5)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if rush_left > 0.0:
		draw_arc(Vector2(0, 0), 30.0 + 4.0 * wave, 0.0, TAU, 20, Color(Palette.PERFECT, 0.7), 3.0)
