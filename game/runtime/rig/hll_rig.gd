# gdlint: disable=max-public-methods
class_name HllRig
extends Node2D
## Draws and animates one character rig (HllRigData).
##
## Node tree: this node -> `Body` (rig scale and flip) -> one Sprite2D per part and swap
## slot in draw order, then `Skeleton` with a Node2D per bone (for attaching things to a
## bone). Sprites are flat children so draw order is the rig's z order without touching
## `z_index`, which would lift parts above the rest of the scene.
##
## Animation is stepped: the pose changes only when the anim frame (time * fps) changes,
## and keys hold until the next key (inbetweened with smoothstep when the anim eases).
## Layers, highest priority first, for swap slots: lip-sync (mouth), the face anim, the
## body anim, the slot's base frame (`set_swap`, else the rig default). Face anim bone
## keys are added on top of the body pose (rotation and offset add, scale multiplies).
##
## Time comes from `advance`, which tests call with fixed steps; `auto_advance` lets
## `_process` do it in the running game.

signal on_event(event: StringName, anim: StringName)
signal anim_finished(anim: StringName)

## How long the last viseme of a lip-sync list stays before the mouth is released.
const LIP_TAIL: float = 0.1
const MAX_PASSES_PER_STEP: int = 4
const FLASH_SHADER: Shader = preload("res://game/runtime/rig/hll_rig_flash.gdshader")

var data: HllRigData
var auto_advance: bool = true
var anim_name: StringName = &""
var face_name: StringName = &""
## Body anim clock in seconds since `play`.
var elapsed: float = 0.0

var _body: Node2D
var _skeleton: Node2D
var _bones: Array[Node2D] = []
## Bone transforms relative to Body, in bone order.
var _world: Array[Transform2D] = []
var _part_sprites: Dictionary = {}
var _slot_sprites: Dictionary = {}
var _sprite_list: Array[Sprite2D] = []
var _sprite_bones: PackedInt32Array = PackedInt32Array()
var _base_frames: Dictionary = {}
var _hidden_slots: Dictionary = {}
var _shown: Dictionary = {}
var _anim: HllRigData.Anim = null
var _abs_frame: int = -1
var _finished: bool = false
var _face: HllRigData.Anim = null
var _face_time: float = 0.0
var _face_abs: int = -1
var _lip: Array = []
var _lip_time: float = 0.0
var _lip_end: float = -1.0
var _flipped: bool = false
var _flash_left: float = 0.0
var _flash_total: float = 0.0
var _material: ShaderMaterial = null
## Per-instance bone rest positions (bone -> Vector2) that replace the rig data's `pos`.
## A shared rig whose parts differ in shape (the minion body) places its bones with this.
var _bone_pos: Dictionary = {}


func _init(p_data: HllRigData = null) -> void:
	_body = Node2D.new()
	_body.name = "Body"
	_body.use_parent_material = true
	add_child(_body)
	if p_data != null:
		setup(p_data)


func _process(delta: float) -> void:
	if auto_advance:
		advance(delta)


## Builds the node tree for `p_data` and shows the rest pose (or idle when it has one).
func setup(p_data: HllRigData) -> void:
	assert(p_data != null and p_data.ok(), "HllRig.setup needs a valid rig")
	for child in _body.get_children():
		_body.remove_child(child)
		child.free()
	data = p_data
	_bones.clear()
	_world.clear()
	_part_sprites.clear()
	_slot_sprites.clear()
	_base_frames.clear()
	_hidden_slots.clear()
	_shown.clear()
	_sprite_list.clear()
	_sprite_bones = PackedInt32Array()
	_body.scale = Vector2(-data.scale if _flipped else data.scale, data.scale)
	for piece in data.draw_order:
		var sprite := Sprite2D.new()
		sprite.name = ("slot_%s" if piece.is_slot else "part_%s") % piece.id
		sprite.centered = false
		sprite.offset = -piece.pivot
		sprite.use_parent_material = true
		if piece.is_slot:
			_slot_sprites[piece.id] = sprite
			_shown[piece.id] = &""
		else:
			sprite.texture = HllRigLibrary.texture(piece.file)
			_part_sprites[piece.id] = sprite
		sprite.set_meta(&"bone", data.bone_index[piece.bone])
		_sprite_list.append(sprite)
		_sprite_bones.append(int(data.bone_index[piece.bone]))
		_body.add_child(sprite)
	_skeleton = Node2D.new()
	_skeleton.name = "Skeleton"
	_skeleton.use_parent_material = true
	_body.add_child(_skeleton)
	for bone in data.bones:
		var node := Node2D.new()
		node.name = String(bone.name)
		node.use_parent_material = true
		var parent: Node2D = _skeleton if bone.parent_index < 0 else _bones[bone.parent_index]
		parent.add_child(node)
		_bones.append(node)
		_world.append(Transform2D.IDENTITY)
	_anim = null
	_face = null
	_lip.clear()
	_lip_end = -1.0
	anim_name = &""
	face_name = &""
	if not play(&"idle"):
		_apply()


