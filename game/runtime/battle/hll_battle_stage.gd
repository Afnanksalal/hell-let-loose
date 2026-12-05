class_name HllBattleStage
extends Node2D
## Draws the battle picture: room, babies, the haunting, HP bars, popups.
## Pure presentation. The controller feeds it state and calls the juice hooks.

const SIZE := Vector2(960, 540)
const ENEMY_POS := Vector2(790, 330)
const BABY_SLOTS: Array[Vector2] = [Vector2(150, 290), Vector2(255, 335), Vector2(85, 215)]
const STATUS_COLORS := {
	&"sticky": Color("#80ed99"),
	&"sleepy": Color("#a9c8ff"),
	&"hyped": Color("#ffd23f"),
	&"spooked": Color("#ff4fa3"),
	&"cozy": Color("#ff7aa2"),
}

var state: Dictionary = {}
var enemy: HllEnemy
var defs: Dictionary = {}
var active_id: StringName = &""
var party_look: Dictionary = {}

var _time: float = 0.0
var _squash: Dictionary = {}
var _flash: Dictionary = {}
var _disp: Dictionary = {}
var _popups: Array[Dictionary] = []
var _caption: String = ""
var _caption_left: float = 0.0
var _banner: String = ""
var _banner_age: float = 0.0
var _font: Font = ThemeDB.fallback_font


func setup(
	new_state: Dictionary, new_enemy: HllEnemy, new_defs: Dictionary, looks: Dictionary
) -> void:
	state = new_state
	enemy = new_enemy
	defs = new_defs
	party_look = looks
	for id: StringName in state["actors"]:
		_disp[id] = {"front": 1.0, "lag": 1.0, "hold": 0.0}


func actor_pos(id: StringName) -> Vector2:
	if state.is_empty() or state["actors"][id]["side"] == &"enemy":
		return ENEMY_POS + Vector2(0, -120)
	var slot := mini(_party_index(id), BABY_SLOTS.size() - 1)
	return BABY_SLOTS[slot] + Vector2(0, -20)


func hit_actor(id: StringName) -> void:
	_squash[id] = 0.0
	_flash[id] = 1.0


func popup(text: String, pos: Vector2, color: Color, size: int = 30) -> void:
	_popups.append({"text": text, "pos": pos, "color": color, "size": size, "age": 0.0})


func caption(text: String, seconds: float = 2.0) -> void:
	_caption = text
	_caption_left = seconds


func show_banner(text: String) -> void:
	_banner = text
	_banner_age = 0.0


func _process(delta: float) -> void:
	_time += delta
	for id: StringName in _squash.keys():
		_squash[id] += delta
		if _squash[id] > 1.2:
			_squash.erase(id)
	for id: StringName in _flash.keys():
		_flash[id] = maxf(0.0, _flash[id] - delta * 5.0)
	for p in _popups:
		p["age"] += delta
	_popups = _popups.filter(func(p: Dictionary) -> bool: return p["age"] < 1.1)
	_caption_left -= delta
	_banner_age += delta
	if not state.is_empty():
		_step_bars(delta)
	queue_redraw()


func _step_bars(delta: float) -> void:
	for id: StringName in _disp:
		var actor: Dictionary = state["actors"][id]
		var d: Dictionary = _disp[id]
		var target := float(actor["hp"]) / float(actor["max_hp"])
		d["front"] = lerpf(d["front"], target, 1.0 - exp(-16.0 * delta))
		if d["lag"] > d["front"]:
			d["hold"] += delta
			if d["hold"] > 0.5:
				d["lag"] = maxf(d["front"], d["lag"] - delta * 0.7)
		else:
			d["lag"] = d["front"]
			d["hold"] = 0.0


func _party_index(id: StringName) -> int:
	var i := 0
	for other: StringName in state["order"]:
		if state["actors"][other]["side"] == &"enemy":
			continue
		if other == id:
			return i
		i += 1
	return 0


# --- drawing ---------------------------------------------------------------


