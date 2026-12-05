class_name HllPhaseTransition
extends CanvasLayer
## The wipe between phases: a circle iris closes, a big title card squashes in
## ("DAY 2 - BEDTIME"), the swap callback runs while the screen is covered, then
## the iris opens on the new phase.

const IRIS_SHADER := preload("res://game/runtime/fx/shaders/iris_wipe.gdshader")
const OPEN_RADIUS := 1.6
const CLOSE_SEC := 0.45
const HOLD_SEC := 0.8
const OPEN_SEC := 0.55

var is_playing: bool = false

var _iris: ColorRect
var _material: ShaderMaterial
var _card: Label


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
	_card = HllUi.label("", 84, Palette.UI_HIGHLIGHT, 20)
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card.visible = false
	add_child(_card)


## Covers the screen, shows `title`, calls `swap` while covered, then reveals.
## `instant` runs the swap at once with no animation (tests).
func play(title: String, swap: Callable, instant: bool = false) -> void:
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
	await _show_card(title)
	swap.call()
	await get_tree().create_timer(HOLD_SEC).timeout
	_card.visible = false
	var open := create_tween()
	open.tween_method(_set_radius, 0.0, OPEN_RADIUS, OPEN_SEC).set_trans(Tween.TRANS_QUAD).set_ease(
		Tween.EASE_OUT
	)
	await open.finished
	_iris.visible = false
	is_playing = false


func _show_card(title: String) -> void:
	_card.text = title
	_card.visible = true
	_card.pivot_offset = _card.size * 0.5
	_card.scale = Vector2(1.7, 0.15)
	_card.rotation = deg_to_rad(-6.0)
	var pop := create_tween().set_parallel(true)
	pop.tween_property(_card, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_ELASTIC).set_ease(
		Tween.EASE_OUT
	)
	pop.tween_property(_card, "rotation", deg_to_rad(-2.0), 0.55).set_trans(Tween.TRANS_BACK)
	await get_tree().create_timer(0.15).timeout


func _set_radius(value: float) -> void:
	_material.set_shader_parameter("radius", value)


func _play_sfx() -> void:
	var audio := get_node_or_null("/root/Audio") as HllAudio
	if audio != null:
		audio.play_sfx(&"phase_whoosh")