# --- body and face anims -------------------------------------------------------------


func has_anim(clip: StringName) -> bool:
	return data != null and data.anims.has(clip)


## Starts an anim from frame 0. Playing the anim that is already playing does nothing
## unless `restart`. Returns false (and changes nothing) for an unknown anim.
func play(clip: StringName, restart: bool = false) -> bool:
	if not has_anim(clip):
		return false
	if clip == anim_name and not restart:
		return true
	_anim = data.anims[clip]
	anim_name = clip
	elapsed = 0.0
	_abs_frame = -1
	_finished = false
	_step_body(0)
	_apply()
	return true


## Moves a bone's rest position for this rig only (`pos` of the rig data stays shared).
func set_bone_pos(bone: StringName, pos: Vector2) -> bool:
	if data == null or not data.bone_index.has(bone):
		return false
	_bone_pos[bone] = pos
	_apply()
	return true


## Stops the body anim and shows the rest pose (bones at `pos`, slots at base frames).
func stop() -> void:
	_anim = null
	anim_name = &""
	elapsed = 0.0
	_abs_frame = -1
	_finished = false
	_apply()


## Plays a face anim over the body anim; `&""` clears it.
func play_face(clip: StringName) -> bool:
	if clip == &"":
		_face = null
		face_name = &""
		_apply()
		return true
	if not has_anim(clip):
		return false
	_face = data.anims[clip]
	face_name = clip
	_face_time = 0.0
	_face_abs = 0
	_fire(_face, 0)
	_apply()
	return true


## The body anim frame being shown.
func frame() -> int:
	return _local(_anim, _abs_frame) if _anim != null else 0


func is_finished() -> bool:
	return _finished


## Moves every clock forward by `delta` seconds.
func advance(delta: float) -> void:
	if data == null:
		return
	delta = maxf(delta, 0.0)
	var dirty := false
	if _anim != null:
		elapsed += delta
		var target := int(floor(elapsed * _anim.fps + 0.000001))
		if target != _abs_frame:
			_step_body(target)
			dirty = true
	if _face != null:
		_face_time += delta
		var ft := int(floor(_face_time * _face.fps + 0.000001))
		if ft != _face_abs:
			_step_face(ft)
			dirty = true
	if _lip_end >= 0.0:
		var before := _lip_frame()
		_lip_time += delta
		if _lip_time > _lip_end:
			_lip_end = -1.0
			_lip.clear()
		dirty = dirty or before != _lip_frame()
	if _flash_left > 0.0:
		_flash_left = maxf(_flash_left - delta, 0.0)
		_update_flash()
	if dirty:
		_apply()


func _step_body(target: int) -> void:
	var from := _abs_frame + 1
	if not _anim.loop:
		for f in range(from, mini(target, _anim.length - 1) + 1):
			_fire(_anim, f)
	else:
		var limit := _anim.length * MAX_PASSES_PER_STEP
		if target - from >= limit:
			from = target - limit + 1
		for f in range(from, target + 1):
			_fire(_anim, _local(_anim, f))
	_abs_frame = target
	if not _anim.loop and target >= _anim.length and not _finished:
		_finished = true
		anim_finished.emit(anim_name)


func _step_face(target: int) -> void:
	var from := _face_abs + 1
	if not _face.loop:
		for f in range(from, mini(target, _face.length - 1) + 1):
			_fire(_face, f)
	else:
		var limit := _face.length * MAX_PASSES_PER_STEP
		if target - from >= limit:
			from = target - limit + 1
		for f in range(from, target + 1):
			_fire(_face, _local(_face, f))
	_face_abs = target


func _fire(anim: HllRigData.Anim, local: int) -> void:
	for e: Array in anim.events:
		if int(e[0]) == local:
			on_event.emit(e[1], anim.name)
		elif int(e[0]) > local:
			break


static func _local(anim: HllRigData.Anim, absolute: int) -> int:
	if absolute < 0:
		return 0
	if anim.loop:
		return absolute % anim.length
	return mini(absolute, anim.length - 1)


# --- lip-sync ------------------------------------------------------------------------


