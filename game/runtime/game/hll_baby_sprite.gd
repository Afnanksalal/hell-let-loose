class_name HllBabySprite
extends Node2D
## A baby assembled from the character art layers (body, onesie, head, face).
## It bobs on its own; `hop()` squashes and stretches it.

const CHAR_DIR := "res://assets/characters/"
const FACES: Array[String] = ["happy", "sneaky", "scared", "determined"]

var bob_height: float = 8.0
var bob_speed: float = 3.0

var _body: Sprite2D
var _onesie: Sprite2D
var _head: Sprite2D
var _face: Sprite2D
var _time: float = 0.0
var _hop: Tween


func _init() -> void:
	_body = _layer("baby_body")
	_onesie = _layer("baby_onesie")
	_head = _layer("baby_head")
	_face = _layer("baby_face_happy")


func _process(delta: float) -> void:
	_time += delta
	var wave := sin(_time * bob_speed)
	_body.position.y = -wave * bob_height
	_onesie.position.y = -wave * bob_height
	_head.position.y = -wave * bob_height * 1.3
	_face.position.y = -wave * bob_height * 1.3


## Colors by palette index.
func dress(onesie_index: int, skin_index: int) -> HllBabySprite:
	_onesie.modulate = Palette.ONESIE[onesie_index % Palette.ONESIE.size()]
	var skin: Color = Palette.SKIN[skin_index % Palette.SKIN.size()]
	_body.modulate = skin
	_head.modulate = skin
	return self


func set_face(face_name: String) -> void:
	_face.texture = load(CHAR_DIR + "baby_face_%s.svg" % face_name)


func hop() -> void:
	if _hop != null and _hop.is_valid():
		_hop.kill()
	scale = Vector2(1.25, 0.75)
	_hop = create_tween()
	_hop.tween_property(self, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(
		Tween.EASE_OUT
	)


func _layer(file: String) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = load(CHAR_DIR + file + ".svg")
	add_child(sprite)
	return sprite
