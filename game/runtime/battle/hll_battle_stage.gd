class_name HllBattleStage
extends Node2D
## Draws the battle picture: stage, babies, the haunting, HP bars, popups.
## Pure presentation. The controller feeds it state and calls the juice hooks.

const SIZE := Vector2(960, 540)
## Where the enemy's feet land, on the stage's pink glow spot.
const ENEMY_FEET := Vector2(750, 372)
## Where the haunted mobile's hook ring hangs.
const MOBILE_HOOK := Vector2(750, 80)
## Where each baby's feet land. The first slot is the stage's teal glow spot.
const BABY_SLOTS: Array[Vector2] = [Vector2(150, 458), Vector2(262, 428), Vector2(62, 416)]
const BABY_SCALE := 0.6
const ENEMY_SCALE := 0.5
const STATUS_COLORS := {
	&"sticky": Color("#80ed99"),
	&"sleepy": Color("#a9c8ff"),
	&"hyped": Color("#ffd23f"),
	&"spooked": Color("#ff4fa3"),
	&"cozy": Color("#ff7aa2"),
}
const BAR_W := 280.0
const BAR_SCALE := BAR_W / 400.0
const WISP_COUNT := 4
const FX_LIFE := {&"hit_spark": 0.4, &"star_burst": 0.7, &"heal_heart": 1.0}
const FX_SIZE := {&"hit_spark": 120.0, &"star_burst": 170.0, &"heal_heart": 44.0}
const FX_NATURAL := {
	&"hit_spark": Vector2(256, 256),
	&"star_burst": Vector2(256, 256),
	&"heal_heart": Vector2(192, 192),
}

var state: Dictionary = {}
var enemy: HllEnemy
## The art the enemy is drawn with: its own, or a stand-in chosen by its look (bosses).
var art_id: StringName = &""
var defs: Dictionary = {}
var active_id: StringName = &""
## &"won" or &"lost" once the battle is over, so babies cheer or flop.
var finale: StringName = &""
var party_look: Dictionary = {}
## The enemy's announced action, already localized. Empty hides the plate.
var intent_text: String = ""

var _time: float = 0.0
var _squash: Dictionary = {}
var _flash: Dictionary = {}
var _poses: Dictionary = {}
var _disp: Dictionary = {}
var _popups: Array[Dictionary] = []
var _fx: Array[Dictionary] = []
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
	art_id = HllBattleArt.enemy_art(new_enemy)
	defs = new_defs
	party_look = looks
	for id: StringName in state["actors"]:
		_disp[id] = {"front": 1.0, "lag": 1.0, "hold": 0.0}


## Where to show something that happens to id. An event with no one in the party as its
## target (a surge, an enemy's own move) shows at the enemy.
func actor_pos(id: StringName) -> Vector2:
	var actors: Dictionary = state.get("actors", {})
	if not actors.has(id) or actors[id]["side"] == &"enemy":
		return ENEMY_FEET + Vector2(0, -110)
	return _slot(_party_index(id)) + Vector2(0, -95)


func hit_actor(id: StringName) -> void:
	_squash[id] = 0.0
	_flash[id] = 1.0
	set_pose(id, &"hurt", 0.55)
	_spawn_fx(&"hit_spark", actor_pos(id))


func crit_fx(id: StringName) -> void:
	_spawn_fx(&"star_burst", actor_pos(id))


func heal_fx(id: StringName) -> void:
	var pos := actor_pos(id)
	for k in 3:
		_spawn_fx(&"heal_heart", pos + Vector2((k - 1) * 26.0, 10.0 - k * 6.0), -0.12 * k)


## Shows `pose` (idle, attack, hurt, victory, ko, defeated) for `seconds`.
func set_pose(id: StringName, pose: StringName, seconds: float) -> void:
	_poses[id] = {"name": pose, "left": seconds, "total": seconds}


## The pose an actor shows right now.
func pose_for(id: StringName) -> StringName:
	if _poses.has(id):
		return _poses[id]["name"]
	var actor: Dictionary = state["actors"][id]
	var is_enemy: bool = actor["side"] == &"enemy"
	if actor["hp"] <= 0:
		return &"defeated" if is_enemy else &"ko"
	if finale == &"won" and not is_enemy:
		return &"victory"
	return &"idle"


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
	for id: StringName in _poses.keys():
		_poses[id]["left"] -= delta
		if _poses[id]["left"] <= 0.0:
			_poses.erase(id)
	for p in _popups:
		p["age"] += delta
	_popups = _popups.filter(func(p: Dictionary) -> bool: return p["age"] < 1.1)
	for f in _fx:
		f["age"] += delta
	_fx = _fx.filter(func(f: Dictionary) -> bool: return f["age"] < FX_LIFE[f["art"]])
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


