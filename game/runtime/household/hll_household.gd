class_name HllHousehold
extends Node2D
## The household phases. `start_day` runs a 90 second day of care and
## mischief, `start_bedtime` runs the dark sneak to the window or door.
## Emits `day_finished` and `escaped(success)`. Writes qualities to the
## CampaignState it is given (suspicion, has_flashlight, vase_broken,
## dog_friend, cookies_eaten).

signal day_finished
signal escaped(success: bool)
## A habit was practised: &"dog" (fed or petted), &"sneak" (escaped at bedtime).
signal habit_used(habit: StringName)

enum Mode { IDLE, DAY, BEDTIME }

const DAY_SECONDS: float = 90.0
const MISCHIEF_WINDOW: float = 4.0
const SEEN_COOLDOWN: float = 2.5
const SNEAK_SKILL_MIN: float = 0.2
const CALM_BEFORE_DECAY: float = 4.0
const NIGHT_TINT: Color = Color(0.58, 0.52, 0.92)
## Prompt and chip icons (assets/ui/icons) by interactable kind.
const CHIP_ICONS: Dictionary = {
	&"crib": "moon",
	&"flashlight": "flashlight",
	&"toy_chest": "haunt",
	&"vase": "vase",
	&"dog": "dog_paw",
	&"cookie_jar": "cookie",
}
## Screen y below which popups stay clear of the HUD banner.
const POPUP_MIN_SCREEN_Y: float = 120.0
const SEEN_LINES: Array[String] = [
	"I SAW that!",
	"Hey! Little gremlin!",
	"Gotcha!",
	"Nope. Back to bed.",
	"Whose baby is that? Mine!",
]

## When true the scene starts a day on its own (demo scene).
@export var auto_start: bool = true
## Debug keys: B starts bedtime, N starts a new day.
@export var demo_keys: bool = false
## 0..1. Below SNEAK_SKILL_MIN the baby has forgotten how to creep and is seen at full range.
@export var sneak_skill: float = 1.0
## Picks the baby's skin, onesie and hair tuft or hat.
@export var look_seed: int = 1

var state: CampaignState
var mode: Mode = Mode.IDLE
var time_left: float = 0.0

var baby: HllBaby
var parent_npc: HllParent
var camera: Camera2D
var hud: HllHouseholdHud

var _built: bool = false
var _view: HllHouseView
var _actors: Node2D
var _decor: Array[HllDecor] = []
var _interactables: Dictionary = {}
var _modulate: CanvasModulate
var _moon_lights: Array[PointLight2D] = []
var _exit_lights: Array[PointLight2D] = []
var _flash_light: PointLight2D
var _glow_light: PointLight2D
var _seen_cooldown: float = 0.0
var _since_seen: float = 0.0
## Hides the prompt bubble while a popup shows at the same spot.
var _prompt_quiet: float = 0.0
var _hitstopping: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_ensure_built()
	if auto_start and state == null:
		start_day(CampaignState.new())


func _exit_tree() -> void:
	Engine.time_scale = 1.0


## Starts the 90 second day.
func start_day(p_state: CampaignState) -> void:
	_ensure_built()
	_begin(p_state, Mode.DAY)
	time_left = DAY_SECONDS
	hud.hint = "WASD move   Shift sneak   E interact"
	if demo_keys:
		hud.hint += "   B bedtime"
	hud.show_banner("Good morning! Cause some trouble.")


## Starts the dark bedtime sneak. Reach the window or the front door.
func start_bedtime(p_state: CampaignState) -> void:
	_ensure_built()
	_begin(p_state, Mode.BEDTIME)
	time_left = 0.0
	hud.hint = "WASD move   Shift sneak   E hide in the toy chest   Reach the window or door"
	hud.show_banner("Lights out. Sneak!")


func _unhandled_key_input(event: InputEvent) -> void:
	if not demo_keys or not event.is_pressed() or event.is_echo():
		return
	var key_event := event as InputEventKey
	if key_event == null:
		return
	if key_event.keycode == KEY_B:
		start_bedtime(state if state != null else CampaignState.new())
	elif key_event.keycode == KEY_N:
		start_day(CampaignState.new())