func _draw() -> void:
	_draw_room()
	if state.is_empty():
		return
	_draw_enemy()
	var i := 0
	for id: StringName in state["order"]:
		if state["actors"][id]["side"] == &"party":
			_draw_baby(id, i)
			i += 1
	_draw_panels()
	for p in _popups:
		_draw_popup(p)
	if _caption_left > 0.0:
		draw_multiline_string_outline(
			_font,
			Vector2(630, 372),
			_caption,
			HORIZONTAL_ALIGNMENT_CENTER,
			310.0,
			20,
			3,
			5,
			Palette.INK
		)
		draw_multiline_string(
			_font,
			Vector2(630, 372),
			_caption,
			HORIZONTAL_ALIGNMENT_CENTER,
			310.0,
			20,
			3,
			Palette.UI_TEXT_NIGHT
		)
	if _banner != "":
		var pop := minf(1.0, _banner_age * 4.0)
		var s := int(30.0 + 50.0 * ease(pop, 0.3) + sin(_time * 5.0) * 3.0)
		_text(Vector2(480, 250), _banner, s, Palette.PERFECT, 8)


func _draw_room() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), Palette.NIGHT_BG)
	draw_rect(Rect2(0, 0, SIZE.x, 250), Palette.NIGHT_WALL)
	for x in range(0, 960, 80):
		draw_rect(Rect2(x, 0, 40, 250), Palette.NIGHT_WALL.lightened(0.05))
	draw_rect(Rect2(0, 250, SIZE.x, 290), Palette.NIGHT_FLOOR)
	for y in [290, 340, 400, 470]:
		draw_line(Vector2(0, y), Vector2(SIZE.x, y), Palette.NIGHT_BG, 3.0)
	draw_line(Vector2(0, 250), Vector2(SIZE.x, 250), Palette.INK, 6.0)
	_ellipse(Vector2(480, 54), 38, 38, Palette.MOONLIGHT, 4.0)
	_ellipse(Vector2(496, 46), 32, 32, Palette.NIGHT_WALL.lightened(0.05), 0.0)
	for k in 14:
		var sx := 40.0 + k * 66.0
		var sy := 30.0 + fmod(k * 53.0, 170.0)
		var tw := 0.5 + 0.5 * sin(_time * 2.0 + k)
		draw_circle(
			Vector2(sx, sy), 2.0 + tw * 2.0, Palette.PERFECT.lerp(Palette.NIGHT_WALL, 1.0 - tw)
		)
	_ellipse(Vector2(200, 330), 190, 60, Palette.NIGHT_GLOW.darkened(0.55), 4.0)


func _ellipse(c: Vector2, rx: float, ry: float, fill: Color, outline: float) -> void:
	var pts := PackedVector2Array()
	for k in 28:
		var a := TAU * k / 28.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, fill)
	if outline > 0.0:
		pts.append(pts[0])
		draw_polyline(pts, Palette.INK, outline, true)


func _poly(pts: PackedVector2Array, fill: Color, outline: float = Palette.OUTLINE_PX) -> void:
	draw_colored_polygon(pts, fill)
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, Palette.INK, outline, true)


func _ball(c: Vector2, r: float, fill: Color, outline: float = Palette.OUTLINE_PX) -> void:
	draw_circle(c, r + outline, Palette.INK)
	draw_circle(c, r, fill)


func _text(pos: Vector2, s: String, size: int, color: Color, outline: int = 5) -> void:
	var at := Vector2(pos.x - 400.0, pos.y)
	draw_string_outline(
		_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 800.0, size, outline, Palette.INK
	)
	draw_string(_font, at, s, HORIZONTAL_ALIGNMENT_CENTER, 800.0, size, color)


func _squash_scale(id: StringName) -> Vector2:
	if not _squash.has(id):
		return Vector2.ONE
	var t: float = _squash[id]
	var k := exp(-6.0 * t) * cos(t * 26.0)
	return Vector2(1.0 + 0.35 * k, 1.0 - 0.35 * k)


