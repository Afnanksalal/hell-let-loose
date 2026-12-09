class_name HllArtShowcase
extends Node2D
## Demo for the art kit: rigged characters on a room plate. A/D change the onesie, W/S the
## expression, E flips day and night, Space fires the FX demo.

const ENV := "res://assets/environments/"
const EXPRESSIONS: Array[String] = ["happy", "sneaky", "scared", "determined"]
const THEME := preload("res://game/ui/theme/hll_theme.tres")
const AUTO_CYCLE_SECS := 2.5

var is_night: bool = false
var onesie_index: int = 0
var expression_index: int = 0

var _room: Sprite2D
var _baby: Node2D
var _sprite: HllBabySprite
var _wobblers: Array[Node2D] = []
var _camera: Camera2D
var _label: Label
var _auto_timer: float = 0.0
var _t: float = 0.0


func _ready() -> void:
	_camera = Camera2D.new()
	_camera.position = Vector2(480, 270)
	add_child(_camera)
	_room = Sprite2D.new()
	_room.centered = false
	add_child(_room)
	_build_baby()
	_build_cast()
	_build_hud()
	_apply_look(false)


func _actor(id: StringName, pos: Vector2, height: float) -> Node2D:
	var actor := HllRigActor.create(id, height)
	if actor == null:
		actor = HllRigActor.new()
	actor.position = pos
	add_child(actor)
	return actor


func _build_baby() -> void:
	_baby = Node2D.new()
	_baby.position = Vector2(420, 330)
	add_child(_baby)
	_sprite = HllBabySprite.new()
	_sprite.bob_height = 0.0
	_sprite.set_art_scale(0.8)
	_sprite.dress(onesie_index, 0)
	_baby.add_child(_sprite)


func _build_cast() -> void:
	var parent := _actor(&"mom", Vector2(790, 470), 230.0)
	var dog := _actor(&"biscuit", Vector2(230, 500), 130.0)
	var sock := _actor(&"mismatched_sock_monster", Vector2(620, 480), 240.0)
	var mobile := _actor(&"haunted_mobile", Vector2(250, 250), 220.0)
	_wobblers.assign([parent, dog, sock, mobile])
	_set_cast_visible(false)


func _set_cast_visible(night: bool) -> void:
	# Day: parent and dog. Night: the two haunts.
	_wobblers[0].visible = not night
	_wobblers[1].visible = not night
	_wobblers[2].visible = night
	_wobblers[3].visible = night


func _build_hud() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var panel: PanelContainer = PanelContainer.new()
	panel.theme = THEME
	panel.position = Vector2(16, 12)
	layer.add_child(panel)
	_label = Label.new()
	_label.text = "A/D onesie   W/S face   E day/night   Space FX"
	_label.theme = THEME
	panel.add_child(_label)


func _process(delta: float) -> void:
	_t += delta
	_baby.position.y = 330.0 + sin(_t * 3.0) * 6.0
	_baby.rotation = sin(_t * 1.5) * 0.03
	for i: int in _wobblers.size():
		var n: Node2D = _wobblers[i]
		n.rotation = sin(_t * (2.0 + i * 0.4) + i) * (0.08 if i >= 2 else 0.03)
	_auto_timer += delta
	if _auto_timer > AUTO_CYCLE_SECS:
		_auto_timer = 0.0
		_cycle(1, 1)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("move_right"):
		_cycle(1, 0)
	elif event.is_action_pressed("move_left"):
		_cycle(-1, 0)
	elif event.is_action_pressed("move_down"):
		_cycle(0, 1)
	elif event.is_action_pressed("move_up"):
		_cycle(0, -1)
	elif event.is_action_pressed("interact"):
		toggle_night()
	elif event.is_action_pressed("confirm"):
		fx_demo()


func _cycle(onesie_step: int, face_step: int) -> void:
	var count: int = Palette.ONESIE.size()
	onesie_index = posmod(onesie_index + onesie_step, count)
	expression_index = posmod(expression_index + face_step, EXPRESSIONS.size())
	_auto_timer = 0.0
	_sprite.dress(onesie_index, 0)
	_sprite.set_face(EXPRESSIONS[expression_index])
	HllFx.squash_stretch(_baby)


func toggle_night() -> void:
	_apply_look(not is_night)
	HllFx.screen_shake(_camera, 6.0, 0.25)


func _apply_look(night: bool) -> void:
	is_night = night
	_room.texture = HllHouseArt.texture(
		ENV + ("room_nursery_night.png" if night else "room_nursery_day.png")
	)
	_room.scale = Vector2.ONE * (1920.0 / _room.texture.get_width())
	_set_cast_visible(night)
	_baby.modulate = Color(0.62, 0.66, 0.92) if night else Color.WHITE
	_sprite.dress(onesie_index, 0)


func fx_demo() -> void:
	var at: Vector2 = _baby.position + Vector2(0, -150)
	var grades: Array = [["PERFECT!", Palette.PERFECT], ["GOOD", Palette.GOOD], ["OK", Palette.OK]]
	var pick: Array = grades[randi() % grades.size()]
	HllFx.pop_text(self, pick[0], pick[1], at)
	HllFx.spawn_burst(self, _baby.position, pick[1])
	HllFx.punch_scale(_baby)
	HllFx.screen_shake(_camera, 14.0, 0.35)
	HllFx.hit_stop(get_tree(), 0.06)
