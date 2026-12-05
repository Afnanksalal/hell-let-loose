class_name HllCharacterPlan
extends RefCounted
## What to draw for one look: an ordered list of layers with final positions and colours.
## The plan holds no nodes and no textures, so it is the same on every machine and tests
## compare it directly. HllCharacterView turns it into sprites.


## One layer to draw.
class Layer:
	extends RefCounted
	var part_id: StringName = &""
	var slot: StringName = &""
	var art: StringName = &""
	var z: int = 0
	## Position of the layer from the centre of the art canvas, in art pixels.
	var position: Vector2 = Vector2.ZERO
	var scale: Vector2 = Vector2.ONE
	var tint: Color = Color.WHITE
	var group: StringName = &"torso"


## Layers from the back to the front.
var layers: Array[Layer] = []
## The look that was drawn. After a repair this is the repaired look, not the one asked for.
var look: HllLook = HllLook.new()


func is_empty() -> bool:
	return layers.is_empty()


## Art ids from the back to the front, which is what two plans are compared by.
func art_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for layer in layers:
		out.append(layer.art)
	return out


## The layer of `part_id` with the given art, or null.
func layer_for(part_id: StringName, art: StringName = &"") -> Layer:
	for layer in layers:
		if layer.part_id == part_id and (art == &"" or layer.art == art):
			return layer
	return null