func _slot(index: int) -> Vector2:
	return BABY_SLOTS[mini(index, BABY_SLOTS.size() - 1)]


func _spawn_fx(art: StringName, pos: Vector2, age: float = 0.0) -> void:
	_fx.append({"art": art, "pos": pos, "age": age, "spin": randf_range(-0.6, 0.6)})


# --- drawing ---------------------------------------------------------------


func _draw() -> void:
	var enemy_id: StringName = enemy.id if enemy != null else &""
	var stage_id := HllBattleArt.stage_id(enemy_id)
	if not HllStageArt.draw(self, stage_id, SIZE, _time):
		var stage_path := HllBattleArt.stage_path(enemy_id)
		draw_texture_rect(HllBattleArt.tex(stage_path, 0.5), Rect2(Vector2.ZERO, SIZE), false)
	_draw_fog(250.0, 1.0, 9.0, 0.5)
	_draw_wisps()
	if state.is_empty():
		return
	_draw_enemy()
	var babies: Array[Dictionary] = []
	for id: StringName in state["order"]:
		if state["actors"][id]["side"] == &"party":
			babies.append({"id": id, "index": babies.size()})
	# Back to front, so the baby further up the floor is drawn first.
	babies.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return _slot(a["index"]).y < _slot(b["index"]).y
	)
	for entry in babies:
		_draw_baby(entry["id"], entry["index"])
	_draw_fog(392.0, 0.8, -16.0, 0.28)
	_draw_statuses()
	_draw_downed()
	for f in _fx:
		_draw_fx(f)
	_draw_panels()
	_draw_intent()
	for p in _popups:
		_draw_popup(p)
	if _caption_left > 0.0:
		var at := Vector2(330, 38)
		draw_multiline_string_outline(
			_font, at, _caption, HORIZONTAL_ALIGNMENT_CENTER, 300.0, 18, 2, 4, Palette.INK
		)
		draw_multiline_string(
			_font, at, _caption, HORIZONTAL_ALIGNMENT_CENTER, 300.0, 18, 2, Palette.UI_TEXT_NIGHT
		)
	if _banner != "":
		var pop := minf(1.0, _banner_age * 4.0)
		var s := int(30.0 + 50.0 * ease(pop, 0.3) + sin(_time * 5.0) * 3.0)
		_text(Vector2(480, 250), _banner, s, Palette.PERFECT, 8)


## A looping band of mist that slides sideways. `speed` is pixels per second.
func _draw_fog(y: float, band_scale: float, speed: float, alpha: float) -> void:
	var path := HllBattleArt.fx_path(&"fog_strip")
	var w := 960.0 * band_scale
	var tex := HllBattleArt.tex(path, w / 1024.0)
	var h := 240.0 * band_scale
	var x := fposmod(_time * speed, w) - w
	var col := Color(1, 1, 1, alpha)
	while x < SIZE.x:
		draw_texture_rect(tex, Rect2(x, y, w, h), false, col)
		x += w


func _draw_wisps() -> void:
	var path := HllBattleArt.fx_path(&"haunt_wisp")
	for i in WISP_COUNT:
		var p := Vector2(
			150.0 + i * 220.0 + sin(_time * 0.4 + i * 1.7) * 60.0,
			130.0 + (i % 2) * 70.0 + sin(_time * 0.7 + i) * 24.0
		)
		var size := 58.0 + sin(_time * 1.3 + i) * 5.0
		var col := Color(1, 1, 1, 0.55 + 0.25 * sin(_time * 1.1 + i * 2.0))
		HllBattleArt.draw_centered(self, path, Vector2(256, 256), p, size, col)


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


## 0 to 1 progress through a timed pose.
func _pose_t(id: StringName) -> float:
	if not _poses.has(id):
		return 0.0
	var p: Dictionary = _poses[id]
	return 1.0 - float(p["left"]) / maxf(0.001, float(p["total"]))


