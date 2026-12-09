class_name HllPhaseTransition
extends CanvasLayer
## The wipe between phases: a circle iris closes, a big title card squashes in
## ("DAY 2 - BEDTIME"), the swap callback runs while the screen is covered, then
## the iris opens on the new phase.

const IRIS_SHADER := preload("res://game/runtime/fx/shaders/iris_wipe.gdshader")
const CARD_SIZE := Vector2(960.0, 180.0)
const CARD_DIR := "res://assets/ui/card_"
const OPEN_RADIUS := 1.6
const CLOSE_SEC := 0.45
const HOLD_SEC := 0.8
const OPEN_SEC := 0.55

var is_playing: bool = false

var _iris: ColorRect
var _material: ShaderMaterial
var _card: TextureRect
var _title: Label


func _ready() -> void:
	layer = 100
	_iris = ColorRect.new()
	_iris.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_iris.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_material = ShaderMaterial.new()
	_material.shader = IRIS_SHADER
	_material.set_shader_parameter("radius", OPEN_RADIUS)
	_iris.material = _material
	_iris.visible = false
	add_child(_iris)
	_card = TextureRect.new()
	_card.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_card.stretch_mode = TextureRect.STRETCH_SCALE
	_card.size = CARD_SIZE
	_card.position = Vector2(0.0, (540.0 - CARD_SIZE.y) * 0.5)
	_card.pivot_offset = CARD_SIZE * 0.5
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	add_child(_card)
	_title = HllUi.label("", 44, Palette.UI_HIGHLIGHT, 14)
	_title.size = CARD_SIZE
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title.add_theme_constant_override("line_spacing", -8)
	_card.add_child(_title)


## Covers the screen, shows `title`, calls `swap` while covered, then reveals.
## `instant` runs the swap at once with no animation (tests).
func play(title: String, swap: Callable, instant: bool = false, card: String = "day") -> void:
	if instant:
		swap.call()
		return
	is_playing = true
	_play_sfx()
	_iris.visible = true
	_set_radius(OPEN_RADIUS)
	var close := create_tween()
	(
		close
		. tween_method(_set_radius, OPEN_RADIUS, 0.0, CLOSE_SEC)
		. set_trans(Tween.TRANS_QUAD)
		. set_ease(Tween.EASE_IN)
	)
	await close.finished
	await _show_card(title, card)
	swap.call()
	await get_tree().create_timer(HOLD_SEC).timeout
	await _hide_card()
	var open := create_tween()
	open.tween_method(_set_radius, 0.0, OPEN_RADIUS, OPEN_SEC).set_trans(Tween.TRANS_QUAD).set_ease(
		Tween.EASE_OUT
	)
	await open.finished
	_iris.visible = false
	is_playing = false


func _show_card(title: String, card: String) -> void:
	_card.texture = HllHouseArt.texture(CARD_DIR + card + ".png", HllSkinBox.ART_SCALE)
	_title.text = title
	_card.visible = true
	_card.position.x = -CARD_SIZE.x
	_card.scale = Vector2(1.0, 0.4)
	_card.rotation = 0.0
	var slide := create_tween().set_parallel(true)
	slide.tween_property(_card, "position:x", 0.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	slide.tween_property(_card, "scale", Vector2.ONE, 0.7).set_trans(Tween.TRANS_ELASTIC).set_ease(
		Tween.EASE_OUT
	)
	await get_tree().create_timer(0.15).timeout


func _hide_card() -> void:
	var out := create_tween().set_parallel(true)
	out.tween_property(_card, "position:x", CARD_SIZE.x, 0.3).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_IN
	)
	out.tween_property(_card, "scale", Vector2(1.0, 0.5), 0.3)
	await out.finished
	_card.visible = false


func _set_radius(value: float) -> void:
	_material.set_shader_parameter("radius", value)


func _play_sfx() -> void:
	var audio := get_node_or_null("/root/Audio") as HllAudio
	if audio != null:
		audio.play_sfx(&"phase_whoosh")