func _physics_process(delta: float) -> void:
	if mode == Mode.IDLE:
		return
	_seen_cooldown = maxf(_seen_cooldown - delta, 0.0)
	_prompt_quiet = maxf(_prompt_quiet - delta, 0.0)
	_since_seen += delta
	if mode == Mode.DAY:
		time_left -= delta
		if time_left <= 0.0:
			_finish_day()
			return
	var suspicion: float = float(state.get_q(&"suspicion", 0.0))
	if mode == Mode.BEDTIME:
		parent_npc.speed_mult = HllHouseholdRules.bedtime_parent_speed_mult(suspicion)
	if _since_seen > CALM_BEFORE_DECAY:
		var decayed: float = HllHouseholdRules.decay_suspicion(suspicion, delta)
		if decayed != suspicion:
			state.set_q(&"suspicion", decayed)
	_check_vision()
	_update_interaction()
	_update_lights()
	_update_hud()
	if mode == Mode.BEDTIME:
		_check_goals()


# --- building -------------------------------------------------------------


func _ensure_built() -> void:
	if _built:
		return
	_built = true
	_rng.randomize()
	_modulate = CanvasModulate.new()
	add_child(_modulate)
	_view = HllHouseView.new()
	_view.z_index = -10
	add_child(_view)
	_build_walls()
	_actors = Node2D.new()
	_actors.y_sort_enabled = true
	add_child(_actors)
	for row: Array in HllHouseLayout.INTERACTABLES:
		var it := HllInteractable.new().setup(row[0], row[1], row[3])
		it.position = row[2]
		_actors.add_child(it)
		_interactables[row[0]] = it
		it.peek_skin = Palette.SKIN[int(HllBabySprite.look_for_seed(look_seed)["skin"])]
	for row: Array in HllHouseLayout.DECOR:
		var prop := HllDecor.new().setup(row[0], row[2], row[3])
		prop.position = row[1]
		_actors.add_child(prop)
		_decor.append(prop)
	baby = HllBaby.new()
	baby.look_seed = look_seed
	baby.position = HllHouseLayout.BABY_START
	_actors.add_child(baby)
	parent_npc = HllParent.new()
	parent_npc.position = HllHouseLayout.PARENT_START
	_actors.add_child(parent_npc)
	_build_camera()
	_build_lights()
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	hud = HllHouseholdHud.new()
	layer.add_child(hud)


func _build_walls() -> void:
	var body := StaticBody2D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	for rect: Rect2 in HllHouseLayout.WALLS:
		var shape := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = rect.size
		shape.shape = box
		shape.position = rect.get_center()
		body.add_child(shape)
	add_child(body)


func _build_camera() -> void:
	camera = Camera2D.new()
	camera.position_smoothing_enabled = true
	camera.position_smoothing_speed = 6.0
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(HllHouseLayout.WORLD.end.x)
	camera.limit_bottom = int(HllHouseLayout.WORLD.end.y)
	baby.add_child(camera)


func _build_lights() -> void:
	_flash_light = PointLight2D.new()
	_flash_light.texture = _cone_texture()
	_flash_light.texture_scale = 1.4
	_flash_light.offset = Vector2(128, 0)
	_flash_light.color = Palette.PERFECT.lerp(Color.WHITE, 0.5)
	_flash_light.energy = 1.4
	_flash_light.enabled = false
	_flash_light.position = Vector2(0, -10)
	baby.add_child(_flash_light)
	_glow_light = PointLight2D.new()
	var glow := GradientTexture2D.new()
	glow.width = 256
	glow.height = 256
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	glow.gradient = grad
	_glow_light.texture = glow
	_glow_light.color = Palette.NIGHT_GLOW
	_glow_light.energy = 0.8
	_glow_light.enabled = false
	_glow_light.position = Vector2(0, -10)
	baby.add_child(_glow_light)
	var halo: GradientTexture2D = _glow_light.texture
	for pos: Vector2 in HllHouseLayout.WINDOWS:
		var moon := PointLight2D.new()
		moon.texture = halo
		moon.texture_scale = 3.4
		moon.color = Palette.MOONLIGHT
		moon.energy = 0.55
		moon.enabled = false
		moon.position = pos + Vector2(40, 150)
		add_child(moon)
		_moon_lights.append(moon)
	for pos: Vector2 in [Vector2(2587, 112), Vector2(2850, 330)]:
		var beacon := PointLight2D.new()
		beacon.texture = halo
		beacon.texture_scale = 1.2
		beacon.color = Palette.NIGHT_GLOW
		beacon.energy = 0.9
		beacon.enabled = false
		beacon.position = pos
		add_child(beacon)
		_exit_lights.append(beacon)