func _draw_baby(id: StringName, index: int) -> void:
	var down: bool = state["actors"][id]["hp"] <= 0
	var pose := pose_for(id)
	var look: Dictionary = party_look.get(id, {})
	var onesie: Color = Palette.ONESIE[int(look.get("onesie", index)) % Palette.ONESIE.size()]
	var skin: Color = Palette.SKIN[int(look.get("skin", index)) % Palette.SKIN.size()]
	var flash: float = _flash.get(id, 0.0)
	onesie = onesie.lerp(Color.WHITE, flash)
	skin = skin.lerp(Color.WHITE, flash)
	var is_active := id == active_id
	var rate := 5.0 if is_active else 2.4
	var breathe := sin(_time * rate + index * 1.3)
	var amp := 0.035 if is_active else 0.022
	var wobble := Vector2(1.0 - amp * 0.5 * breathe, 1.0 + amp * breathe)
	if down:
		wobble = Vector2.ONE
	var feet := _slot(index)
	if pose == &"attack":
		feet.x += 34.0 * sin(PI * _pose_t(id))
	elif pose == &"victory":
		feet.y -= absf(sin(_time * 6.0 + index)) * 16.0
	elif pose == &"hurt":
		feet.x -= 8.0 * (1.0 - _pose_t(id)) * sin(_time * 70.0)
	draw_set_transform(feet, 0.0, wobble * _squash_scale(id))
	var canvas := HllBattleArt.BABY_CANVAS * BABY_SCALE
	var rect := Rect2(-HllBattleArt.BABY_FEET * BABY_SCALE, Vector2(canvas, canvas))
	draw_texture_rect(
		HllBattleArt.tex(HllBattleArt.baby_path("body", pose), BABY_SCALE), rect, false, skin
	)
	draw_texture_rect(
		HllBattleArt.tex(HllBattleArt.baby_path("onesie", pose), BABY_SCALE), rect, false, onesie
	)
	draw_texture_rect(
		HllBattleArt.tex(HllBattleArt.baby_path("face", pose), BABY_SCALE), rect, false
	)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if is_active and not down:
		var tip := _slot(index) + Vector2(0, -196 + sin(_time * 8.0) * 5.0)
		var pts := PackedVector2Array([tip, tip + Vector2(-13, -18), tip + Vector2(13, -18)])
		draw_colored_polygon(pts, Palette.UI_HIGHLIGHT)
		pts.append(pts[0])
		draw_polyline(pts, Palette.INK, 3.0, true)


func _draw_enemy() -> void:
	var id: StringName = enemy.id
	var pose := pose_for(id)
	var path := HllBattleArt.enemy_path(art_id if art_id != &"" else id, pose)
	if not FileAccess.file_exists(path) and not ResourceLoader.exists(path):
		return
	var flash: float = _flash.get(id, 0.0)
	var mod := Color(1.0 + flash, 1.0 + flash, 1.0 + flash)
	var canvas := HllBattleArt.ENEMY_CANVAS * ENEMY_SCALE
	var size := Vector2(canvas, canvas)
	var hangs := enemy.look == &"mobile" and pose != &"defeated"
	var pivot := MOBILE_HOOK if hangs else ENEMY_FEET
	var anchor := HllBattleArt.ENEMY_HOOK if hangs else HllBattleArt.ENEMY_FEET
	var rot := 0.0
	var wobble := Vector2.ONE
	if hangs:
		rot = sin(_time * 1.1) * 0.07
	else:
		var w := sin(_time * 1.7)
		wobble = Vector2(1.0 - 0.018 * w, 1.0 + 0.03 * w)
		rot = sin(_time * 0.9) * 0.012
	var shift := Vector2(sin(_time * 70.0) * 9.0 * flash, 0.0)
	if pose == &"attack":
		shift.x -= 40.0 * sin(PI * _pose_t(id))
	draw_set_transform(pivot + shift, rot, wobble * _squash_scale(id))
	draw_texture_rect(
		HllBattleArt.tex(path, ENEMY_SCALE), Rect2(-anchor * ENEMY_SCALE, size), false, mod
	)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Status icons with turns left: above each baby, below the enemy's feet.
