class_name HllCharacterView
extends Node2D
## Draws a look. It asks the composer for a plan, makes one sprite per layer and moves
## the torso and head groups with a pose. The node origin is the centre of the 256 px art
## canvas, like HllBabySprite.
##
## Art that cannot be loaded is replaced by a plain placeholder block, so a missing file
## costs the picture and not the game. Time comes from `advance`, which tests call with
## fixed steps; `auto_advance` lets `_process` do it in the running game.

const CANVAS: float = 256.0

## On-screen size of the art canvas as a multiple of 1.0.
var art_scale: float = 1.0
var auto_advance: bool = true
var composer: HllComposer
## What the last `show_look` built. Null before the first call.
var built: HllComposer.Built = null
var pose_id: StringName = HllPose.IDLE
var elapsed: float = 0.0

var _sprites: Array[Sprite2D] = []
var _plan: HllCharacterPlan = HllCharacterPlan.new()
var _poses: Dictionary = {}


func _init(p_composer: HllComposer = null) -> void:
	composer = p_composer if p_composer != null else HllComposer.new()


func _process(delta: float) -> void:
	if auto_advance:
		advance(delta)


## Builds the look (repairing it when it does not fit) and draws it.
func show_look(look: HllLook) -> HllComposer.Built:
	built = composer.build_safe(look)
	_plan = built.plan
	_rebuild()
	apply_pose()
	return built


func plan() -> HllCharacterPlan:
	return _plan


## The sprite of plan layer `index`.
func sprite_at(index: int) -> Sprite2D:
	return _sprites[index] if index >= 0 and index < _sprites.size() else null


func layer_count() -> int:
	return _sprites.size()


## Starts a pose from its beginning. An unknown pose leaves the current one.
## Returns whether the pose exists.
func set_pose(id: StringName) -> bool:
	if _pose(id) == null:
		return false
	pose_id = id
	elapsed = 0.0
	apply_pose()
	return true


## Moves the pose forward by `delta` seconds and applies it.
func advance(delta: float) -> void:
	elapsed += maxf(delta, 0.0)
	apply_pose()


## Places every layer for the current pose and time.
func apply_pose() -> void:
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


## Re-rasterises every layer for a new on-screen size.
func set_art_scale(value: float) -> void:
	art_scale = value
	_rebuild()
	apply_pose()


func _pose(id: StringName) -> HllPose:
	if not _poses.has(id):
		_poses[id] = composer.registry.get_resource(HllIdentityCatalog.KIND_POSE, id)
	return _poses[id] as HllPose


func _rebuild() -> void:
	for sprite in _sprites:
		remove_child(sprite)
		sprite.queue_free()
	_sprites.clear()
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