## Soft wedge of light, apex at the left middle, used for the flashlight.
func _cone_texture() -> ImageTexture:
	var size: int = 256
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half: float = deg_to_rad(30.0)
	for y in range(size):
		for x in range(size):
			var p := Vector2(float(x), float(y) - size * 0.5)
			var d: float = p.length() / float(size)
			var a: float = 0.0
			if p.x > 0.0 and d < 1.0:
				var spread: float = 1.0 - absf(atan2(p.y, p.x)) / half
				if spread > 0.0:
					a = (1.0 - d) * sqrt(spread)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


# --- phase setup ----------------------------------------------------------


func _begin(p_state: CampaignState, p_mode: Mode) -> void:
	Engine.time_scale = 1.0
	state = p_state
	mode = p_mode
	var night: bool = p_mode == Mode.BEDTIME
	state.set_q(HllHouseholdRules.Q_CAUGHT, 0)
	state.set_q(&"suspicion", float(state.get_q(&"suspicion", 0.0)))
	_view.night = night
	_view.queue_redraw()
	_modulate.color = NIGHT_TINT if night else Color.WHITE
	parent_npc.night = night
	parent_npc.view_range = 300.0 if night else 250.0
	parent_npc.half_angle_deg = 34.0 if night else 30.0
	parent_npc.speed_mult = 1.0
	parent_npc.position = HllHouseLayout.PARENT_START
	parent_npc.set_route(HllHouseLayout.route())
	baby.position = HllHouseLayout.BABY_START
	baby.hiding = false
	baby.input_enabled = true
	baby.frozen_left = 0.0
	baby.rush_left = 0.0
	baby.mischief_left = 0.0
	camera.reset_smoothing()
	_seen_cooldown = 0.0
	_since_seen = 0.0
	hud.night = night
	hud.day_fraction = -1.0 if night else 0.0
	for prop: HllDecor in _decor:
		prop.night = night
	_sync_interactables(night)


func _sync_interactables(night: bool) -> void:
	var day_only: Array[StringName] = [&"crib", &"flashlight", &"vase", &"dog", &"cookie_jar"]
	for key: StringName in _interactables:
		var it: HllInteractable = _interactables[key]
		it.night = mode == Mode.BEDTIME
		it.occupied = false
		it.busy = false
		it.wobble = 0.0
		it.highlighted = false
		if key in [&"window", &"door"]:
			it.active = night
			it.usable = night
		elif key in day_only:
			it.active = true
			it.usable = not night
		else:
			it.active = true
			it.usable = true
	(_interactables[&"flashlight"] as HllInteractable).used = state.has_flag(&"has_flashlight")
	(_interactables[&"vase"] as HllInteractable).used = state.has_flag(&"vase_broken")
	(_interactables[&"dog"] as HllInteractable).used = state.has_flag(&"dog_friend")


# --- per frame ------------------------------------------------------------


func _check_vision() -> void:
	if _seen_cooldown > 0.0:
		return
	var in_bed: bool = mode == Mode.BEDTIME
	if not in_bed and baby.mischief_left <= 0.0:
		return
	if not _in_sight():
		return
	_on_seen()


func _in_sight() -> bool:
	var seen: bool = HllHouseholdRules.parent_sees(
		parent_npc.position,
		parent_npc.facing,
		baby.position,
		parent_npc.view_range,
		parent_npc.half_angle_deg,
		baby.hiding,
		baby.sneaking and sneak_skill >= SNEAK_SKILL_MIN
	)
	if not seen:
		return false
	var query := PhysicsRayQueryParameters2D.create(parent_npc.position, baby.position, 1)
	return get_world_2d().direct_space_state.intersect_ray(query).is_empty()


func _on_seen() -> void:
	_seen_cooldown = SEEN_COOLDOWN
	_since_seen = 0.0
	var res: Dictionary = HllHouseholdRules.register_caught(state, mode == Mode.BEDTIME)
	state.log_event(&"household", &"caught", {"caught": res["caught"]})
	parent_npc.alert(1.6)
	parent_npc.say(SEEN_LINES[_rng.randi() % SEEN_LINES.size()], 2.4)
	baby.show_face(&"scared", 1.8)
	baby.pop(1.0)
	_shake(7.0, 0.25)
	_hitstop(0.09)
	if res["failed"]:
		_escape(false)
	elif res["plopped"]:
		_plop_baby()


