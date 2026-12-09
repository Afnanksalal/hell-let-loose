class_name HllCursors
extends Node
## The cartoon cursor set (default arrow, pointing hand, grabbing fist), autoloaded as
## `Cursors`. Buttons and sliders show the pointing hand and the fist while pressed.

const DIR := "res://assets/ui/cursors/"
## Cursor name, Input shape and hotspot in the 48 px art.
const SET: Array = [
	["cursor_default", Input.CURSOR_ARROW, Vector2(2, 0)],
	["cursor_pointer", Input.CURSOR_POINTING_HAND, Vector2(4, 0)],
	["cursor_grab", Input.CURSOR_DRAG, Vector2(24, 24)],
	["cursor_grab", Input.CURSOR_CAN_DROP, Vector2(24, 24)],
]


func _ready() -> void:
	install()
	get_tree().node_added.connect(_on_node_added)


## Registers the three cursors with the engine.
static func install() -> void:
	for entry: Array in SET:
		var tex: Texture2D = load(DIR + String(entry[0]) + ".png")
		Input.set_custom_mouse_cursor(tex, entry[1] as Input.CursorShape, entry[2] as Vector2)


## Pointing hand over a pressable control, fist while it is held down.
static func style(control: Control) -> void:
	if control is BaseButton:
		var button := control as BaseButton
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.button_down.connect(_set_shape.bind(button, Control.CURSOR_DRAG))
		button.button_up.connect(_set_shape.bind(button, Control.CURSOR_POINTING_HAND))
	elif control is Slider:
		control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


static func _set_shape(button: BaseButton, shape: Control.CursorShape) -> void:
	button.mouse_default_cursor_shape = shape


func _on_node_added(node: Node) -> void:
	var control := node as Control
	if control != null and (control is BaseButton or control is Slider):
		style(control)
