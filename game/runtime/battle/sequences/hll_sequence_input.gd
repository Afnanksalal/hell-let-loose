class_name HllSequenceInput
extends RefCounted
## Keyboard and controller input for fight sequences, as five abstract controls. A
## sequence turns a control into its own event (`HllFightSequence.control_event`), so
## the same kind plays with arrows, WASD, the D-pad, the left stick and the face buttons.

enum Pad { LEFT, RIGHT, UP, DOWN, ACTION }

const STICK_THRESHOLD: float = 0.55
## The same keys as the rhythm lanes: arrows, or D F J K for left, down, up, right.
const KEY_CONTROLS: Dictionary = {
	KEY_LEFT: Pad.LEFT,
	KEY_D: Pad.LEFT,
	KEY_RIGHT: Pad.RIGHT,
	KEY_K: Pad.RIGHT,
	KEY_UP: Pad.UP,
	KEY_J: Pad.UP,
	KEY_DOWN: Pad.DOWN,
	KEY_F: Pad.DOWN,
	KEY_SPACE: Pad.ACTION,
	KEY_ENTER: Pad.ACTION,
	KEY_KP_ENTER: Pad.ACTION,
}
const BUTTON_CONTROLS: Dictionary = {
	JOY_BUTTON_DPAD_LEFT: Pad.LEFT,
	JOY_BUTTON_DPAD_RIGHT: Pad.RIGHT,
	JOY_BUTTON_DPAD_UP: Pad.UP,
	JOY_BUTTON_DPAD_DOWN: Pad.DOWN,
	JOY_BUTTON_LEFT_SHOULDER: Pad.LEFT,
	JOY_BUTTON_RIGHT_SHOULDER: Pad.RIGHT,
	JOY_BUTTON_X: Pad.LEFT,
	JOY_BUTTON_A: Pad.DOWN,
	JOY_BUTTON_Y: Pad.UP,
	JOY_BUTTON_B: Pad.RIGHT,
}

## Stick directions currently held per device, so a held stick presses once.
var _stick: Dictionary = {}


## What an input event means: {control, down, device} or {} when it means nothing.
## A stick push counts as one press until the stick returns to the middle.
func translate(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		return _key_event(event as InputEventKey)
	if event is InputEventJoypadButton:
		return _button_event(event as InputEventJoypadButton)
	if event is InputEventJoypadMotion:
		return _stick_event(event as InputEventJoypadMotion)
	return {}


static func _key_event(key: InputEventKey) -> Dictionary:
	var code := key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
	var control := _key_control(code)
	if key.echo or control < 0:
		return {}
	return {"control": control, "down": key.pressed, "device": -1}


static func _button_event(button: InputEventJoypadButton) -> Dictionary:
	var control := int(BUTTON_CONTROLS.get(button.button_index, -1))
	if button.button_index == JOY_BUTTON_START:
		control = Pad.ACTION
	if control < 0:
		return {}
	return {"control": control, "down": button.pressed, "device": button.device}


## The control a keyboard code stands for, or -1. Space and enter are the action.
static func _key_control(code: int) -> int:
	return int(KEY_CONTROLS.get(code, -1))


## The four arrow-like controls as a lane 0..3 (left, down, up, right), or -1.
static func lane_of(control: int) -> int:
	match control:
		Pad.LEFT:
			return 0
		Pad.DOWN:
			return 1
		Pad.UP:
			return 2
		Pad.RIGHT:
			return 3
	return -1


func _stick_event(motion: InputEventJoypadMotion) -> Dictionary:
	var control := -1
	if motion.axis == JOY_AXIS_LEFT_X:
		control = Pad.LEFT if motion.axis_value < 0.0 else Pad.RIGHT
	elif motion.axis == JOY_AXIS_LEFT_Y:
		control = Pad.UP if motion.axis_value < 0.0 else Pad.DOWN
	if control < 0:
		return {}
	var key := "%d:%d" % [motion.device, motion.axis]
	var held: int = int(_stick.get(key, -1))
	if absf(motion.axis_value) >= STICK_THRESHOLD:
		if held == control:
			return {}
		_stick[key] = control
		return {"control": control, "down": true, "device": motion.device}
	if held >= 0 and absf(motion.axis_value) < STICK_THRESHOLD * 0.5:
		_stick.erase(key)
		return {"control": held, "down": false, "device": motion.device}
	return {}
