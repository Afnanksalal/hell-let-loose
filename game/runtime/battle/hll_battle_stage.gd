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
## A party baby is drawn from the base rig of its age at HllCharacterScale.battle_baby_art_scale.
## How tall the enemy stands on screen.
const ENEMY_HEIGHT := 236.0
## Pose -> rig anim of a party baby. Every base rig has all of them.
const BABY_ANIMS := {
	&"idle": &"battle_idle",
	&"attack": &"attack",
	&"hurt": &"hurt",
	&"victory": &"victory",
	&"ko": &"ko",
	&"defeated": &"ko",
}
const STATUS_ICON_PX := 40.0
## Where a called mentor stands, and how tall.
const MENTOR_FEET := Vector2(470, 470)
const MENTOR_HEIGHT := HllCharacterScale.BATTLE_MENTOR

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
## The rig actors: the enemy, and per party id {pivot, view, anim, index}.
var _enemy_actor: HllRigActor = null
var _enemy_bounds: Rect2 = Rect2()
var _enemy_anim: StringName = &""
var _baby_nodes: Dictionary = {}
var _back: HllDrawProxy = null
## A called mentor standing in the fight for a moment, and how long it stays.
var _mentor: HllRigActor = null
var _mentor_left: float = 0.0
## The boss phase last seen (0 based) and the transition clip playing because of it.
var _foe_phase: int = 0
var _foe_exposed: bool = false
var _phase_clip: StringName = &""
var _phase_left: float = 0.0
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
	art_id = HllBattleArt.enemy_art(new_enemy)
	defs = new_defs
	party_look = looks
	for id: StringName in state["actors"]:
		_disp[id] = {"front": 1.0, "lag": 1.0, "hold": 0.0}
	_build_back()
	_build_enemy_actor()
	_build_baby_actors()
	sync_actors(0.0)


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
	var rig := _rig_of(id)
	if rig != null:
		rig.flash(0.14)


func crit_fx(id: StringName) -> void:
	_squash[id] = 0.0


func heal_fx(id: StringName) -> void:
	_flash[id] = 0.0


## Shows `pose` (idle, attack, hurt, victory, ko, defeated) for `seconds`. `move` is the id of
## the move an attack pose uses: a boss rig plays `attack_<move>` when it has that anim.
func set_pose(id: StringName, pose: StringName, seconds: float, move: StringName = &"") -> void:
	_poses[id] = {"name": pose, "left": seconds, "total": seconds, "move": move}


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
	_caption_left -= delta
	_banner_age += delta
	if not state.is_empty():
		_step_bars(delta)
		sync_actors(delta)
	if _back != null:
		_back.queue_redraw()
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


# --- drawing ---------------------------------------------------------------

# --- rig actors ------------------------------------------------------------


## The background plate sits under the actors, so it paints on its own node.
func _build_back() -> void:
	if _back != null:
		return
	_back = HllDrawProxy.new()
	_back.name = "Back"
	_back.z_index = -100
	_back.painter = _paint_back
	add_child(_back)
	move_child(_back, 0)


func _paint_back(canvas: CanvasItem) -> void:
	var enemy_id: StringName = enemy.id if enemy != null else &""
	var stage_id := HllBattleArt.stage_id(enemy_id)
	if not HllStageArt.draw(canvas, stage_id, SIZE, _time):
		var stage_path := HllBattleArt.stage_path(enemy_id)
		canvas.draw_texture_rect(
			HllBattleArt.tex(stage_path, 0.5), Rect2(Vector2.ZERO, SIZE), false
		)


func _build_enemy_actor() -> void:
	if _enemy_actor != null:
		remove_child(_enemy_actor)
		_enemy_actor.queue_free()
		_enemy_actor = null
	if enemy == null:
		return
	if art_id == HllMinionRig.RIG_ID:
		_enemy_actor = HllMinionRig.create(
			enemy.parts, HllCharacterScale.battle_enemy(HllMinionRig.RIG_ID)
		)
	else:
		_enemy_actor = HllRigActor.create(art_id, HllCharacterScale.battle_enemy(art_id))
	if _enemy_actor == null:
		return
	_enemy_actor.name = "Enemy"
	_enemy_actor.z_index = -60
	add_child(_enemy_actor)
	_enemy_actor.play(&"battle_idle")
	_enemy_bounds = _enemy_actor.bounds()
	_enemy_anim = &"battle_idle"


