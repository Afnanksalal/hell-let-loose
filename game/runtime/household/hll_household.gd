class_name HllHousehold
extends Node2D
## The household scene: a 90 second day of care and mischief, the dark sneak out of the
## crib at bedtime, and the walk back before the parent wakes at dawn. The scene is the
## view and the controls. Everything that counts (items, needs, suspicion, powers, the
## escape, the dawn) is decided by the household behind its HllHouseLink; what the
## scene decides alone is what the baby sees: the parent's vision cone, the camera, the
## feel. Emits `day_finished`, `escaped(success)` and `dawn_finished(result)`.

signal day_finished
signal escaped(success: bool)
## The dawn is over for this baby. `result` is what the household decided: "clean",
## "detected" or "late".
signal dawn_finished(result: String)
## The baby asked for a panel of the game: "craft" is the crafting table (D228).
signal panel_requested(kind: String)

enum Mode { IDLE, DAY, BEDTIME, DAWN }

const DAY_SECONDS: float = 90.0
const MISCHIEF_WINDOW: float = 4.0
const SEEN_COOLDOWN: float = 2.5
const SNEAK_SKILL_MIN: float = 0.2
## How often the baby's position is reported to the household.
const REPORT_EVERY: float = 0.2
## Seconds between two climbing steps out of the crib.
const CLIMB_EVERY: float = 1.0
const NIGHT_TINT: Color = Color(0.58, 0.52, 0.92)
const DAWN_TINT: Color = Color(0.95, 0.8, 0.78)
const SUGAR_RUSH_SECONDS: float = 4.0
const UNKNOWN_ROOM: StringName = &"unknown"
## What the banner says when the household has decided the walk home.
const DAWN_BANNERS: Dictionary = {
	"clean": "Back in bed. Nobody noticed!",
	"stayed_in": "Snug in bed all night. Nothing to see here.",
	"detected": "Back in bed. Busted!",
	"late": "Too late! The grown-ups are up.",
}
## Prompt and chip icons (assets/ui/icons) by interactable kind.
const CHIP_ICONS: Dictionary = {
	&"crib": "moon",
	&"flashlight": "flashlight",
	&"toy_chest": "haunt",
	&"vase": "vase",
	&"dog": "dog_paw",
	&"cookie_jar": "cookie",
	&"bottle": "heart",
	&"blanket": "heart",
	&"craft_table": "clue",
	&"memory_box": "heart",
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

## The household behind the scene. Set it before starting a phase.
var link: HllHouseLink:
	set = _set_link
var mode: Mode = Mode.IDLE
var time_left: float = 0.0

var baby: HllBaby
var parent_npc: HllParent
## The visiting neighbour (D243), shown only while the household's view has one.
var neighbour: HllNeighbour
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
## Hides the prompt bubble while a popup shows at the same spot.
var _prompt_quiet: float = 0.0
var _hitstopping: bool = false
var _rng := RandomNumberGenerator.new()
var _standalone: HllLocalHouse
var _report_clock: float = 0.0
var _climb_clock: float = 0.0
## Where the household last said the parent is. UNKNOWN_ROOM until it says.
var _parent_room: StringName = UNKNOWN_ROOM
var _sent_dawn: bool = false
var _day_ending: bool = false


func _ready() -> void:
	_ensure_built()
	if auto_start and link == null:
		_standalone = HllLocalHouse.standalone()
		link = _standalone.link
		start_day()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _set_link(value: HllHouseLink) -> void:
	if link != null:
		link.answered.disconnect(_on_answered)
		link.events_arrived.disconnect(_on_events)
		link.caught.disconnect(_on_caught)
	link = value
	if link != null:
		link.answered.connect(_on_answered)
		link.events_arrived.connect(_on_events)
		link.caught.connect(_on_caught)


## Starts the 90 second day.
func start_day() -> void:
	_ensure_built()
	_begin(Mode.DAY)
	time_left = DAY_SECONDS
	hud.hint = "WASD move   Shift sneak   E interact"
	if demo_keys:
		hud.hint += "   B bedtime"
	hud.show_banner("Good morning! Cause some trouble.")


## Starts the dark bedtime sneak. Climb out of the crib, then reach the window or the door.
func start_bedtime() -> void:
	_ensure_built()
	_begin(Mode.BEDTIME)
	time_left = 0.0
	hud.hint = "WASD move   Shift sneak   E hide in the toy chest   Reach the window or door"
	hud.show_banner("Lights out. Climbing out of the crib...")


## Starts the walk home at dawn. Get back to the crib before the parent wakes.
func start_dawn() -> void:
	_ensure_built()
	_begin(Mode.DAWN)
	time_left = 0.0
	hud.hint = "WASD move   Shift sneak   E climb back into the crib"
	hud.show_banner("Morning is coming! Back to the crib.")


func _unhandled_key_input(event: InputEvent) -> void:
	if not demo_keys or not event.is_pressed() or event.is_echo():
		return
	var key_event := event as InputEventKey
	if key_event == null:
		return
	if key_event.keycode == KEY_B:
		start_bedtime()
	elif key_event.keycode == KEY_N:
		start_day()


func _physics_process(delta: float) -> void:
	if mode == Mode.IDLE or link == null:
		return
	if _standalone != null:
		_standalone.tick()
	_seen_cooldown = maxf(_seen_cooldown - delta, 0.0)
	_prompt_quiet = maxf(_prompt_quiet - delta, 0.0)
	_report_clock += delta
	if _report_clock >= REPORT_EVERY:
		_report_clock = 0.0
		link.report_position(baby.position)
	if mode == Mode.DAY:
		time_left -= delta
		if time_left <= 0.0:
			_finish_day()
			return
	_follow_household(delta)
	_check_vision()
	_update_interaction()
	_update_lights()
	_update_hud()
	if mode == Mode.BEDTIME:
		_check_goals()
	if mode == Mode.DAWN:
		_check_dawn()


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
	for row: Array in HllHouseLayout.DECOR + HllRoomArt.decor():
		var prop := HllDecor.new().setup(row[0], row[2], row[3])
		prop.position = row[1]
		_actors.add_child(prop)
		_decor.append(prop)
	neighbour = HllNeighbour.new()
	_actors.add_child(neighbour)
	var chat := HllInteractable.new().setup(
		&"neighbour", "E  Wave at the neighbour", HllVisitor.REACH * 0.8
	)
	chat.active = false
	_actors.add_child(chat)
	_interactables[&"neighbour"] = chat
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


func _begin(p_mode: Mode) -> void:
	Engine.time_scale = 1.0
	mode = p_mode
	var night: bool = p_mode != Mode.DAY
	_view.night = night
	_view.queue_redraw()
	_modulate.color = DAWN_TINT if p_mode == Mode.DAWN else (NIGHT_TINT if night else Color.WHITE)
	parent_npc.night = night
	parent_npc.view_range = _base_view_range()
	parent_npc.half_angle_deg = 34.0 if night else 30.0
	parent_npc.speed_mult = 1.0
	parent_npc.position = HllHouseLayout.PARENT_START
	parent_npc.visible = p_mode != Mode.DAWN
	_parent_room = UNKNOWN_ROOM
	baby.position = HllHouseLayout.FRONT_DOOR if p_mode == Mode.DAWN else HllHouseLayout.BABY_START
	baby.hiding = false
	baby.input_enabled = p_mode != Mode.BEDTIME
	baby.frozen_left = 0.0
	baby.rush_left = 0.0
	baby.mischief_left = 0.0
	camera.reset_smoothing()
	_seen_cooldown = 0.0
	_report_clock = 0.0
	_climb_clock = 0.0
	_sent_dawn = false
	_day_ending = false
	if link != null:
		link.forget_pending()
	hud.night = night
	hud.day_fraction = -1.0 if p_mode == Mode.BEDTIME else 0.0
	for prop: HllDecor in _decor:
		prop.night = night
	_sync_interactables()
	if link != null:
		link.report_position(baby.position)
		_show_view(link.view)


func _base_view_range() -> float:
	return 300.0 if mode != Mode.DAY else 250.0


func _phase() -> Phase.Id:
	match mode:
		Mode.BEDTIME:
			return Phase.Id.SUNSET
		Mode.DAWN:
			return Phase.Id.DAWN
	return Phase.Id.DAY


func _plan_for(it: HllInteractable) -> Dictionary:
	var view: Dictionary = link.view if link != null else {}
	return HllHouseActions.plan(it.kind, _phase(), view, it.prompt)


func _sync_interactables() -> void:
	for key: StringName in _interactables:
		var it: HllInteractable = _interactables[key]
		it.night = mode != Mode.DAY
		it.occupied = false
		it.busy = false
		it.wobble = 0.0
		it.highlighted = false
		it.active = true
		if key in [&"window", &"door"]:
			it.active = mode == Mode.BEDTIME
		elif key == &"neighbour":
			it.active = false
		it.used = false
	_sync_used()


## The neighbour follows the household's view, and can be talked to while they are in the house.
func _follow_neighbour(shown: Dictionary) -> void:
	neighbour.follow(shown if mode == Mode.DAY else {})
	var chat: HllInteractable = _interactables[&"neighbour"]
	chat.active = neighbour.visible
	if neighbour.visible:
		chat.position = neighbour.target()


## What the household says about the things in the house: what is gone or taken.
func _sync_used() -> void:
	if link == null:
		return
	var view := link.view
	(_interactables[&"flashlight"] as HllInteractable).used = not bool(
		view.get("flashlight_free", true)
	)
	(_interactables[&"vase"] as HllInteractable).used = bool(view.get("vase_gone", false))
	(_interactables[&"dog"] as HllInteractable).used = bool(view.get("dog_friend", false))
	(_interactables[&"blanket"] as HllInteractable).used = link.holds(&"blanket")


# --- following the household ------------------------------------------------


func _show_view(view: Dictionary) -> void:
	if view.is_empty() or hud == null:
		return
	hud.suspicion = float(view.get("suspicion", 0.0))
	hud.caught = int(view.get("caught", 0))
	hud.tier_label = String(view.get("label", ""))
	hud.needs = view.get("needs", [])
	hud.explain = view.get("explain", [])
	_follow_neighbour(view.get("visitor", {}))
	_sync_used()


## The parent follows the household: the room it says they are in, how fast they walk and
## how far they see, and, at bedtime, what the climb out of the crib needs.
func _follow_household(delta: float) -> void:
	var view := link.view
	_show_view(view)
	if view.is_empty():
		return
	var room := StringName(view.get("parent_room", "hall"))
	if room != _parent_room and mode != Mode.DAWN:
		_parent_room = room
		# A parent in the bedroom is off the floor plan: asleep, and seeing nobody.
		parent_npc.visible = room != &""
		if room != &"":
			parent_npc.set_route(_patrol_in(room))
	parent_npc.view_range = _base_view_range() * float(view.get("view_mult", 1.0))
	parent_npc.speed_mult = float(view.get("parent_speed", 1.0))
	if mode == Mode.BEDTIME:
		_climb_out(delta, int(view.get("stage", 0)))
	if mode == Mode.DAWN:
		hud.day_fraction = clampf(float(view.get("second", 0)) / 60.0, 0.0, 1.0)
		hud.seconds_left = maxf(60.0 - float(view.get("second", 0)), 0.0)


## Two stops in a room, so the parent paces it while they are there.
static func _patrol_in(room: StringName) -> Array[Dictionary]:
	var at := HllHouseLayout.room_anchor(room)
	return [
		{"pos": at + Vector2(-140, -20), "pause": 1.5}, {"pos": at + Vector2(140, 30), "pause": 1.5}
	]


## Bedtime starts in the crib. The baby climbs out one step a second; the household counts
## the steps and decides when it stands on the floor. The parent's check can put it back.
func _climb_out(delta: float, stage: int) -> void:
	var out_of_crib: bool = stage >= HllEscape.Stage.FLOOR
	if out_of_crib:
		baby.input_enabled = true
		return
	if (
		stage == HllEscape.Stage.IN_CRIB
		and baby.input_enabled
		and baby.position != HllHouseLayout.BABY_START
	):
		baby.position = HllHouseLayout.BABY_START
		camera.reset_smoothing()
		_popup(baby.position + Vector2(0, -70), "Back in the crib!", Palette.UI_HIGHLIGHT)
	baby.input_enabled = false
	baby.hiding = false
	_climb_clock += delta
	if _climb_clock >= CLIMB_EVERY:
		_climb_clock = 0.0
		link.request(&"climb", {"at": "crib"}, baby.position)


# --- per frame ------------------------------------------------------------


func _check_vision() -> void:
	if _seen_cooldown > 0.0 or mode == Mode.DAWN or not parent_npc.visible:
		return
	var in_bed: bool = mode == Mode.BEDTIME
	if in_bed and int(link.view.get("stage", 0)) < HllEscape.Stage.FLOOR:
		return  # a baby still in its crib is where it should be
	if not in_bed and baby.mischief_left <= 0.0:
		return
	if not _in_sight():
		return
	_seen_cooldown = SEEN_COOLDOWN
	link.claim_seen(in_bed)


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


## The household settled a claim that the parent saw the baby.
func _on_caught(info: Dictionary) -> void:
	if not bool(info.get("accepted", false)):
		return
	parent_npc.catch_baby(1.6)
	HllFx.on_house_event(_actors, &"caught", baby.position + Vector2(0, -110))
	HllFx.attach(baby, &"sweat_drops", Vector2(0, -50), 1.6)
	var seen := SEEN_LINES[_rng.randi() % SEEN_LINES.size()]
	parent_npc.say(seen, 2.4)
	var voice := HllVoice.get_voice()
	if voice != null:
		voice.speak_text(seen, &"parents", "dramatic", parent_npc.voice_id())
		voice.babble(HllVoice.baby_voice_for(look_seed), &"scared", false)
	baby.show_face(&"scared", 1.8)
	baby.pop(1.0)
	_shake(7.0, 0.25)
	_hitstop(0.09)
	if bool(info.get("failed", false)):
		_escape(false)
	elif bool(info.get("plopped", false)):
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
	link.report_position(baby.position)
	HllHouseFx.puff(_actors, baby.position + Vector2(0, 20), Palette.UI_PANEL, 14, 90.0, 0.6)
	HllFx.on_house_event(_actors, &"plop", baby.position + Vector2(0, 28))
	_popup(baby.position + Vector2(0, -70), "PLOP!", Palette.UI_HIGHLIGHT)


func _nearest_usable() -> HllInteractable:
	var best: HllInteractable = null
	var best_d: float = INF
	for key: StringName in _interactables:
		var it: HllInteractable = _interactables[key]
		if not it.active or it.busy or not bool(_plan_for(it)["usable"]):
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
	if target == null or baby.frozen_left > 0.0 or not baby.input_enabled:
		return
	target.highlighted = true
	if _prompt_quiet <= 0.0:
		var plan := _plan_for(target)
		hud.prompt_anchor = target.get_global_transform_with_canvas().origin + Vector2(0, -70)
		hud.prompt_icon = CHIP_ICONS.get(target.kind, "")
		hud.prompt = String(plan["prompt"])
	if Input.is_action_just_pressed("interact"):
		_interact(target)


## Does what the plan for this thing says: ask the household for each step, in order, and
## carry on only while it agrees.
func _interact(it: HllInteractable) -> void:
	_prompt_quiet = 1.9
	var plan := _plan_for(it)
	if bool(plan["local_hide"]):
		_toggle_hide(it)
		return
	if String(plan.get("panel", "")) != "":
		panel_requested.emit(String(plan["panel"]))
		return
	if String(plan["line"]) != "":
		_say(String(plan["line"]), it.kind)
		baby.pop(0.4)
		baby.show_face(&"sneaky", 0.8)
		return
	if bool(plan["slow_motion"]):
		_vase_sequence(it)
		return
	_run_steps(it, plan["steps"], bool(plan["ends_day"]))


func _run_steps(it: HllInteractable, steps: Array, ends_day: bool = false) -> void:
	if steps.is_empty():
		return
	var step: Dictionary = steps[0]
	var rest := steps.slice(1)
	var fields := step.duplicate()
	var verb := StringName(fields["verb"])
	fields.erase("verb")
	link.request(verb, fields, baby.position, _after_step.bind(it, verb, rest, ends_day))


func _after_step(
	answer: Dictionary, it: HllInteractable, verb: StringName, rest: Array, ends_day: bool
) -> void:
	_celebrate(answer, it, verb)
	if bool(answer["ok"]) and not rest.is_empty():
		_run_steps(it, rest, ends_day)
	elif ends_day:
		_say("Nap time!", it.kind)
		_finish_day()


func _on_answered(_request_id: String, answer: Dictionary) -> void:
	_react(answer.get("events", []))


func _on_events(events: Array) -> void:
	_react(events)


## What the baby does and says about an answer.
func _celebrate(answer: Dictionary, it: HllInteractable, verb: StringName) -> void:
	var line := String(answer.get("reason", ""))
	if line != "":
		_say(line, it.kind)
	if not bool(answer["ok"]):
		baby.pop(0.4)
		baby.show_face(&"sneaky", 0.8)
		return
	baby.pop(1.0)
	baby.show_face(&"happy", 1.4)
	if (
		verb in [&"take", &"eat", &"break_vase"]
		and it.kind in [&"flashlight", &"cookie_jar", &"vase"]
	):
		baby.mischief_left = MISCHIEF_WINDOW
	var fx_at: Vector2 = baby.position if verb == &"eat" else it.position
	HllFx.on_house_event(_actors, verb, fx_at + Vector2(0, -30))
	match verb:
		&"eat":
			baby.rush_left = SUGAR_RUSH_SECONDS
			HllFx.attach(baby, &"sugar_rush", Vector2(0, -40), SUGAR_RUSH_SECONDS)
			HllHouseFx.puff(_actors, baby.position, Palette.PERFECT, 14, 110.0)
			_toot_later(0.9)
		&"take":
			var tint: Color = Palette.PERFECT if it.kind == &"flashlight" else Palette.DAY_FLOOR
			HllHouseFx.puff(_actors, it.position, tint, 12, 90.0)
		&"feed_dog", &"pet_dog":
			HllHouseFx.puff(_actors, it.position + Vector2(0, -30), Palette.MISS, 10, 70.0, 0.8)
		&"feed":
			HllHouseFx.puff(_actors, it.position, Palette.DAY_FLOOR, 10, 80.0)
		&"hide", &"unhide":
			baby.hiding = verb == &"hide"
			it.occupied = baby.hiding
			HllHouseFx.puff(_actors, it.position, Palette.ONESIE[2], 8, 60.0)
		&"return_home":
			HllHouseFx.puff(_actors, it.position, Palette.NIGHT_GLOW, 14, 90.0, 0.7)


## Shows what the household reports besides the answer: noise the parent heard, cries,
## new powers, a closer watch.
func _react(events: Array) -> void:
	for event: Dictionary in events:
		match String(event.get("type", "")):
			"noise":
				if bool(event.get("heard", false)):
					parent_npc.investigate(HllHouseLayout.room_anchor(StringName(event["room"])))
			"cry":
				baby.show_face(&"scared", 1.2)
				HllFx.on_house_event(_actors, &"cry", baby.position + Vector2(0, -60))
				_popup(baby.position + Vector2(0, -70), "WAAH!", Palette.MISS, 30)
			"power_gained":
				hud.show_banner("New power: %s" % String(event.get("power", "")).capitalize(), 2.6)
				HllFx.on_house_event(_actors, &"power_gained", baby.position + Vector2(0, -90))
				HllFx.play(_actors, &"level_up", baby.position + Vector2(0, 30))
			"tier":
				hud.show_banner("The household is watching more closely.", 2.6)
				HllFx.on_house_event(_actors, &"tier", parent_npc.position + Vector2(0, -150))
			"suspicion":
				if float(event.get("delta", 0.0)) >= 10.0:
					HllFx.on_house_event(_actors, &"suspicion", baby.position + Vector2(0, -110))
					_popup(
						baby.position + Vector2(0, -90),
						String(event.get("reason", "")),
						Palette.MISS,
						22
					)


func _toggle_hide(it: HllInteractable) -> void:
	baby.hiding = not baby.hiding
	it.occupied = baby.hiding
	baby.pop(1.0)
	HllHouseFx.puff(_actors, it.position, Palette.ONESIE[2], 8, 60.0)
	HllFx.on_house_event(_actors, &"hide" if baby.hiding else &"unhide", it.position)
	_say("Shh..." if baby.hiding else "Boo!", &"toy_chest")


## Slow-motion wobble, then the crash. The parent rushes in when the household says so.
func _vase_sequence(it: HllInteractable) -> void:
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
	link.request(&"break_vase", {"at": "vase"}, baby.position, _after_vase.bind(it))


func _after_vase(answer: Dictionary, it: HllInteractable) -> void:
	it.wobble = 0.0
	it.busy = false
	if not bool(answer["ok"]):
		_celebrate(answer, it, &"break_vase")
		return
	it.used = true
	baby.mischief_left = MISCHIEF_WINDOW
	baby.show_face(&"happy", 2.0)
	baby.pop(1.0)
	HllHouseFx.puff(_actors, it.position + Vector2(0, -20), Palette.GOOD, 22, 150.0, 0.7)
	HllFx.on_house_event(_actors, &"break_vase", it.position + Vector2(0, -30))
	_popup(it.position + Vector2(0, -90), String(answer["reason"]), Palette.MISS, 40)
	_shake(12.0, 0.4)
	_hitstop(0.12)
	parent_npc.investigate(it.position + Vector2(-60, 40))


func _update_lights() -> void:
	var night: bool = mode != Mode.DAY
	var has_light: bool = link.holds(&"flashlight")
	_flash_light.enabled = night and has_light
	_glow_light.enabled = night
	var pulse: float = 0.75 + 0.25 * sin(Time.get_ticks_msec() * 0.005)
	for moon: PointLight2D in _moon_lights:
		moon.enabled = night
	for beacon: PointLight2D in _exit_lights:
		beacon.enabled = mode == Mode.BEDTIME
		beacon.energy = 0.6 + 0.5 * pulse
	_glow_light.texture_scale = 0.9 if not has_light else 0.55
	if baby.facing.length_squared() > 0.01:
		_flash_light.rotation = baby.facing.angle()


func _update_hud() -> void:
	if mode == Mode.DAY:
		hud.day_fraction = 1.0 - time_left / DAY_SECONDS
		hud.seconds_left = time_left


func _check_goals() -> void:
	for key: StringName in [&"window", &"door"]:
		var it: HllInteractable = _interactables[key]
		if baby.position.distance_to(it.position) <= it.radius:
			_escape(true)
			return


## Dawn ends for this baby when the household says how it went.
func _check_dawn() -> void:
	var result := String(link.view.get("dawn", ""))
	if result == "" or _sent_dawn:
		return
	_sent_dawn = true
	mode = Mode.IDLE
	baby.input_enabled = false
	hud.prompt = ""
	hud.show_banner(String(DAWN_BANNERS.get(result, DAWN_BANNERS["detected"])), 4.0)
	dawn_finished.emit(result)


## Presses "interact" at `kind` for the baby, which must already stand within reach. For
## tests, the shot tour and the autoplay driver, which play without a keyboard. Returns
## false when there is no such thing in reach or nothing to do with it now.
func interact_with(kind: StringName) -> bool:
	var it: HllInteractable = _interactables.get(kind)
	if it == null or it.busy or not bool(_plan_for(it)["usable"]):
		return false
	if baby.position.distance_to(it.position) > it.radius:
		return false
	link.report_position(baby.position)
	_interact(it)
	return true


## Where the thing of `kind` stands, or Vector2.INF when the house has none.
func position_of(kind: StringName) -> Vector2:
	var it: HllInteractable = _interactables.get(kind)
	return it.position if it != null else Vector2.INF


# --- endings --------------------------------------------------------------


func _finish_day() -> void:
	if mode != Mode.DAY or _day_ending:
		return
	_day_ending = true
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
		HllFx.on_house_event(_actors, &"escaped", baby.position + Vector2(0, -30))
	else:
		hud.show_banner("Busted! Back to bed.", 4.0)
	escaped.emit(success)


# --- feel -----------------------------------------------------------------


## A small speech chip above the baby that fades out. Never overlaps the banner.
## A sugary tummy: the baby toots a moment after the cookie.
func _toot_later(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	if is_instance_valid(baby) and is_instance_valid(_actors):
		HllFx.on_house_event(_actors, &"toot", baby.position + Vector2(-14, 8))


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