func _plop_baby() -> void:
	baby.position = HllHouseLayout.CRIB_PLOP if mode == Mode.DAY else HllHouseLayout.BABY_START
	baby.hiding = false
	baby.frozen_left = 1.4
	baby.mischief_left = 0.0
	baby.show_face(&"scared", 1.4)
	baby.pop(1.0)
	(_interactables[&"toy_chest"] as HllInteractable).occupied = false
	camera.reset_smoothing()
	HllHouseFx.puff(_actors, baby.position + Vector2(0, 20), Palette.UI_PANEL, 14, 90.0, 0.6)
	_popup(baby.position + Vector2(0, -70), "PLOP!", Palette.UI_HIGHLIGHT)


func _nearest_usable() -> HllInteractable:
	var best: HllInteractable = null
	var best_d: float = INF
	for key: StringName in _interactables:
		var it: HllInteractable = _interactables[key]
		if not it.active or not it.usable or it.busy:
			continue
		var d: float = it.position.distance_to(baby.position)
		if d <= it.radius and d < best_d:
			best_d = d
			best = it
	return best


func _update_interaction() -> void:
	var target: HllInteractable = _nearest_usable()
	for key: StringName in _interactables:
		(_interactables[key] as HllInteractable).highlighted = false
	hud.prompt = ""
	hud.prompt_icon = ""
	hud.prompt_anchor = Vector2(-1.0, -1.0)
	if target == null or baby.frozen_left > 0.0:
		return
	if target.kind == &"window" or target.kind == &"door":
		return
	target.highlighted = true
	if _prompt_quiet <= 0.0:
		hud.prompt_anchor = target.get_global_transform_with_canvas().origin + Vector2(0, -70)
		hud.prompt_icon = CHIP_ICONS.get(target.kind, "")
		hud.prompt = "E  Leave the hiding spot" if target.occupied else target.prompt
	if Input.is_action_just_pressed("interact"):
		_interact(target)


func _interact(it: HllInteractable) -> void:
	_prompt_quiet = 1.9
	match it.kind:
		&"toy_chest":
			_toggle_hide(it)
		&"crib":
			_say("Nap time!", &"crib")
			_finish_day()
		&"vase":
			_vase_sequence(it)
		_:
			_run_interaction(it)


func _run_interaction(it: HllInteractable) -> void:
	var res: Dictionary = HllHouseholdRules.apply_interaction(it.kind, state)
	if it.kind == &"dog" and state.has_flag(&"dog_friend"):
		habit_used.emit(&"dog")
	_say(res["line"], it.kind)
	if not res["ok"]:
		baby.pop(0.4)
		baby.show_face(&"sneaky", 0.8)
		return
	state.log_event(&"household", it.kind)
	baby.pop(1.0)
	baby.show_face(&"happy", 1.4)
	if res["mischief"]:
		baby.mischief_left = MISCHIEF_WINDOW
	if res["rush"]:
		baby.rush_left = 4.0
		HllHouseFx.puff(_actors, baby.position, Palette.PERFECT, 14, 110.0)
	match it.kind:
		&"flashlight":
			it.used = true
			HllHouseFx.puff(_actors, it.position, Palette.PERFECT, 12, 90.0)
		&"dog":
			it.used = true
			HllHouseFx.puff(_actors, it.position + Vector2(0, -30), Palette.MISS, 10, 70.0, 0.8)
		&"cookie_jar":
			HllHouseFx.puff(_actors, it.position, Palette.DAY_FLOOR, 10, 80.0)


func _toggle_hide(it: HllInteractable) -> void:
	baby.hiding = not baby.hiding
	it.occupied = baby.hiding
	baby.pop(1.0)
	HllHouseFx.puff(_actors, it.position, Palette.ONESIE[2], 8, 60.0)
	_say("Shh..." if baby.hiding else "Boo!", &"toy_chest")