func _build_baby_actors() -> void:
	for id: StringName in _baby_nodes.keys():
		var old: Node2D = _baby_nodes[id]["pivot"]
		remove_child(old)
		old.queue_free()
	_baby_nodes.clear()
	var index := 0
	for id: StringName in state["order"]:
		if state["actors"][id]["side"] != &"party":
			continue
		var info: Dictionary = party_look.get(id, {})
		var view := HllCharacterView.new()
		var age := StringName(info.get("age", &"baby"))
		view.age = age if HllRigLibrary.AGES.has(age) else &"baby"
		view.art_scale = HllCharacterScale.battle_baby_art_scale(view.age)
		view.show_look(_look_of(info, index))
		if not view.uses_rig():
			view.free()
			index += 1
			continue
		view.position = Vector2(0.0, -HllRigLibrary.CANVAS_FEET_Y * view.art_scale)
		var pivot := Node2D.new()
		pivot.name = "Baby_%s" % id
		pivot.add_child(view)
		add_child(pivot)
		var voice := HllBattleVoices.baby_voice(id)
		HllLipSync.attach(pivot, view.rig(), [voice] as Array[StringName])
		view.set_pose(&"battle_idle")
		_baby_nodes[id] = {"pivot": pivot, "view": view, "anim": &"battle_idle", "index": index}
		index += 1


## The look a battle baby is dressed in: its own (co-op, wire form), else the old colour numbers.
func _look_of(info: Dictionary, index: int) -> HllLook:
	var raw: Variant = info.get("look")
	if raw != null:
		var parsed := HllLook.parse(raw)
		if parsed.ok():
			return parsed.look
	return HllLook.from_legacy(int(info.get("onesie", index)), int(info.get("skin", index)))


func _rig_of(id: StringName) -> HllRig:
	if enemy != null and id == enemy.id:
		return _enemy_actor.rig if _enemy_actor != null else null
	if _baby_nodes.has(id):
		return (_baby_nodes[id]["view"] as HllCharacterView).rig()
	return null


## The boss view (`HllFoe.view`): its phase and whether its weak point is open.
func set_foe_view(view: Dictionary) -> void:
	var phase := int(view.get("phase", 0))
	if phase > _foe_phase and _enemy_actor != null:
		var clip := StringName("phase_%d" % (phase + 1))
		if _enemy_actor.has_anim(clip):
			_phase_clip = clip
			_phase_left = _clip_seconds(clip)
	_foe_phase = phase
	_foe_exposed = bool(view.get("exposed", false))


## A mentor (archetype id) steps into the fight beside the babies for `seconds`.
func show_mentor(archetype: StringName, seconds: float) -> void:
	if _mentor != null:
		remove_child(_mentor)
		_mentor.queue_free()
		_mentor = null
	var speaker := StringName("mentor_%s" % archetype)
	_mentor = HllRigActor.create(speaker, MENTOR_HEIGHT, [speaker] as Array[StringName])
	if _mentor == null:
		return
	_mentor.name = "Mentor"
	_mentor.position = MENTOR_FEET
	_mentor.z_index = -45
	add_child(_mentor)
	_mentor.play_first([&"interact", &"idle", &"battle_idle"], true)
	_mentor_left = seconds


func _clip_seconds(clip: StringName) -> float:
	var anim: HllRigData.Anim = _enemy_actor.rig.data.anims[clip]
	return float(anim.length) / float(anim.fps)


func _weak_open() -> bool:
	return _foe_exposed or int(state.get("guard_open_rounds", 0)) > 0


## The rig anim the enemy shows now: a timed pose, a phase change, the open weak point, the
## telegraphed surge, else the idle of its phase.
func _enemy_target_anim() -> StringName:
	var id: StringName = enemy.id
	var pose := pose_for(id)
	var rig := _enemy_actor
	var intent: Dictionary = state.get("intent", {})
	var surge: bool = (
		int(intent.get("kind", 0)) == HllBattleIntent.Kind.SURGE
		and not bool(intent.get("staggered", false))
	)
	var phased := StringName("battle_idle_p%d" % (_foe_phase + 1))
	var clip: StringName = &"battle_idle"
	if pose == &"defeated":
		clip = &"ko"
	elif pose == &"hurt":
		clip = &"hurt"
	elif pose == &"attack":
		var move := StringName(_poses.get(id, {}).get("move", &""))
		var named := StringName("attack_%s" % move)
		clip = named if move != &"" and rig.has_anim(named) else &"attack"
	elif _phase_left > 0.0:
		clip = _phase_clip
	elif finale == &"lost":
		clip = &"victory"
	elif _weak_open() and rig.has_anim(&"weak_open"):
		clip = &"weak_open"
	elif surge and rig.has_anim(&"telegraph"):
		clip = &"telegraph"
	elif _foe_phase > 0 and rig.has_anim(phased):
		clip = phased
	return clip


## The enemy's rig actor, or null when it has none.
func enemy_actor() -> HllRigActor:
	return _enemy_actor


## The rig anim the enemy plays now.
func enemy_anim() -> StringName:
	return _enemy_anim


## The character view of a party baby, or null.
func baby_view(id: StringName) -> HllCharacterView:
	return _baby_nodes[id]["view"] if _baby_nodes.has(id) else null


## The called mentor standing in the fight, or null.
func mentor_actor() -> HllRigActor:
	return _mentor


