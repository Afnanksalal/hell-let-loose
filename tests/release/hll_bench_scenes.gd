class_name HllBenchScenes
extends RefCounted
## Frame-time and memory measurement of the real scenes. Each scene is built the way the
## game builds it, run for a warm-up, then measured frame by frame. The runner is started
## with `--fixed-fps 60`, so every frame simulates 1/60 s and the measured time is what
## the engine spent on it, not how long the process waited.

const WARMUP_FRAMES: int = 30
const MEASURED_FRAMES: int = 240
const MB: float = 1048576.0
const MAIN: PackedScene = preload("res://game/scenes/main.tscn")
const BATTLE: PackedScene = preload("res://game/scenes/battle/battle.tscn")
const LOBBY: PackedScene = preload("res://game/scenes/lobby/lobby.tscn")

## name -> Callable(parent: Node) -> Node. Every scene is something a player sees.
var scene_names: Array[String] = ["title", "lobby", "day_house", "night_battle"]

var _tree: SceneTree


func _init(tree: SceneTree) -> void:
	_tree = tree


## Measures every scene and returns {name: {frames, frame_ms, static_mb, video_mb, objects,
## nodes}}. `frames` is the number of measured frames per scene.
func run(parent: Node, frames: int = MEASURED_FRAMES, warmup: int = WARMUP_FRAMES) -> Dictionary:
	var out: Dictionary = {}
	for name in scene_names:
		var node := _build(name, parent)
		out[name] = await _measure(node, frames, warmup)
		node.queue_free()
		await _tree.process_frame
		await _tree.process_frame
	return out


func _build(name: String, parent: Node) -> Node:
	var node: Node
	match name:
		"title":
			node = MAIN.instantiate()
			parent.add_child(node)
		"lobby":
			node = LOBBY.instantiate()
			parent.add_child(node)
		"day_house":
			var game: HllGame = MAIN.instantiate()
			game.instant = true
			parent.add_child(game)
			game.start_solo(false, 42)
			node = game
		"night_battle":
			var battle: HllBattle = BATTLE.instantiate()
			parent.add_child(battle)
			battle.start(CampaignState.new(), HllBattle.DEMO_PARTY, &"sock_monster", {})
			node = battle
	return node


func _measure(node: Node, frames: int, warmup: int) -> Dictionary:
	for i in warmup:
		await _tree.process_frame
	var samples: Array[float] = []
	var static_peak := 0.0
	var video_peak := 0.0
	var last := Time.get_ticks_usec()
	for i in frames:
		await _tree.process_frame
		var now := Time.get_ticks_usec()
		samples.append((now - last) / 1000.0)
		last = now
		static_peak = maxf(static_peak, Performance.get_monitor(Performance.MEMORY_STATIC) / MB)
		video_peak = maxf(
			video_peak, Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / MB
		)
	return {
		"frames": frames,
		"frame_ms": HllBenchReport.summarize(samples),
		"static_mb": static_peak,
		"video_mb": video_peak,
		"objects": int(Performance.get_monitor(Performance.OBJECT_COUNT)),
		"nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
		"scene_nodes": _count(node),
	}


func _count(node: Node) -> int:
	var total := 1
	for child in node.get_children():
		total += _count(child)
	return total
