class_name HllCharacterView
extends Node2D
## Draws a look. It asks the composer for a plan, then draws it one of two ways:
##
## - **Rig** (the production method, D200): when the age stage has a base rig
##   (`assets/characters/base_<age>/rig.json`, see HllRigLibrary), an HllRig child draws
##   it. The look picks swap frames (identity part id = frame id in the slot named after
##   the part's slot), colours tint the rig's tint roles, the face part plays the face
##   anim of the same id, and poses map to rig anims (POSE_ANIMS).
## - **Legacy groups** (fallback until every age has a rig): one sprite per plan layer,
##   moved in two groups, torso and head, by an HllPose.
##
## The node origin is the centre of the 256 px art canvas in both modes; a rig's root
## bone (the feet) stands on the canvas feet line (HllRigLibrary.CANVAS_FEET_Y). Art
## that cannot be loaded is replaced by a plain placeholder block, so a missing file costs
## the picture and not the game. Time comes from `advance`, which tests call with fixed
## steps; `auto_advance` lets `_process` do it in the running game.

const CANVAS: float = 256.0
## Identity pose -> rig anim. A pose not listed plays the rig anim of the same id.
const POSE_ANIMS: Dictionary = {
	&"idle": &"idle", &"move": &"walk", &"interact": &"interact", &"attack": &"attack"
}

## Where new views look for rigs. Tests of the layered fallback point it at a folder with none.
static var default_rig_root: String = HllRigLibrary.CHAR_DIR

## On-screen size of the art canvas as a multiple of 1.0.
var art_scale: float = 1.0
var auto_advance: bool = true
var composer: HllComposer
## What the last `show_look` built. Null before the first call.
var built: HllComposer.Built = null
var pose_id: StringName = HllPose.IDLE
var elapsed: float = 0.0
## The age stage whose base rig draws the look (HllRigLibrary.AGES).
var age: StringName = &"baby"
## Where rigs and identity swap sets are found (tests point these at fixtures).
var rig_root: String = default_rig_root
var parts_root: String = HllRigLibrary.PARTS_DIR

var _sprites: Array[Sprite2D] = []
var _plan: HllCharacterPlan = HllCharacterPlan.new()
var _poses: Dictionary = {}
var _rig: HllRig = null


func _init(p_composer: HllComposer = null) -> void:
	composer = p_composer if p_composer != null else HllComposer.new()


func _process(delta: float) -> void:
	if auto_advance:
		advance(delta)


## Builds the look (repairing it when it does not fit) and draws it.
func show_look(look: HllLook) -> HllComposer.Built:
	built = composer.build_safe(look)
	_plan = built.plan
	var data := HllRigLibrary.base_rig(age, rig_root, parts_root)
	if data != null:
		_clear_sprites()
		_use_rig(data)
		_dress_rig(_plan.look)
		_play_pose()
	else:
		_drop_rig()
		_rebuild()
		apply_pose()
	return built


func plan() -> HllCharacterPlan:
	return _plan


## Whether a rig draws the look (else the legacy layers do).
func uses_rig() -> bool:
	return _rig != null


## The rig drawing the look, or null in legacy mode.
func rig() -> HllRig:
	return _rig


## The sprite of plan layer `index` (legacy mode only).
func sprite_at(index: int) -> Sprite2D:
	return _sprites[index] if index >= 0 and index < _sprites.size() else null


func layer_count() -> int:
	return _sprites.size()


## Starts a pose from its beginning. An unknown pose leaves the current one.
## Returns whether the pose exists.
func set_pose(id: StringName) -> bool:
	if _rig != null:
		if not _rig.has_anim(anim_for(id)):
			return false
		pose_id = id
		elapsed = 0.0
		_play_pose()
		return true
	if _pose(id) == null:
		return false
	pose_id = id
	elapsed = 0.0
	apply_pose()
	return true


## The rig anim a pose plays.
static func anim_for(id: StringName) -> StringName:
	return POSE_ANIMS.get(id, id)


## Moves the pose forward by `delta` seconds and applies it.
func advance(delta: float) -> void:
	elapsed += maxf(delta, 0.0)
	if _rig != null:
		_rig.advance(delta)
		return
	apply_pose()


