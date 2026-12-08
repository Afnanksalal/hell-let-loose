class_name HllGameShell
extends Node
## What HllGame is built on: the pause menu and the cancel key. Solo stops the game while the
## menu is open; co-op cannot stop the other players, so it only shows the menu.

signal pause_changed(paused: bool)
## The player chose the title in the pause menu (the menu is already closed).
signal title_requested

var coop: bool = false
var in_game: bool = false
var pause_menu: HllPauseMenu

var _ui_root: Control


## The layer the game's cards and notes are drawn on.
func ui_root() -> Control:
	return _ui_root


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"cancel") and not event.is_echo() and in_game:
		get_viewport().set_input_as_handled()
		toggle_pause()


func toggle_pause() -> void:
	if pause_menu != null:
		close_pause()
	elif in_game:
		open_pause()


func open_pause() -> void:
	if pause_menu != null:
		return
	pause_menu = HllPauseMenu.new()
	pause_menu.coop = coop
	pause_menu.resumed.connect(close_pause)
	pause_menu.title_requested.connect(_on_pause_title)
	_ui_root.add_child(pause_menu)
	get_tree().paused = not coop
	Audio.play_sfx(&"ui_click")
	pause_changed.emit(true)


func close_pause() -> void:
	if pause_menu == null:
		return
	pause_menu.queue_free()
	pause_menu = null
	get_tree().paused = false
	pause_changed.emit(false)


func _on_pause_title() -> void:
	close_pause()
	title_requested.emit()