func _draw_statuses() -> void:
	for id: StringName in state["order"]:
		var actor: Dictionary = state["actors"][id]
		var count: int = actor["statuses"].size()
		if count == 0 or actor["hp"] <= 0:
			continue
		var is_enemy: bool = actor["side"] == &"enemy"
		var base := (
			ENEMY_FEET + Vector2(0, 26) if is_enemy else _slot(_party_index(id)) + Vector2(0, -176)
		)
		var x := base.x - (count - 1) * 22.0
		for sid: StringName in actor["statuses"]:
			var art := &"heal_heart" if sid == &"cozy" else StringName("status_%s" % sid)
			var natural := Vector2(192, 192) if sid == &"cozy" else Vector2(96, 96)
			var c := Vector2(x, base.y + sin(_time * 3.0 + x) * 2.5)
			var art_file := HllBattleArt.fx_path(art)
			if FileAccess.file_exists(art_file) or ResourceLoader.exists(art_file):
				HllBattleArt.draw_centered(self, art_file, natural, c, 40.0)
			else:
				_draw_status_badge(sid, c)
			var turns := str(actor["statuses"][sid])
			var at := c + Vector2(6, 26)
			draw_string_outline(
				_font, at, turns, HORIZONTAL_ALIGNMENT_CENTER, 20.0, 15, 5, Palette.INK
			)
			draw_string(_font, at, turns, HORIZONTAL_ALIGNMENT_CENTER, 20.0, 15, Palette.PERFECT)
			x += 44.0


## A status with no art of its own (a boss's, or a body state's) is a coloured badge with the
## short text the status carries.
func _draw_status_badge(status_id: StringName, center: Vector2) -> void:
	var status := defs.get(status_id) as HllStatus
	var label := status.icon_text if status != null else String(status_id).left(3).to_upper()
	var color: Color = STATUS_COLORS.get(status_id, Palette.UI_HIGHLIGHT)
	draw_circle(center, 18.0, Palette.INK)
	draw_circle(center, 15.0, color)
	draw_string(
		_font, center + Vector2(-15, 5), label, HORIZONTAL_ALIGNMENT_CENTER, 30.0, 13, Palette.INK
	)


## A pulsing label over every downed baby, with the rounds it has been down.
func _draw_downed() -> void:
	for id: StringName in state["order"]:
		var actor: Dictionary = state["actors"][id]
		if actor["side"] != &"party" or not actor.get("downed", false):
			continue
		var at := _slot(_party_index(id)) + Vector2(0, -120.0 + sin(_time * 4.0) * 4.0)
		var label := (
			"DOWN  %d/%d" % [int(actor["downed_rounds"]), HllBattleEngine.CALM_AFTER_ROUNDS]
		)
		_text(at, label, 20, Palette.MISS, 5)


## The enemy's plate: what it will do this round and whether its guard is up.
func _draw_intent() -> void:
	if intent_text == "" or enemy == null or state.get("outcome", &"") != &"":
		return
	var box := Rect2(Vector2(666, 82), Vector2(280, 52))
	draw_rect(box, Color(Palette.INK, 0.78))
	draw_rect(box, Palette.NIGHT_HAUNT, false, 2.0)
	draw_string(
		_font,
		box.position + Vector2(10, 17),
		"NEXT",
		HORIZONTAL_ALIGNMENT_LEFT,
		80.0,
		13,
		Palette.UI_HIGHLIGHT
	)
	HllBattleArt.draw_fit_text(
		self,
		_font,
		box.position + Vector2(10, 35),
		intent_text,
		15,
		box.size.x - 20.0,
		Palette.UI_TEXT_NIGHT,
		3
	)
	if enemy.guard_mult < 1.0:
		var open := int(state.get("guard_open_rounds", 0))
		var guard := "GUARD OPEN %d" % open if open > 0 else "GUARDED x%.2f" % enemy.guard_mult
		var color: Color = Palette.GOOD if open > 0 else Palette.MISS
		draw_string(
			_font,
			box.position + Vector2(box.size.x - 140.0, 17),
			guard,
			HORIZONTAL_ALIGNMENT_RIGHT,
			130.0,
			13,
			color
		)


