class_name HllDrawProxy
extends Node2D
## A child node that paints through a callable, so one script can draw on
## several z levels (vision cone under the actors, speech bubble over them).

var painter: Callable


func _draw() -> void:
	if painter.is_valid():
		painter.call(self)