## Drives the mouth from `[[t_seconds, mouth_frame], ...]` (rising times). The mouth is
## released LIP_TAIL seconds after the last viseme. Returns false, and changes nothing,
## when the rig has no mouth slot or the list names an unknown frame.
func lip_sync(visemes: Array) -> bool:
	if data == null or not data.slots.has(&"mouth"):
		return false
	var mouth: HllRigData.Piece = data.slots[&"mouth"]
	var list: Array = []
	var last := -INF
	for v: Variant in visemes:
		if not v is Array or (v as Array).size() != 2:
			return false
		if not (v[0] is float or v[0] is int):
			return false
		var t := float(v[0])
		var f := StringName(str(v[1]))
		if not is_finite(t) or t < last or not mouth.frames.has(f):
			return false
		last = t
		list.append([t, f])
	if list.is_empty():
		return false
	_lip = list
	_lip_time = 0.0
	_lip_end = float(list[list.size() - 1][0]) + LIP_TAIL
	_apply()
	return true


func stop_lip_sync() -> void:
	_lip.clear()
	_lip_end = -1.0
	_apply()


func is_speaking() -> bool:
	return _lip_end >= 0.0


func _lip_frame() -> StringName:
	var out := &""
	for v: Array in _lip:
		if float(v[0]) <= _lip_time:
			out = v[1]
		else:
			break
	return out


# --- swaps, flip, tint, flash ----------------------------------------------------------


## Sets the base frame of a slot (what shows when no anim keys it). False when unknown.
func set_swap(slot: StringName, frame_id: StringName) -> bool:
	if data == null or not data.slots.has(slot):
		return false
	if not (data.slots[slot] as HllRigData.Piece).frames.has(frame_id):
		return false
	_base_frames[slot] = frame_id
	_apply()
	return true


func set_slot_visible(slot: StringName, on: bool) -> void:
	if on:
		_hidden_slots.erase(slot)
	else:
		_hidden_slots[slot] = true
	if _slot_sprites.has(slot):
		(_slot_sprites[slot] as Sprite2D).visible = on


## The frame a slot shows now.
func swap_of(slot: StringName) -> StringName:
	return _shown.get(slot, &"")


func set_flip(on: bool) -> void:
	_flipped = on
	if data != null:
		_body.scale = Vector2(-data.scale if on else data.scale, data.scale)


func is_flipped() -> bool:
	return _flipped


## Tints one part or swap slot (self_modulate keeps the drawn shading).
func set_tint(target: StringName, color: Color) -> bool:
	var found := false
	for d: Dictionary in [_part_sprites, _slot_sprites]:
		if d.has(target):
			(d[target] as Sprite2D).self_modulate = color
			found = true
	return found


## Tints every part and slot whose rig `tint` role is `role` (skin, clothing, hair).
func set_role_tint(role: StringName, color: Color) -> int:
	var n := 0
	if data == null:
		return n
	for piece in data.draw_order:
		if piece.tint == role:
			var d: Dictionary = _slot_sprites if piece.is_slot else _part_sprites
			(d[piece.id] as Sprite2D).self_modulate = color
			n += 1
	return n


## Flashes the whole rig to `color`, fading over `seconds`.
func flash(seconds: float = 0.12, color: Color = Color.WHITE) -> void:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = FLASH_SHADER
	_material.set_shader_parameter(&"flash_color", color)
	_flash_total = maxf(seconds, 0.001)
	_flash_left = _flash_total
	material = _material
	_update_flash()


## 0 to 1: how strong the flash is now.
func flash_amount() -> float:
	return _flash_left / _flash_total if _flash_left > 0.0 else 0.0


func _update_flash() -> void:
	if _material == null:
		return
	_material.set_shader_parameter(&"flash", flash_amount())
	if _flash_left <= 0.0:
		material = null


# --- queries -------------------------------------------------------------------------


func bone_node(bone: StringName) -> Node2D:
	return _bones[data.bone_index[bone]] if data != null and data.has_bone(bone) else null


func part_sprite(part: StringName) -> Sprite2D:
	return _part_sprites.get(part)


func slot_sprite(slot: StringName) -> Sprite2D:
	return _slot_sprites.get(slot)


## A bone's transform relative to this node (rig scale and flip included).
func bone_transform(bone: StringName) -> Transform2D:
	return _body.transform * _world[data.bone_index[bone]]


## Where a pixel of a part's (or slot's) PNG lands, relative to this node.
func part_point(piece_id: StringName, pixel: Vector2) -> Vector2:
	var sprite: Sprite2D = _part_sprites.get(piece_id, _slot_sprites.get(piece_id))
	return _body.transform * (sprite.transform * (pixel + sprite.offset))


