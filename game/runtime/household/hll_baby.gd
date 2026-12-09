class_name HllBaby
extends CharacterBody2D
## The player's baby: waddles with squash and stretch, crawls quietly while
## `sneak` is held, leaves dust puffs. Collision layer 2, walls are layer 1.

const WALK_SPEED: float = 150.0
const SNEAK_SPEED: float = 62.0
const RUSH_MULT: float = 1.8
const RADIUS: float = 14.0
const ART_SCALE: float = 0.22
## Baby art feet line in the 256 px canvas.
const FEET_Y: float = 236.0

## Picks this baby's skin, onesie and hair tuft or hat (see HllBabySprite.look_for_seed).
var look_seed: int = 1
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

var _face: StringName = &"happy"
var _face_left: float = 0.0
var _phase: float = 0.0
var _pop: float = 0.0
var _dust_timer: float = 0.0
var _speed_now: float = 0.0
var _pivot: Node2D
var _sprite: HllBabySprite


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	var shape := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = RADIUS
	shape.shape = circle
	shape.position = Vector2(0, 8)
	add_child(shape)
	_build_art()


func current_speed() -> float:
	var base: float = SNEAK_SPEED if sneaking else WALK_SPEED
	return base * (RUSH_MULT if rush_left > 0.0 else 1.0)


## Holds an expression (`happy`, `sneaky`, `scared`, `determined`) for a while.
func show_face(face: StringName, seconds: float = 1.2) -> void:
	_face = face
	_face_left = seconds


## The expression drawn right now: held faces win, then sneaking, then rushing.
func current_face() -> StringName:
	if _face_left > 0.0:
		return _face
	if sneaking:
		return &"sneaky"
	if rush_left > 0.0:
		return &"determined"
	return &"happy"


## A quick squash-and-stretch pop for feedback.
func pop(strength: float = 1.0) -> void:
	_pop = strength


func _physics_process(delta: float) -> void:
	rush_left = maxf(rush_left - delta, 0.0)
	mischief_left = maxf(mischief_left - delta, 0.0)
	frozen_left = maxf(frozen_left - delta, 0.0)
	_face_left = maxf(_face_left - delta, 0.0)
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
			if HllFx.on_house_event(get_parent(), &"step", position + Vector2(0, 24)) == null:
				HllHouseFx.puff(
					get_parent(), position + Vector2(0, 20), Palette.DAY_SHADOW, 4, 34.0
				)
	visible = not hiding
	_update_art()
	queue_redraw()


## Changes the look and re-dresses the art.
func set_look_seed(value: int) -> void:
	look_seed = value
	if _sprite != null:
		_sprite.apply_look(HllBabySprite.look_for_seed(look_seed))


func _build_art() -> void:
	# The pivot sits at the feet so squash and tilt stay on the floor.
	_pivot = Node2D.new()
	_pivot.position = Vector2(0, 22)
	add_child(_pivot)
	_sprite = HllBabySprite.new()
	_sprite.bob_height = 0.0
	_sprite.set_art_scale(ART_SCALE)
	_sprite.position = Vector2(0, (128.0 - FEET_Y) * ART_SCALE)
	_pivot.add_child(_sprite)
	_sprite.apply_look(HllBabySprite.look_for_seed(look_seed))


func _update_art() -> void:
	var moving: float = clampf(_speed_now / WALK_SPEED, 0.0, 1.5)
	var wave: float = sin(_phase)
	var crouch: float = 0.84 if sneaking else 1.0
	_pivot.scale = Vector2(
		1.0 + 0.1 * wave * moving + 0.35 * _pop, (1.0 - 0.1 * wave * moving - 0.3 * _pop) * crouch
	)
	_pivot.rotation = 0.14 * wave * moving + facing.x * 0.04 * moving
	_pivot.position.x = wave * moving * 2.0
	_pivot.modulate.a = 0.8 if sneaking else 1.0
	_sprite.set_face(String(current_face()))


func _draw() -> void:
	var moving: float = clampf(_speed_now / WALK_SPEED, 0.0, 1.5)
	var wave: float = sin(_phase)
	var sx: float = 1.0 + 0.1 * wave * moving + 0.35 * _pop
	# Blob shadow, then the sugar rush ring. The baby art is a child node.
	draw_set_transform(Vector2(0, 22), 0.0, Vector2(1.0, 0.34))
	draw_circle(Vector2.ZERO, 17.0 * (1.0 + 0.1 * sx), Color(Palette.INK, 0.3))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if rush_left > 0.0:
		draw_arc(Vector2(0, 14), 26.0 + 3.0 * wave, 0.0, TAU, 20, Color(Palette.PERFECT, 0.75), 3.0)