func _draw_baby(id: StringName, index: int) -> void:
	var actor: Dictionary = state["actors"][id]
	var down: bool = actor["hp"] <= 0
	var look: Dictionary = party_look.get(id, {})
	var onesie: Color = Palette.ONESIE[int(look.get("onesie", index)) % Palette.ONESIE.size()]
	var skin: Color = Palette.SKIN[int(look.get("skin", index)) % Palette.SKIN.size()]
	var flash: float = _flash.get(id, 0.0)
	onesie = onesie.lerp(Color.WHITE, flash)
	skin = skin.lerp(Color.WHITE, flash)
	var is_active := id == active_id
	var bob := sin(_time * (6.0 if is_active else 2.5) + index) * (6.0 if is_active else 2.5)
	var base := (
		BABY_SLOTS[mini(index, BABY_SLOTS.size() - 1)] + Vector2(0, bob if not down else 14.0)
	)
	_ellipse(
		BABY_SLOTS[mini(index, BABY_SLOTS.size() - 1)] + Vector2(0, 52),
		50,
		12,
		Palette.INK_SOFT,
		0.0
	)
	draw_set_transform(base + Vector2(0, 50), -0.9 if down else 0.0, _squash_scale(id))
	var o := Vector2(0, -50)
	_ball(o + Vector2(-16, 46), 11, skin)
	_ball(o + Vector2(16, 46), 11, skin)
	_ball(o + Vector2(0, 22), 30, onesie)
	_ball(o + Vector2(0, -22), 36, skin)
	draw_arc(o + Vector2(0, -56), 14, PI, TAU, 10, Palette.INK, 5.0, true)
	var eye_y := o.y - 22.0
	var blink := 0.15 if fmod(_time + index * 0.7, 3.0) < 0.12 else 1.0
	for sx in [-13.0, 13.0]:
		if down:
			draw_line(Vector2(sx - 6, eye_y - 6), Vector2(sx + 6, eye_y + 6), Palette.INK, 4.0)
			draw_line(Vector2(sx - 6, eye_y + 6), Vector2(sx + 6, eye_y - 6), Palette.INK, 4.0)
		else:
			_ellipse(Vector2(sx, eye_y), 9, 11 * blink, Color.WHITE, 3.0)
			draw_circle(Vector2(sx + 2, eye_y + 1), 4.5 * blink, Palette.INK)
	_ball(o + Vector2(0, -6), 7, Palette.UI_HIGHLIGHT, 3.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if is_active and not down:
		var tip := base + Vector2(0, -98 + sin(_time * 8.0) * 5.0)
		_poly(
			PackedVector2Array([tip, tip + Vector2(-13, -18), tip + Vector2(13, -18)]),
			Palette.UI_HIGHLIGHT
		)


func _draw_enemy() -> void:
	var id: StringName = enemy.id
	if state["actors"][id]["hp"] <= 0:
		return
	var flash: float = _flash.get(id, 0.0)
	var sway := sin(_time * 1.8) * 0.04
	draw_set_transform(ENEMY_POS, sway, _squash_scale(id))
	_ellipse(Vector2(0, 8), 110, 16, Palette.INK_SOFT, 0.0)
	if enemy.look == &"mobile":
		_draw_mobile(flash)
	else:
		_draw_sock(flash)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_sock(flash: float) -> void:
	var body := Color("#f8f1ff").lerp(Color.WHITE, flash)
	var pts := PackedVector2Array(
		[
			Vector2(-45, -240),
			Vector2(45, -240),
			Vector2(48, -90),
			Vector2(78, -62),
			Vector2(82, -15),
			Vector2(40, 0),
			Vector2(-90, 0),
			Vector2(-122, -25),
			Vector2(-100, -62),
			Vector2(-45, -88),
		]
	)
	_poly(pts, body)
	draw_rect(Rect2(-45, -240, 90, 26), Palette.NIGHT_HAUNT.lerp(Color.WHITE, flash))
	draw_rect(Rect2(-45, -190, 92, 16), Palette.UI_HIGHLIGHT.lerp(Color.WHITE, flash))
	draw_polyline(PackedVector2Array([Vector2(-45, -240), Vector2(-45, -88)]), Palette.INK, 5.0)
	draw_polyline(PackedVector2Array([Vector2(45, -240), Vector2(48, -90)]), Palette.INK, 5.0)
	draw_line(Vector2(-45, -214), Vector2(45, -214), Palette.INK, 4.0)
	var look := Vector2(sin(_time * 2.0), cos(_time * 1.3)) * 4.0
	_ball(Vector2(-18, -148), 19, Color.WHITE)
	_ball(Vector2(24, -154), 15, Color.WHITE)
	draw_circle(Vector2(-18, -148) + look, 8, Palette.INK)
	draw_circle(Vector2(24, -154) + look, 6, Palette.INK)
	var teeth := PackedVector2Array()
	for k in 9:
		teeth.append(Vector2(-34 + k * 8.5, -108 + (8.0 if k % 2 == 0 else -6.0)))
	teeth.append(Vector2(34, -90))
	teeth.append(Vector2(-34, -90))
	_poly(teeth, Palette.INK_SOFT, 4.0)
	var wave := sin(_time * 5.0) * 14.0
	draw_line(Vector2(48, -130), Vector2(95, -170 + wave), Palette.INK, 10.0)
	draw_line(Vector2(48, -130), Vector2(95, -170 + wave), body, 5.0)
	_ball(Vector2(98, -172 + wave), 9, body)
	draw_line(Vector2(-40, -70), Vector2(-75, -105), Palette.INK, 5.0)
	draw_line(Vector2(-75, -70), Vector2(-60, -85), Palette.INK, 5.0)


func _draw_mobile(flash: float) -> void:
	var c := Vector2(0, -190)
	draw_line(c, Vector2(0, -420), Palette.INK, 9.0)
	draw_line(c, Vector2(0, -420), Palette.MOONLIGHT, 4.0)
	for k in 3:
		var a := _time * 0.7 + k * TAU / 3.0
		var tip := c + Vector2(cos(a) * 130.0, sin(a) * 38.0 + 30.0)
		draw_line(c, tip, Palette.INK, 12.0)
		draw_line(c, tip, Palette.NIGHT_GLOW.lerp(Color.WHITE, flash), 6.0)
		var drop := tip + Vector2(0, 34)
		draw_line(tip, drop, Palette.INK, 4.0)
		if k == 0:
			_ghost(drop, flash)
		elif k == 1:
			_ball(drop, 19, Palette.MOONLIGHT.lerp(Color.WHITE, flash))
			draw_circle(drop + Vector2(8, -4), 15, Palette.NIGHT_BG)
		else:
			_star(drop, 22, Palette.PERFECT.lerp(Color.WHITE, flash))
	_ball(c, 56, Palette.NIGHT_FLOOR.lerp(Color.WHITE, flash))
	var glow := 0.6 + 0.4 * sin(_time * 4.0)
	for sx in [-20.0, 20.0]:
		_ellipse(
			c + Vector2(sx, -8), 11, 14, Palette.NIGHT_HAUNT.lerp(Color.WHITE, glow * 0.4), 3.0
		)
	var grin := PackedVector2Array()
	for k in 7:
		grin.append(c + Vector2(-26 + k * 8.7, 18 + (7.0 if k % 2 == 0 else 0.0)))
	for k in 7:
		grin.append(c + Vector2(26 - k * 8.7, 28 + sin(k) * 2.0))
	_poly(grin, Palette.UI_PANEL, 3.0)


func _ghost(c: Vector2, flash: float) -> void:
	var pts := PackedVector2Array()
	for k in 11:
		var a := PI + PI * k / 10.0
		pts.append(c + Vector2(cos(a) * 22.0, sin(a) * 22.0 - 2.0))
	for k in 5:
		pts.append(c + Vector2(22.0 - k * 11.0, 22.0 + (7.0 if k % 2 == 0 else 0.0)))
	_poly(pts, Color.WHITE.lerp(Palette.PERFECT, flash), 4.0)
	draw_circle(c + Vector2(-8, -4), 3.5, Palette.INK)
	draw_circle(c + Vector2(8, -4), 3.5, Palette.INK)


func _star(c: Vector2, r: float, fill: Color) -> void:
	var pts := PackedVector2Array()
	for k in 10:
		var a := -PI / 2.0 + k * PI / 5.0 + _time
		var rr := r if k % 2 == 0 else r * 0.45
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	_poly(pts, fill, 4.0)


func _draw_panels() -> void:
	var i := 0
	for id: StringName in state["order"]:
		var actor: Dictionary = state["actors"][id]
		if actor["side"] == &"enemy":
			_draw_panel(Rect2(640, 14, 306, 52), id, Palette.NIGHT_HAUNT)
		else:
			var color: Color = Palette.ONESIE[int(party_look.get(id, {}).get("onesie", i)) % 8]
			_draw_panel(Rect2(14, 14 + i * 58, 306, 52), id, color)
			i += 1


func _draw_panel(rect: Rect2, id: StringName, accent: Color) -> void:
	var actor: Dictionary = state["actors"][id]
	var d: Dictionary = _disp[id]
	draw_rect(rect.grow(Palette.OUTLINE_PX * 0.5), Palette.INK)
	draw_rect(rect, Palette.UI_PANEL_NIGHT)
	draw_rect(Rect2(rect.position, Vector2(8, rect.size.y)), accent)
	if id == active_id:
		draw_rect(rect.grow(2.0), Palette.UI_HIGHLIGHT, false, 3.0)
	var name_pos := rect.position + Vector2(16, 20)
	draw_string(
		_font, name_pos, actor["name"], HORIZONTAL_ALIGNMENT_LEFT, 200.0, 17, Palette.UI_TEXT_NIGHT
	)
	var bar := Rect2(rect.position + Vector2(16, 28), Vector2(rect.size.x - 28, 14))
	draw_rect(bar.grow(3.0), Palette.INK)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * d["lag"], bar.size.y)), Palette.UI_PANEL)
	var ratio: float = d["front"]
	var fill := Palette.GOOD if ratio > 0.5 else (Palette.PERFECT if ratio > 0.25 else Palette.MISS)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), fill)
	var hp_text := "%d/%d" % [actor["hp"], actor["max_hp"]]
	draw_string(
		_font,
		name_pos + Vector2(110, 0),
		hp_text,
		HORIZONTAL_ALIGNMENT_RIGHT,
		160.0,
		15,
		Palette.UI_TEXT_NIGHT
	)
	var x := rect.position.x + 90.0
	for sid: StringName in actor["statuses"]:
		var chip := Rect2(x, rect.position.y + 5.0, 62, 15)
		draw_rect(chip.grow(2.0), Palette.INK)
		draw_rect(chip, STATUS_COLORS.get(sid, Palette.OK))
		var label := "%s %d" % [defs[sid].icon_text, actor["statuses"][sid]]
		draw_string(
			_font,
			chip.position + Vector2(4, 12),
			label,
			HORIZONTAL_ALIGNMENT_LEFT,
			60.0,
			12,
			Palette.INK
		)
		x += 68.0


func _draw_popup(p: Dictionary) -> void:
	var age: float = p["age"]
	var pop := ease(minf(1.0, age * 7.0), 0.25)
	var size := int(float(p["size"]) * (0.5 + 0.7 * pop))
	var rise := Vector2(0, -50.0 * ease(minf(1.0, age), 0.4))
	var col: Color = p["color"]
	col.a = 1.0 - maxf(0.0, (age - 0.7) / 0.4)
	_text(p["pos"] + rise, p["text"], size, col, 6)
