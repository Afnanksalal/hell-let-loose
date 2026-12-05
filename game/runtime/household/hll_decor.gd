class_name HllDecor
extends Node2D
## A floor prop drawn from house art. `position` is where it touches the floor,
## so the y-sorted actors layer puts the babies in front of or behind it.

var art: StringName = &""
var art_scale: float = 1.0
var flip: bool = false
## Swaps in the `_night` art variant when the prop has one.
var night: bool = false:
	set(value):
		night = value
		queue_redraw()


func setup(p_art: StringName, p_scale: float = 1.0, p_flip: bool = false) -> HllDecor:
	art = p_art
	art_scale = p_scale
	flip = p_flip
	return self


func _draw() -> void:
	HllHouseArt.draw_prop(self, HllHouseArt.variant(art, night), Vector2.ZERO, art_scale, flip)
