extends SceneTree
## Prints the natural on-screen height of every character rig at the rig's own scale
## (godot --headless --path . --script res://tools/qa/measure_rigs.gd). Used to build the
## per-character scale table (HllCharacterScale).


func _initialize() -> void:
	var ids: Array[StringName] = []
	var dir := DirAccess.open("res://assets/characters")
	for name in dir.get_directories():
		if FileAccess.file_exists("res://assets/characters/%s/rig.json" % name):
			ids.append(StringName(name))
	ids.sort()
	for id in ids:
		var actor := HllRigActor.create(id, 0.0)
		if actor == null:
			print("%s: no rig" % id)
			continue
		root.add_child(actor)
		actor.play_first([&"idle", &"battle_idle"])
		var box := actor.bounds()
		print("%s: h=%.0f w=%.0f top=%.0f" % [id, box.size.y, box.size.x, box.position.y])
		actor.queue_free()
	quit(0)