func _draw_fx(f: Dictionary) -> void:
	var art: StringName = f["art"]
	var t: float = maxf(0.0, f["age"]) / float(FX_LIFE[art])
	var size: float = FX_SIZE[art]
	var pos: Vector2 = f["pos"]
	var col := Color.WHITE
	var path := HllBattleArt.fx_path(art)
	if art == &"heal_heart":
		pos += Vector2(sin(t * 6.0 + float(f["spin"]) * 9.0) * 8.0, -60.0 * ease(t, 0.5))
		size *= 0.5 + 0.7 * ease(minf(1.0, t * 4.0), 0.3)
		col.a = 1.0 - maxf(0.0, (t - 0.6) / 0.4)
	else:
		size *= 0.4 + 0.8 * ease(minf(1.0, t * 3.0), 0.25)
		col.a = 1.0 - maxf(0.0, (t - 0.5) / 0.5)
		draw_set_transform(pos, float(f["spin"]) + t * 1.5, Vector2.ONE)
		pos = Vector2.ZERO
	HllBattleArt.draw_centered(self, path, FX_NATURAL[art], pos, size, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_panels() -> void:
	var i := 0
	for id: StringName in state["order"]:
		var actor: Dictionary = state["actors"][id]
		if actor["side"] == &"enemy":
			_draw_panel(Vector2(666, 12), id, Palette.NIGHT_HAUNT)
		else:
			var color: Color = Palette.ONESIE[int(party_look.get(id, {}).get("onesie", i)) % 8]
			_draw_panel(Vector2(18, 12 + i * 62), id, color)
			i += 1


func _draw_panel(origin: Vector2, id: StringName, accent: Color) -> void:
	var actor: Dictionary = state["actors"][id]
	var d: Dictionary = _disp[id]
	if id == active_id:
		var tip := origin + Vector2(-4, 9)
		draw_colored_polygon(
			PackedVector2Array([tip, tip + Vector2(-9, -8), tip + Vector2(-9, 8)]),
			Palette.UI_HIGHLIGHT
		)
	draw_circle(origin + Vector2(8, 8), 8.0, Palette.INK)
	draw_circle(origin + Vector2(8, 8), 5.0, accent)
	var name_pos := origin + Vector2(22, 15)
	draw_string_outline(
		_font, name_pos, actor["name"], HORIZONTAL_ALIGNMENT_LEFT, 180.0, 17, 5, Palette.INK
	)
	draw_string(
		_font, name_pos, actor["name"], HORIZONTAL_ALIGNMENT_LEFT, 180.0, 17, Palette.UI_TEXT_NIGHT
	)
	var hp_text := "%d/%d" % [actor["hp"], actor["max_hp"]]
	var hp_pos := origin + Vector2(BAR_W - 120.0, 15)
	draw_string_outline(
		_font, hp_pos, hp_text, HORIZONTAL_ALIGNMENT_RIGHT, 120.0, 15, 4, Palette.INK
	)
	draw_string(
		_font, hp_pos, hp_text, HORIZONTAL_ALIGNMENT_RIGHT, 120.0, 15, Palette.UI_TEXT_NIGHT
	)
	var frame := HllBattleArt.tex(HllBattleArt.ui_path("bar_frame"), BAR_SCALE)
	var at := origin + Vector2(0, 20)
	draw_texture_rect(frame, Rect2(at, Vector2(400, 56) * BAR_SCALE), false)
	var ratio: float = d["front"]
	var fill := Palette.GOOD if ratio > 0.5 else (Palette.PERFECT if ratio > 0.25 else Palette.MISS)
	_draw_bar("bar_lag", at, d["lag"], Palette.UI_PANEL)
	_draw_bar("bar_fill", at, ratio, fill)


## Draws the left `ratio` of a bar layer inside the frame's track.
func _draw_bar(art: String, frame_at: Vector2, ratio: float, color: Color) -> void:
	var tex := HllBattleArt.tex(HllBattleArt.ui_path(art), BAR_SCALE)
	var full := Vector2(368, 24) * BAR_SCALE
	var r := clampf(ratio, 0.0, 1.0)
	if r <= 0.0:
		return
	var src := Rect2(Vector2.ZERO, Vector2(tex.get_width() * r, tex.get_height()))
	var dst := Rect2(frame_at + Vector2(16, 16) * BAR_SCALE, Vector2(full.x * r, full.y))
	draw_texture_rect_region(tex, dst, src, color)


func _draw_popup(p: Dictionary) -> void:
	var age: float = p["age"]
	var pop := ease(minf(1.0, age * 7.0), 0.25)
	var size := int(float(p["size"]) * (0.5 + 0.7 * pop))
	var rise := Vector2(0, -50.0 * ease(minf(1.0, age), 0.4))
	var col: Color = p["color"]
	col.a = 1.0 - maxf(0.0, (age - 0.7) / 0.4)
	_text(p["pos"] + rise, p["text"], size, col, 6)