## Places every layer for the current pose and time (legacy mode).
func apply_pose() -> void:
	if _rig != null:
		return
	var pose := _pose(pose_id)
	var groups: Dictionary = pose.sample(elapsed) if pose != null else HllPose.new().sample(0.0)
	for i in _sprites.size():
		var layer := _plan.layers[i]
		var group: Dictionary = groups.get(String(layer.group), groups["torso"])
		var sprite := _sprites[i]
		sprite.position = (layer.position + (group["offset"] as Vector2)) * art_scale
		sprite.rotation_degrees = float(group["rotation"])
		sprite.scale = layer.scale * (group["scale"] as Vector2) / HllHouseArt.RES
		sprite.modulate = layer.tint


## Resizes the character. Legacy layers are re-rasterised for the new size.
func set_art_scale(value: float) -> void:
	art_scale = value
	if _rig != null:
		_place_rig()
		return
	_rebuild()
	apply_pose()


func _pose(id: StringName) -> HllPose:
	if not _poses.has(id):
		_poses[id] = composer.registry.get_resource(HllIdentityCatalog.KIND_POSE, id)
	return _poses[id] as HllPose


# --- rig mode ------------------------------------------------------------------------


func _use_rig(data: HllRigData) -> void:
	if _rig == null:
		_rig = HllRig.new()
		_rig.name = "Rig"
		_rig.auto_advance = false
		add_child(_rig)
	if _rig.data != data:
		_rig.setup(data)
	_place_rig()


func _place_rig() -> void:
	_rig.position = Vector2(0.0, HllRigLibrary.CANVAS_FEET_Y * art_scale)
	_rig.scale = Vector2.ONE * art_scale


func _drop_rig() -> void:
	if _rig != null:
		remove_child(_rig)
		_rig.queue_free()
		_rig = null


func _play_pose() -> void:
	var anim := anim_for(pose_id)
	if not _rig.play(anim, true):
		_rig.play(&"idle", true)


## The identity slot a rig swap slot belongs to: the slot named by its prefix
## (`outfit`, `outfit_torso`, `hair_back` ...), or "" for rig-only slots (eyes, smears).
static func identity_slot(rig_slot: StringName) -> StringName:
	var text := String(rig_slot)
	for slot in HllPart.SLOTS:
		if text == String(slot) or text.begins_with(String(slot) + "_"):
			return slot
	return &""


func _dress_rig(look: HllLook) -> void:
	for role in HllLookColors.ROLES:
		_rig.set_role_tint(role, HllLookColors.tint_color(role, look.colors))
	for slot: StringName in _rig.data.slots:
		var owner := identity_slot(slot)
		if owner == &"":
			continue
		var piece: HllRigData.Piece = _rig.data.slots[slot]
		var part := look.part_id(owner)
		if part != &"" and piece.frames.has(part):
			_rig.set_swap(slot, part)
			_rig.set_slot_visible(slot, true)
		elif part == &"" and piece.frames.has(&"none"):
			_rig.set_swap(slot, &"none")
			_rig.set_slot_visible(slot, true)
		elif part == &"":
			_rig.set_slot_visible(slot, false)
		else:
			# The part has no drawing for this age yet: the rig's own frame stands in.
			_rig.set_swap(slot, piece.default_frame)
			_rig.set_slot_visible(slot, true)
	var face := look.part_id(HllPart.SLOT_FACE)
	_rig.play_face(face if _rig.has_anim(face) else &"")


# --- legacy mode ---------------------------------------------------------------------


func _clear_sprites() -> void:
	for sprite in _sprites:
		remove_child(sprite)
		sprite.queue_free()
	_sprites.clear()


func _rebuild() -> void:
	_clear_sprites()
	for layer in _plan.layers:
		var sprite := Sprite2D.new()
		sprite.texture = texture_for(layer.art, art_scale)
		add_child(sprite)
		_sprites.append(sprite)


## The texture of an art id, or a placeholder block when the file is missing.
static func texture_for(art: StringName, scale_factor: float) -> Texture2D:
	var path := HllIdentityCatalog.art_path(art)
	if ResourceLoader.exists(path):
		return HllHouseArt.texture(path, scale_factor)
	return _placeholder(scale_factor)


static func _placeholder(scale_factor: float) -> Texture2D:
	var side := maxi(int(CANVAS * scale_factor * HllHouseArt.RES), 8)
	var image := Image.create(side, side, false, Image.FORMAT_RGBA8)
	var inner := Rect2i(side / 4, side / 4, side / 2, side / 2)
	image.fill_rect(inner, Color(0.6, 0.6, 0.65, 0.8))
	return ImageTexture.create_from_image(image)
