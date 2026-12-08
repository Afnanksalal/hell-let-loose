class_name HllBabyBadge
extends Control
## A lobby baby: the character drawn from its part ids. It hops when the ready flag flips
## and moves faster once ready.

const BABY_SCALE := 0.32

## The look to draw. Setting it redraws only when the look changed.
var look: HllLook = HllLook.default_look():
	set(value):
		look = value if value != null else HllLook.default_look()
		_dress()
var is_ready: bool = false:
	set(value):
		if value != is_ready:
			is_ready = value
			_view.set_pose(HllPose.MOVE if value else HllPose.IDLE)
			_hop()

var _holder: Node2D
var _view: HllCharacterView
var _shown: String = ""
var _hop_tween: Tween


func _init() -> void:
	custom_minimum_size = Vector2(84, 84)
	# The hop scales the holder, so the badge scale lives on the character itself.
	_holder = Node2D.new()
	add_child(_holder)
	_view = HllCharacterView.new()
	_view.scale = Vector2.ONE * BABY_SCALE
	_holder.add_child(_view)


func _ready() -> void:
	_holder.position = size * 0.5 + Vector2(0, 4)
	resized.connect(func() -> void: _holder.position = size * 0.5 + Vector2(0, 4))
	_dress()


## The character view, so a screen can ask what was drawn.
func view() -> HllCharacterView:
	return _view


func _dress() -> void:
	if _view == null or look.signature() == _shown:
		return
	_shown = look.signature()
	_view.show_look(look)


func _hop() -> void:
	if _hop_tween != null and _hop_tween.is_valid():
		_hop_tween.kill()
	_holder.scale = Vector2(1.25, 0.75)
	_hop_tween = create_tween()
	(
		_hop_tween
		. tween_property(_holder, "scale", Vector2.ONE, 0.5)
		. set_trans(Tween.TRANS_ELASTIC)
		. set_ease(Tween.EASE_OUT)
	)
