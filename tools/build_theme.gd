extends SceneTree
## Saves HllThemeBuilder.build() to game/ui/theme/hll_theme.tres.
## godot --headless --path . --script tools/build_theme.gd


func _init() -> void:
	var err := ResourceSaver.save(HllThemeBuilder.build(), "res://game/ui/theme/hll_theme.tres")
	print("theme saved: ", error_string(err))
	quit(0 if err == OK else 1)
