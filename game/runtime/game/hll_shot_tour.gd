class_name HllShotTour
extends Node
## Developer tool. Run the game in a real window with
##   godot --path . -- --shots=<folder>
## and it plays one solo day by itself, saving a PNG at each key moment, then quits.

const TIMEOUT_SEC := 90.0

var _game: HllGame
var _dir: String = ""


func run(game: HllGame, dir: String) -> void:
	_game = game
	_dir = dir
	DirAccess.make_dir_recursive_absolute(dir)
	await _sleep(1.4)
	await _shot("01_title")
	_game.start_solo(false, 20260605)
	await _until(func() -> bool: return _game.current_story != null)
	_game.bubble.finish_typing()
	await _sleep(0.9)
	await _shot("02_day_story_bubble")
	_game.choose(0)
	await _until(func() -> bool: return _game.household != null and _game.current_story == null)
	await _sleep(0.8)
	await _day_scene()
	await _bedtime_scene()
	await _night_scene()
	await _morning_scene()
	get_tree().quit()


func _day_scene() -> void:
	var house := _game.household
	house.baby.position = Vector2(470, 235)
	house.camera.reset_smoothing()
	house.baby.mischief_left = 3.0
	await _sleep(0.5)
	Input.action_press(&"interact")
	await _sleep(0.1)
	Input.action_release(&"interact")
	await _sleep(0.5)
	await _shot("03_day")
	house.time_left = 0.05


func _bedtime_scene() -> void:
	await _until(
		func() -> bool: return _game.phase == Phase.Id.BEDTIME and _game.current_story != null
	)
	_game.bubble.finish_typing()
	await _sleep(0.9)
	await _shot("04_bedtime_story_bubble")
	_game.choose(0)
	await _until(func() -> bool: return _game.current_story == null)
	await _until(func() -> bool: return _game.household.baby.input_enabled)
	_place(Vector2(700, 300))
	await _sleep(0.6)
	await _shot("05_bedtime")
	_place(Vector2(2850, 330))


func _night_scene() -> void:
	await _until(
		func() -> bool: return _game.phase == Phase.Id.NIGHT and _game.current_story != null
	)
	_game.bubble.finish_typing()
	await _sleep(0.9)
	await _shot("06_night_story_bubble")
	_game.choose(0)
	await _until(func() -> bool: return _game.battle != null)
	var menu := _game.battle.get_node("Menu") as HllMoveMenu
	await _until(func() -> bool: return menu.is_open)
	await _sleep(0.7)
	await _shot("07_battle_move_menu")
	menu.close()
	menu.picked.emit(menu.entries[0])
	await _sleep(3.6)
	await _shot("08_battle_lanes")
	var enemy_id: StringName = _game.battle.enemy.id
	_game.battle.engine.fighter(enemy_id).hp = 0


func _morning_scene() -> void:
	await _until(
		func() -> bool: return _game.phase == Phase.Id.MORNING and _game.current_story != null
	)
	_game.bubble.finish_typing()
	await _sleep(0.9)
	await _shot("09_morning_story_bubble")
	while _game.current_story != null:
		_game.choose(0)
		await _sleep(0.6)
		if _game.current_story != null:
			_game.bubble.finish_typing()
	await _sleep(0.6)
	_place(_game.household.position_of(&"crib"))
	_game.household.interact_with(&"crib")
	await _until(func() -> bool: return _game.results != null)
	await _sleep(1.2)
	await _shot("10_morning_results")


## Moves the baby on screen and in the household at once. The household refuses a baby that
## moves faster than it can walk, so the tour puts it there the way the host would.
func _place(pos: Vector2) -> void:
	_game.household.baby.position = pos
	_game.household.camera.reset_smoothing()
	_game.home.host.place(_game.home.actor, pos)


func _sleep(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(condition: Callable) -> void:
	var waited := 0.0
	while not condition.call() and waited < TIMEOUT_SEC:
		await get_tree().process_frame
		waited += get_process_delta_time()
	if waited >= TIMEOUT_SEC:
		push_warning("HllShotTour: timed out waiting")


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path := _dir.path_join(shot_name + ".png")
	image.save_png(path)
	print("shot ", path)