## The file each sprite shows, back to front, relative to the rig folder when inside it.
func draw_files() -> PackedStringArray:
	var out := PackedStringArray()
	for piece in data.draw_order:
		var path := piece.file if not piece.is_slot else String(piece.frames[_shown[piece.id]])
		out.append(path.trim_prefix(data.dir + "/"))
	return out


## Draw order of sprites, back to front, as their node names.
func draw_names() -> PackedStringArray:
	var out := PackedStringArray()
	for child in _body.get_children():
		if child is Sprite2D:
			out.append(child.name)
	return out


# --- applying the pose ---------------------------------------------------------------


func _apply() -> void:
	if data == null:
		return
	var body_frame := frame()
	var face_frame := _local(_face, _face_abs) if _face != null else 0
	for i in data.bones.size():
		var bone := data.bones[i]
		var rest: Vector2 = (
			_bone_pos.get(bone.name, bone.pos) if not _bone_pos.is_empty() else bone.pos
		)
		var local := Transform2D(0.0, rest)
		var keyed_body := _anim != null and _anim.keys.has(bone.name)
		var keyed_face := _face != null and _face.keys.has(bone.name)
		if keyed_body or keyed_face:
			var rot := 0.0
			var off := Vector2.ZERO
			var sc := Vector2.ONE
			if keyed_body:
				var k := _sample(_anim, bone.name, body_frame)
				rot = k[0]
				off = k[1]
				sc = k[2]
			if keyed_face:
				var fk := _sample(_face, bone.name, face_frame)
				rot += float(fk[0])
				off += fk[1] as Vector2
				sc *= fk[2] as Vector2
			local = Transform2D(deg_to_rad(rot), sc, 0.0, rest + off)
		# Setting a node transform notifies the renderer; skip bones that did not move.
		if _bones[i].transform != local:
			_bones[i].transform = local
		_world[i] = local if bone.parent_index < 0 else _world[bone.parent_index] * local
	for j in _sprite_list.size():
		var t := _world[_sprite_bones[j]]
		if _sprite_list[j].transform != t:
			_sprite_list[j].transform = t
	var lip := _lip_frame()
	for slot: StringName in _slot_sprites:
		var f: StringName = _base_frames.get(
			slot, (data.slots[slot] as HllRigData.Piece).default_frame
		)
		var keyed := _swap_at(_anim, slot, body_frame)
		if keyed != &"":
			f = keyed
		var faced := _swap_at(_face, slot, face_frame)
		if faced != &"":
			f = faced
		if slot == &"mouth" and lip != &"":
			f = lip
		var sprite: Sprite2D = _slot_sprites[slot]
		if _shown[slot] != f:
			_shown[slot] = f
			sprite.texture = HllRigLibrary.texture((data.slots[slot] as HllRigData.Piece).frames[f])
		var on := not _hidden_slots.has(slot)
		if sprite.visible != on:
			sprite.visible = on


## [rotation_degrees, offset, scale] of a bone at an anim frame. A bone with no keys is
## at rest. Before its first key a bone holds the first key.
static func _sample(anim: HllRigData.Anim, bone: StringName, at: int) -> Array:
	if anim == null or not anim.keys.has(bone):
		return [0.0, Vector2.ZERO, Vector2.ONE]
	var keys: Array = anim.keys[bone]
	var i := 0
	for j in keys.size():
		if (keys[j] as HllRigData.KeyFrame).frame <= at:
			i = j
		else:
			break
	var a: HllRigData.KeyFrame = keys[i]
	if not anim.eased or a.frame > at:
		return [a.rotation, a.offset, a.scale]
	var b: HllRigData.KeyFrame = null
	var b_frame := 0
	if i + 1 < keys.size():
		b = keys[i + 1]
		b_frame = b.frame
	elif anim.loop and keys.size() > 1:
		b = keys[0]
		b_frame = b.frame + anim.length
	if b == null or b_frame <= a.frame:
		return [a.rotation, a.offset, a.scale]
	var t := smoothstep(0.0, 1.0, float(at - a.frame) / float(b_frame - a.frame))
	return [lerpf(a.rotation, b.rotation, t), a.offset.lerp(b.offset, t), a.scale.lerp(b.scale, t)]


static func _swap_at(anim: HllRigData.Anim, slot: StringName, at: int) -> StringName:
	if anim == null or not anim.swaps.has(slot):
		return &""
	var out := &""
	for e: Array in anim.swaps[slot]:
		if int(e[0]) <= at:
			out = e[1]
		else:
			break
	return out
