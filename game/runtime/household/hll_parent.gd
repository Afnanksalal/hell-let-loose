class_name HllParent
extends Node2D
## The parent NPC. Walks a route between rooms with pauses, shows a soft
## wedge vision cone, rushes to investigate noise and reacts with a big "!".
## Vision itself is decided by HllHouseholdRules.parent_sees.

enum Mode { PATROL, PAUSE, INVESTIGATE, REACT }

const BASE_SPEED: float = 70.0
const INVESTIGATE_MULT: float = 2.2

var view_range: float = 250.0
var half_angle_deg: float = 30.0
var speed_mult: float = 1.0
var facing: Vector2 = Vector2.RIGHT
var night: bool = false
var mode: Mode = Mode.PATROL

var _route: Array[Dictionary] = []
var _index: int = 0
var _timer: float = 0.0
var _target: Vector2 = Vector2.ZERO
var _alert_pop: float = 0.0
var _bob: float = 0.0
var _moving: bool = false


## Route entries: {"pos": Vector2, "pause": float}.
func set_route(route: Array[Dictionary]) -> void:
	_route = route
	_index = 0
	mode = Mode.PATROL
	if not _route.is_empty():
		_target = _route[0]["pos"]


func investigate(pos: Vector2) -> void:
	_target = pos
	mode = Mode.INVESTIGATE


## Stops to react: shows the big "!" for `seconds`.
func alert(seconds: float = 1.4) -> void:
	mode = Mode.REACT
	_timer = seconds
	_alert_pop = 1.0


func is_alerted() -> bool:
	return mode == Mode.REACT or mode == Mode.INVESTIGATE


func _process(delta: float) -> void:
	_alert_pop = move_toward(_alert_pop, 0.0, delta * 2.5)
	_moving = false
	match mode:
		Mode.PATROL:
			_walk_to(_target, BASE_SPEED * speed_mult, delta)
			if position.distance_to(_target) < 6.0:
				_timer = float(_route[_index].get("pause", 0.0)) if not _route.is_empty() else 0.0
				mode = Mode.PAUSE
		Mode.PAUSE:
			_timer -= delta
			if _timer <= 0.0:
				_advance_route()
		Mode.INVESTIGATE:
			_walk_to(_target, BASE_SPEED * INVESTIGATE_MULT * speed_mult, delta)
			if position.distance_to(_target) < 10.0:
				alert(2.0)
		Mode.REACT:
			_timer -= delta
			if _timer <= 0.0:
				_resume_nearest()
	queue_redraw()


func _advance_route() -> void:
	if _route.is_empty():
		return
	_index = (_index + 1) % _route.size()
	_target = _route[_index]["pos"]
	mode = Mode.PATROL


func _resume_nearest() -> void:
	if _route.is_empty():
		mode = Mode.PAUSE
		return
	var best: int = 0
	var best_d: float = INF
	for i in range(_route.size()):
		var d: float = position.distance_to(_route[i]["pos"])
		if d < best_d:
			best_d = d
			best = i
	_index = best
	_target = _route[_index]["pos"]
	mode = Mode.PATROL


func _walk_to(target: Vector2, speed: float, delta: float) -> void:
	var offset: Vector2 = target - position
	if offset.length() < 1.0:
		return
	var dir: Vector2 = offset.normalized()
	position += dir * minf(speed * delta, offset.length())
	facing = facing.lerp(dir, 1.0 - exp(-7.0 * delta)).normalized()
	_bob += delta * speed * 0.07
	_moving = true


func _draw() -> void:
	var cone_col: Color = Palette.NIGHT_HAUNT if night else Palette.UI_HIGHLIGHT
	var alert_boost: float = 0.12 if is_alerted() else 0.0
	var poly: PackedVector2Array = HllHouseholdRules.vision_polygon(
		facing, view_range, half_angle_deg
	)
	draw_colored_polygon(poly, Color(cone_col, 0.16 + alert_boost))
	var inner: PackedVector2Array = HllHouseholdRules.vision_polygon(
		facing, view_range * 0.55, half_angle_deg * 0.7
	)
	draw_colored_polygon(inner, Color(cone_col, 0.14))
	draw_polyline(poly, Color(cone_col, 0.5), 2.0)
	draw_line(poly[poly.size() - 1], Vector2.ZERO, Color(cone_col, 0.5), 2.0)
	# Parent body: tall, readable silhouette.
	var bob: float = absf(sin(_bob)) * 3.0 if _moving else 0.0
	draw_set_transform(Vector2(0, 30), 0.0, Vector2(1.0, 0.35))
	draw_circle(Vector2.ZERO, 22.0, Color(Palette.INK, 0.28))
	draw_set_transform(Vector2(0, 30 - bob), 0.0, Vector2.ONE)
	var robe: Color = Palette.INK_SOFT if night else Palette.DAY_ACCENT
	var ink: Color = Palette.INK
	var body_c := Vector2(0, -22)
	var head_c := Vector2(0, -58)
	draw_circle(body_c, 22.0 + 2.0, ink)
	draw_circle(head_c, 15.0 + 2.0, ink)
	draw_circle(body_c, 22.0, robe)
	draw_circle(head_c, 15.0, Palette.SKIN[1])
	draw_arc(head_c + Vector2(0, -2), 16.0, PI, TAU, 12, ink, 6.0)
	var look: Vector2 = facing * 4.0
	draw_circle(head_c + Vector2(-5, 0) + look, 2.4, ink)
	draw_circle(head_c + Vector2(5, 0) + look, 2.4, ink)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if mode == Mode.REACT or mode == Mode.INVESTIGATE:
		_draw_exclaim()


func _draw_exclaim() -> void:
	var s: float = 1.0 + 0.5 * _alert_pop
	var c := Vector2(0, -112)
	draw_set_transform(c, 0.0, Vector2(s, s))
	draw_circle(Vector2.ZERO, 20.0, Palette.INK)
	draw_circle(Vector2.ZERO, 16.0, Palette.MISS)
	draw_rect(Rect2(-3, -11, 6, 13), Palette.UI_PANEL)
	draw_circle(Vector2(0, 8), 3.4, Palette.UI_PANEL)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
