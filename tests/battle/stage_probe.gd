extends Node2D
## Draws one stage through HllStageArt inside a real draw pass, and records what it returned.

var stage_id: StringName = &""
var time: float = 0.0
var drew: bool = false
var painted: bool = false


func _draw() -> void:
	drew = HllStageArt.draw(self, stage_id, Vector2(960, 540), time, 0.5)
	painted = true
