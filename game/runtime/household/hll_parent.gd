class_name HllParent
extends Node2D
## The parent NPC. Walks a route between rooms with pauses, shows a soft
## wedge vision cone, rushes to investigate noise and reacts with a big "!".
## Vision itself is decided by HllHouseholdRules.parent_sees.

enum Mode { PATROL, PAUSE, INVESTIGATE, REACT }

const BASE_SPEED: float = 70.0
const INVESTIGATE_MULT: float = 2.2
## How tall the parent stands on screen.
const HEIGHT: float = HllCharacterScale.HOUSE_PARENT
const FEET_DROP: float = 30.0

var view_range: float = 250.0
var half_angle_deg: float = 30.0
var speed_mult: float = 1.0
var facing: Vector2 = Vector2.RIGHT
var night: bool = false
var mode: Mode = Mode.PATROL
## Set by `catch_baby`: the alert plays the "caught you" anim instead of the startle.
var catching: bool = false

var _route: Array[Dictionary] = []
var _index: int = 0
var _timer: float = 0.0
var _target: Vector2 = Vector2.ZERO
var _alert_pop: float = 0.0
var _bob: float = 0.0
var _moving: bool = false
var _t: float = 0.0
var _flip: bool = false
var _alert_t: float = 10.0
var _line: String = ""
var _line_left: float = 0.0
var _line_t: float = 0.0
var _cone: HllDrawProxy
var _overlay: HllDrawProxy
var _bubble_box: StyleBoxFlat
## The parent on duty (HllCast.parent_rig): mom by day, dad on the night watch.
var _actor: HllRigActor = null
var _actor_id: StringName = &""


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
	catching = false
	mode = Mode.REACT
	_timer = seconds
	_alert_pop = 1.0
	_alert_t = 0.0


## The parent has caught the baby: the alert with the "caught you" pose.
func catch_baby(seconds: float = 1.6) -> void:
	alert(seconds)
	catching = true


## The Voice id of the parent on duty, so a line is spoken by the one on screen.
func voice_id() -> StringName:
	return HllCast.parent_voice(night)


## Shows a speech bubble over the parent for a few seconds.
func say(text: String, seconds: float = 2.2) -> void:
	_line = text
	_line_left = seconds
	_line_t = 0.0


func is_alerted() -> bool:
	return mode == Mode.REACT or mode == Mode.INVESTIGATE


func _ready() -> void:
	_bubble_box = StyleBoxFlat.new()
	_bubble_box.bg_color = Palette.UI_PANEL
	_bubble_box.border_color = Palette.INK
	_bubble_box.set_border_width_all(int(Palette.OUTLINE_PX))
	_bubble_box.set_corner_radius_all(16)
	_cone = HllDrawProxy.new()
	_cone.z_index = -5
	_cone.painter = _paint_cone
	add_child(_cone)
	_overlay = HllDrawProxy.new()
	_overlay.z_index = 60
	_overlay.painter = _paint_overlay
	add_child(_overlay)


func _process(delta: float) -> void:
	_t += delta
	_alert_t += delta
	_line_t += delta
	_line_left = maxf(_line_left - delta, 0.0)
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
	if absf(facing.x) > 0.25:
		_flip = facing.x < 0.0
	queue_redraw()
	_cone.queue_redraw()
	_overlay.queue_redraw()
	_update_actor()


## The rig anim for this moment: caught, alerted, searching, walking or standing.
func _anim() -> StringName:
	if mode == Mode.REACT:
		return &"catch" if catching else &"alert"
	if mode == Mode.INVESTIGATE:
		return &"flashlight_search" if night else &"suspicious_look"
	if _moving:
		return &"patrol_walk"
	return &"idle"


## Shows the parent on duty and plays what they are doing.
func _update_actor() -> void:
	var wanted := HllCast.parent_rig(night)
	if _actor == null or _actor_id != wanted:
		if _actor != null:
			remove_child(_actor)
			_actor.queue_free()
		_actor_id = wanted
		_actor = HllRigActor.create(
			wanted, HEIGHT, [HllCast.parent_voice(night)] as Array[StringName]
		)
		if _actor != null:
			add_child(_actor)
	if _actor == null:
		return
	var bob: float = absf(sin(_bob)) * 3.5 if _moving else 0.0
	var hop: float = 0.0
	if _alert_t < 0.5:
		hop = absf(sin(_alert_t * 18.0)) * 10.0 * (1.0 - _alert_t * 2.0)
	_actor.position = Vector2(0, FEET_DROP - bob - hop)
	_actor.set_flip(_flip)
	_actor.play_first([_anim(), &"walk" if _moving else &"idle", &"idle"])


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