## Moves the rigs to what the fight shows now: poses, phase, timers (also run every frame).
func sync_actors(delta: float) -> void:
	_phase_left = maxf(0.0, _phase_left - delta)
	if _mentor != null:
		_mentor_left -= delta
		if _mentor_left <= 0.0:
			remove_child(_mentor)
			_mentor.queue_free()
			_mentor = null
	if _enemy_actor != null and enemy != null:
		_sync_enemy()
	for id: StringName in _baby_nodes:
		_sync_baby(id)


func _sync_enemy() -> void:
	var id: StringName = enemy.id
	var pose := pose_for(id)
	var anim := _enemy_target_anim()
	if anim != _enemy_anim:
		_enemy_anim = anim
		_enemy_actor.play(anim, true)
	if enemy.parts.size() == HllMinionRig.SLOTS.size():
		HllMinionRig.show_weak(_enemy_actor, enemy.parts, _weak_open())
	var flash: float = _flash.get(id, 0.0)
	var hangs := enemy.look == &"mobile" and pose != &"defeated"
	var wobble := Vector2.ONE
	var rot := 0.0
	var base := ENEMY_FEET
	if hangs:
		rot = sin(_time * 1.1) * 0.07
		base = MOBILE_HOOK - Vector2(0.0, _enemy_bounds.position.y)
	else:
		var w := sin(_time * 1.7)
		wobble = Vector2(1.0 - 0.018 * w, 1.0 + 0.03 * w)
		rot = sin(_time * 0.9) * 0.012
	var shift := Vector2(sin(_time * 70.0) * 9.0 * flash, 0.0)
	if pose == &"attack":
		shift.x -= 40.0 * sin(PI * _pose_t(id))
	_enemy_actor.position = base + shift
	_enemy_actor.rotation = rot
	_enemy_actor.scale = wobble * _squash_scale(id)


func _sync_baby(id: StringName) -> void:
	var node: Dictionary = _baby_nodes[id]
	var view: HllCharacterView = node["view"]
	var pivot: Node2D = node["pivot"]
	var index: int = node["index"]
	var down: bool = state["actors"][id]["hp"] <= 0
	var pose := pose_for(id)
	var anim: StringName = BABY_ANIMS.get(pose, &"battle_idle")
	if anim != node["anim"]:
		node["anim"] = anim
		view.set_pose(anim)
	var feet := _slot(index)
	if pose == &"attack":
		feet.x += 34.0 * sin(PI * _pose_t(id))
	elif pose == &"hurt":
		feet.x -= 8.0 * (1.0 - _pose_t(id)) * sin(_time * 70.0)
	var is_active := id == active_id
	var rate := 5.0 if is_active else 2.4
	var amp := 0.035 if is_active else 0.022
	var breathe := sin(_time * rate + index * 1.3)
	var wobble := Vector2.ONE if down else Vector2(1.0 - amp * 0.5 * breathe, 1.0 + amp * breathe)
	pivot.position = feet
	pivot.scale = wobble * _squash_scale(id)
	# Back to front: the baby further up the floor is behind.
	pivot.z_index = -50 + int(feet.y / 10.0)


# --- drawing ---------------------------------------------------------------


## The foreground: everything that sits over the actors.
func _draw() -> void:
	if state.is_empty():
		return
	_draw_missing_art()
	_draw_active_marker()
	_draw_statuses()
	_draw_downed()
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


## Safety path when a rig cannot be built: a plain blob in the actor's colours. The smoke test
## refuses to ship without rigs, so this only shows in a broken checkout.
func _draw_missing_art() -> void:
	if _enemy_actor == null and enemy != null:
		draw_circle(ENEMY_FEET + Vector2(0, -90), 80.0, Palette.NIGHT_HAUNT)
	var index := 0
	for id: StringName in state["order"]:
		if state["actors"][id]["side"] != &"party":
			continue
		if not _baby_nodes.has(id):
			var look: Dictionary = party_look.get(id, {})
			var c: Color = Palette.ONESIE[int(look.get("onesie", index)) % Palette.ONESIE.size()]
			draw_circle(_slot(index) + Vector2(0, -50), 44.0, c)
		index += 1


## The arrow over the baby whose turn it is.
func _draw_active_marker() -> void:
	if active_id == &"" or not state["actors"].has(active_id):
		return
	if state["actors"][active_id]["hp"] <= 0 or state["actors"][active_id]["side"] != &"party":
		return
	var tip := _slot(_party_index(active_id)) + Vector2(0, -196 + sin(_time * 8.0) * 5.0)
	var pts := PackedVector2Array([tip, tip + Vector2(-13, -18), tip + Vector2(13, -18)])
	draw_colored_polygon(pts, Palette.UI_HIGHLIGHT)
	pts.append(pts[0])
	draw_polyline(pts, Palette.INK, 3.0, true)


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
			var c := Vector2(x, base.y + sin(_time * 3.0 + x) * 2.5)
			var sheet := HllFx.sheet(StringName("status_%s" % sid))
			if sheet != null:
				var box := Vector2(STATUS_ICON_PX, STATUS_ICON_PX)
				draw_texture_rect_region(sheet.texture, Rect2(c - box * 0.5, box), sheet.region(0))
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
