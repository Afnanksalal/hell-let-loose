class_name HllPoseKey
extends Resource
## One keyframe of a pose: where the torso and head groups sit at a moment of the loop.
## Offsets are in art pixels and rotation in degrees, relative to the rest position.

## 0.0 to 1.0 of the pose duration. Keys of a pose rise strictly.
@export_range(0.0, 1.0) var time: float = 0.0
@export var torso_offset: Vector2 = Vector2.ZERO
@export var torso_rotation: float = 0.0
@export var torso_scale: Vector2 = Vector2.ONE
@export var head_offset: Vector2 = Vector2.ZERO
@export var head_rotation: float = 0.0
@export var head_scale: Vector2 = Vector2.ONE