## Slow-motion wobble, then the crash. The parent rushes in.
func _vase_sequence(it: HllInteractable) -> void:
	if state.has_flag(&"vase_broken"):
		_run_interaction(it)
		return
	it.busy = true
	Engine.time_scale = 0.25
	var tween: Tween = create_tween().set_ignore_time_scale(true)
	for angle: float in [0.3, -0.34, 0.4, -0.5]:
		tween.tween_property(it, "wobble", angle, 0.22).set_trans(Tween.TRANS_SINE)
	await tween.finished
	Engine.time_scale = 1.0
	if not is_inside_tree() or mode == Mode.IDLE:
		it.busy = false
		return
	var res: Dictionary = HllHouseholdRules.apply_interaction(&"vase", state)
	it.used = true
	it.wobble = 0.0
	it.busy = false
	state.log_event(&"household", &"vase_broken")
	baby.mischief_left = MISCHIEF_WINDOW
	baby.show_face(&"happy", 2.0)
	baby.pop(1.0)
	HllHouseFx.puff(_actors, it.position + Vector2(0, -20), Palette.GOOD, 22, 150.0, 0.7)
	_popup(it.position + Vector2(0, -90), res["line"], Palette.MISS, 40)
	_shake(12.0, 0.4)
	_hitstop(0.12)
	parent_npc.investigate(it.position + Vector2(-60, 40))


func _update_lights() -> void:
	var night: bool = mode == Mode.BEDTIME
	var has_light: bool = state.has_flag(&"has_flashlight")
	_flash_light.enabled = night and has_light
	_glow_light.enabled = night
	var pulse: float = 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.005)
	for moon: PointLight2D in _moon_lights:
		moon.enabled = night
	for beacon: PointLight2D in _exit_lights:
		beacon.enabled = night
		beacon.energy = 0.6 + 0.5 * pulse
	_glow_light.texture_scale = 0.9 if not has_light else 0.55
	if baby.facing.length_squared() > 0.01:
		_flash_light.rotation = baby.facing.angle()


func _update_hud() -> void:
	hud.suspicion = float(state.get_q(&"suspicion", 0.0))
	hud.caught = int(state.get_q(HllHouseholdRules.Q_CAUGHT, 0))
	if mode == Mode.DAY:
		hud.day_fraction = 1.0 - time_left / DAY_SECONDS
		hud.seconds_left = time_left


func _check_goals() -> void:
	for key: StringName in [&"window", &"door"]:
		var it: HllInteractable = _interactables[key]
		if baby.position.distance_to(it.position) <= it.radius:
			_escape(true)
			return


# --- endings --------------------------------------------------------------


func _finish_day() -> void:
	if mode != Mode.DAY:
		return
	mode = Mode.IDLE
	baby.input_enabled = false
	hud.show_banner("The day is over!", 4.0)
	hud.prompt = ""
	day_finished.emit()


func _escape(success: bool) -> void:
	if mode != Mode.BEDTIME:
		return
	mode = Mode.IDLE
	baby.input_enabled = false
	hud.prompt = ""
	if success:
		hud.show_banner("ESCAPED! Into the night...", 4.0)
		HllHouseFx.puff(_actors, baby.position, Palette.NIGHT_GLOW, 24, 140.0, 0.8)
		habit_used.emit(&"sneak")
	else:
		hud.show_banner("Busted! Back to bed.", 4.0)
	escaped.emit(success)


# --- feel -----------------------------------------------------------------


## A small speech chip above the baby that fades out. Never overlaps the banner.
func _say(text: String, kind: StringName) -> void:
	var origin: Vector2 = baby.get_global_transform_with_canvas().origin
	hud.say(text, CHIP_ICONS.get(kind, ""), origin + Vector2(6, -22))


## Floating text, kept below the HUD banner so it is never clipped behind it.
func _popup(
	pos: Vector2, text: String, color: Color = Palette.UI_HIGHLIGHT, size: int = 26
) -> void:
	var to_screen: Transform2D = get_canvas_transform()
	var on_screen: Vector2 = to_screen * pos
	on_screen.y = maxf(on_screen.y, POPUP_MIN_SCREEN_Y)
	HllHouseFx.pop_text(_actors, to_screen.affine_inverse() * on_screen, text, color, size)


func _shake(amount: float, seconds: float) -> void:
	var tween: Tween = create_tween()
	for i in range(6):
		var offset := Vector2(_rng.randf_range(-amount, amount), _rng.randf_range(-amount, amount))
		tween.tween_property(camera, "offset", offset, seconds / 6.0)
	tween.tween_property(camera, "offset", Vector2.ZERO, 0.05)


func _hitstop(seconds: float) -> void:
	if _hitstopping:
		return
	_hitstopping = true
	Engine.time_scale = 0.05
	await get_tree().create_timer(seconds, true, false, true).timeout
	Engine.time_scale = 1.0
	_hitstopping = false
