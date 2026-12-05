class_name HllBabyBadge
extends Control
## A lobby baby: the character art in the player's colors. It hops when the ready flag flips
## and bobs faster once ready.

const BABY_SCALE := 0.32

var onesie: Color = Palette.ONESIE[0]:
	set(value):
		onesie = value
		_dress()
var skin: Color = Palette.SKIN[0]:
	set(value):
		skin = value
		_dress()
var is_ready: bool = false:
	set(value):
		if value != is_ready:
			is_ready = value
			_baby.bob_speed = 6.0 if value else 3.0
			_baby.set_face("happy" if value else "sneaky")
			_baby.hop()

var _holder: Node2D
var _baby: HllBabySprite


func _init() -> void:
	custom_minimum_size = Vector2(84, 84)
	# hop() resets the sprite scale to 1, so the badge scale lives on a holder node.
	_holder = Node2D.new()
	_holder.scale = Vector2.ONE * BABY_SCALE
	add_child(_holder)
	_baby = HllBabySprite.new()
	_baby.bob_height = 12.0
	_holder.add_child(_baby)
	_baby.set_face("sneaky")


func _ready() -> void:
	_holder.position = size * 0.5 + Vector2(0, 4)
	resized.connect(func() -> void: _holder.position = size * 0.5 + Vector2(0, 4))
	_dress()


func _dress() -> void:
	if _baby == null:
		return
	# Layers are body, onesie, head, face (see HllBabySprite).
	_baby.get_child(0).modulate = skin
	_baby.get_child(1).modulate = onesie
	_baby.get_child(2).modulate = skin
