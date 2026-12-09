class_name HllBabySprite
extends Node2D
## A baby assembled from the character art layers, bottom to top: body (skin),
## onesie, head (skin), skin shading, face, optional hair tuft or hat.
## It bobs on its own; `hop()` squashes and stretches it.
## Layers are rasterised at the size they are drawn (see HllHouseArt), so the
## baby stays crisp at any `art_scale`. The node origin is the centre of the
## 256 px art canvas.

const FACES: Array[String] = ["happy", "sneaky", "scared", "determined"]
## Hair tufts take a hair colour, hats are fully coloured.
const TUFTS: Array[String] = ["hair_tuft_1", "hair_tuft_2", "hair_tuft_3"]
const HATS: Array[String] = ["hat_beanie", "hat_bow", "hat_dino"]
const HAIR: Array[Color] = [
	Color("#3b2418"), Color("#7a4a2c"), Color("#e0a030"), Color("#c0502a"), Color("#1d1330")
]

var bob_height: float = 8.0
var bob_speed: float = 3.0
## On-screen size of the 256 px art canvas as a multiple of 1.0.
var art_scale: float = 1.0

var _body: Sprite2D
var _onesie: Sprite2D
var _head: Sprite2D
var _shading: Sprite2D
var _face: Sprite2D
var _topper: Sprite2D
var _face_name: String = "happy"
var _topper_name: String = ""
var _time: float = 0.0
var _hop: Tween


## The rig drawing this baby when the baby base rig ships (D200), else null and the SVG
## layers draw it.
var _rig: HllRig = null


func _init(rig_data: HllRigData = null) -> void:
	_body = _layer("baby_body")
	_onesie = _layer("baby_onesie")
	_head = _layer("baby_head")
	_shading = _layer("skin_shading")
	_face = _layer("baby_face_happy")
	_topper = _layer("")
	_topper.visible = false
	var data := rig_data if rig_data != null else HllRigLibrary.base_rig(&"baby")
	if data != null:
		_use_rig(data)


## The rig drawing this baby, or null when the old layered art does.
func rig() -> HllRig:
	return _rig


func _use_rig(data: HllRigData) -> void:
	for layer: Sprite2D in [_body, _onesie, _head, _shading, _face, _topper]:
		layer.visible = false
	_rig = HllRig.new(data)
	_rig.name = "Rig"
	# The rig root (the feet) stands on the bottom edge of the 256 px canvas.
	_rig.position = Vector2(0.0, 128.0 * art_scale)
	_rig.scale = Vector2.ONE * art_scale
	add_child(_rig)
	_rig.play_face(StringName("face_%s" % _face_name))


## A look from a seed: {skin, onesie, topper ("" for none), hair}. Same seed, same look.
static func look_for_seed(seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var toppers: Array[String] = ["", "", "", "", ""]
	toppers.append_array(TUFTS)
	toppers.append_array(HATS)
	return {
		"skin": rng.randi() % Palette.SKIN.size(),
		"onesie": rng.randi() % Palette.ONESIE.size(),
		"topper": toppers[rng.randi() % toppers.size()],
		"hair": rng.randi() % HAIR.size(),
	}


func _process(delta: float) -> void:
	if _rig != null:
		return
	_time += delta
	var wave := sin(_time * bob_speed)
	var lift: float = -wave * bob_height
	_body.position.y = lift
	_onesie.position.y = lift
	for layer: Sprite2D in [_head, _shading, _face, _topper]:
		layer.position.y = lift * 1.3


## Colors by palette index.
func dress(onesie_index: int, skin_index: int) -> HllBabySprite:
	var onesie: Color = Palette.ONESIE[onesie_index % Palette.ONESIE.size()]
	_onesie.modulate = onesie
	var skin: Color = Palette.SKIN[skin_index % Palette.SKIN.size()]
	_body.modulate = skin
	_head.modulate = skin
	if _rig != null:
		_rig.set_role_tint(&"skin", skin)
		_rig.set_role_tint(&"clothing", onesie)
	return self


## Applies a `look_for_seed` result.
func apply_look(look: Dictionary) -> HllBabySprite:
	dress(int(look["onesie"]), int(look["skin"]))
	set_topper(String(look["topper"]), HAIR[int(look["hair"]) % HAIR.size()])
	return self


## `art` is a hair tuft or hat file name without extension; "" removes it.
## On a rig it is a frame of the `hair` or `headwear` swap slot (the identity part id).
func set_topper(art: String, hair_color: Color = Color.WHITE) -> void:
	_topper_name = art
	if _rig != null:
		_rig.set_role_tint(&"hair", hair_color)
		var picks := {
			&"hair": StringName(art) if art.begins_with("hair_") else &"none",
			&"headwear": StringName(art) if art.begins_with("hat_") else &"none",
		}
		for slot: StringName in picks:
			if not _rig.data.slots.has(slot):
				continue
			var shown := _rig.set_swap(slot, picks[slot]) or _rig.set_swap(slot, &"none")
			_rig.set_slot_visible(slot, shown)
		return
	_topper.visible = art != ""
	_topper.modulate = hair_color if art.begins_with("hair_") else Color.WHITE
	if art != "":
		_topper.texture = HllHouseArt.character(StringName(art), art_scale)


func topper() -> String:
	return _topper_name


func set_face(face_name: String) -> void:
	if face_name == _face_name:
		return
	_face_name = face_name
	if _rig != null:
		_rig.play_face(StringName("face_%s" % face_name))
		return
	_face.texture = HllHouseArt.character(StringName("baby_face_%s" % face_name), art_scale)


## Re-rasterises every layer for a new on-screen size.
func set_art_scale(value: float) -> void:
	art_scale = value
	if _rig != null:
		_rig.position = Vector2(0.0, HllRigLibrary.CANVAS_FEET_Y * art_scale)
		_rig.scale = Vector2.ONE * art_scale
		return
	_retexture()


func hop() -> void:
	if _hop != null and _hop.is_valid():
		_hop.kill()
	scale = Vector2(1.25, 0.75)
	_hop = create_tween()
	_hop.tween_property(self, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(
		Tween.EASE_OUT
	)


func _retexture() -> void:
	_body.texture = HllHouseArt.character(&"baby_body", art_scale)
	_onesie.texture = HllHouseArt.character(&"baby_onesie", art_scale)
	_head.texture = HllHouseArt.character(&"baby_head", art_scale)
	_shading.texture = HllHouseArt.character(&"skin_shading", art_scale)
	_face.texture = HllHouseArt.character(StringName("baby_face_%s" % _face_name), art_scale)
	if _topper_name != "":
		_topper.texture = HllHouseArt.character(StringName(_topper_name), art_scale)


func _layer(file: String) -> Sprite2D:
	var sprite := Sprite2D.new()
	# Textures are rasterised at HllHouseArt.RES times their size.
	sprite.scale = Vector2.ONE / HllHouseArt.RES
	if file != "":
		sprite.texture = HllHouseArt.character(StringName(file), art_scale)
	add_child(sprite)
	return sprite