## Only the ground shadow is drawn here; the parent is a rig (`_update_actor`).
func _draw() -> void:
	var hop: float = 0.0
	if _alert_t < 0.5:
		hop = absf(sin(_alert_t * 18.0)) * 10.0 * (1.0 - _alert_t * 2.0)
	draw_set_transform(Vector2(0, FEET_DROP), 0.0, Vector2(1.0, 0.3))
	draw_circle(Vector2.ZERO, 30.0 - hop * 0.4, Color(Palette.INK, 0.3))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The vision wedge: a soft gradient on the floor, red and pulsing when alerted.
func _paint_cone(canvas: CanvasItem) -> void:
	var alerted: bool = is_alerted()
	var col: Color = Palette.MISS if alerted else Palette.UI_PANEL
	var pulse: float = 0.78 + 0.22 * sin(_t * 14.0) if alerted else 1.0
	var apex_a: float = (0.65 if alerted else 0.7) * pulse
	var poly: PackedVector2Array = HllHouseholdRules.vision_polygon(
		facing, view_range, half_angle_deg, 16
	)
	var colors := PackedColorArray([Color(col, apex_a)])
	for i in range(1, poly.size()):
		colors.append(Color(col, 0.3 * pulse))
	canvas.draw_polygon(poly, colors)
	var inner: PackedVector2Array = HllHouseholdRules.vision_polygon(
		facing, view_range * 0.5, half_angle_deg * 0.75, 12
	)
	var inner_colors := PackedColorArray([Color(col, apex_a * 0.8)])
	for i in range(1, inner.size()):
		inner_colors.append(Color(col, 0.0))
	canvas.draw_polygon(inner, inner_colors)
	var edge := Color(Palette.INK if not alerted else col, (0.8 if alerted else 0.5) * pulse)
	canvas.draw_line(Vector2.ZERO, poly[1], edge, 2.5)
	canvas.draw_line(Vector2.ZERO, poly[poly.size() - 1], edge, 2.5)
	canvas.draw_polyline(poly.slice(1), Color(col, edge.a * 0.5), 2.0)


## The bouncy "!" and the speech bubble, drawn above everything.
func _paint_overlay(canvas: CanvasItem) -> void:
	var top: float = FEET_DROP - HEIGHT - 8.0
	if mode == Mode.REACT or mode == Mode.INVESTIGATE:
		var spring: float = 1.0 + 0.55 * exp(-5.0 * _alert_t) * cos(17.0 * _alert_t)
		var c := Vector2(0, top - 26.0 - absf(sin(_t * 9.0)) * 4.0)
		canvas.draw_set_transform(c, 0.0, Vector2(spring, spring))
		canvas.draw_circle(Vector2.ZERO, 22.0, Palette.INK)
		canvas.draw_circle(Vector2.ZERO, 18.0, Palette.MISS)
		canvas.draw_rect(Rect2(-3.5, -13, 7, 15), Palette.UI_PANEL)
		canvas.draw_circle(Vector2(0, 9), 4.0, Palette.UI_PANEL)
		canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if _line_left > 0.0 and _line != "":
		_draw_bubble(canvas, Vector2(0, top - 86.0))


func _draw_bubble(canvas: CanvasItem, at: Vector2) -> void:
	var font: Font = ThemeDB.fallback_font
	var size_px: int = 20
	var text_w: float = font.get_string_size(_line, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var pop: float = clampf(_line_t / 0.16, 0.0, 1.0)
	var s: float = 1.0 + 0.2 * sin(pop * PI) - (1.0 - pop) * 0.6
	var fade: float = clampf(_line_left / 0.3, 0.0, 1.0)
	var rect := Rect2(Vector2(-text_w * 0.5 - 16.0, -22.0), Vector2(text_w + 32.0, 44.0))
	canvas.draw_set_transform(at + Vector2(0, 22.0 * (1.0 - s)), 0.0, Vector2(s, s))
	canvas.draw_style_box(_bubble_box, rect)
	var tail := PackedVector2Array([Vector2(-10, 20), Vector2(10, 20), Vector2(0, 38)])
	canvas.draw_colored_polygon(tail, Palette.INK)
	canvas.draw_colored_polygon(
		PackedVector2Array([Vector2(-6, 18), Vector2(6, 18), Vector2(0, 30)]), Palette.UI_PANEL
	)
	canvas.draw_string(
		font,
		Vector2(-text_w * 0.5, 7.0),
		_line,
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		size_px,
		Color(Palette.INK, fade)
	)
	canvas.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
