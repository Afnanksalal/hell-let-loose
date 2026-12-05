class_name HllBattleData
extends RefCounted
## Loads the authored battle Resources from game/data/moves/.

const MOVE_DIR := "res://game/data/moves/"
const STATUS_DIR := "res://game/data/moves/statuses/"
const ENEMY_DIR := "res://game/data/moves/enemies/"

const BABY_MOVE_IDS: Array[StringName] = [
	&"tantrum_wail",
	&"diaper_bomb",
	&"binky_blast",
	&"nap_shield",
	&"teething_chomp",
	&"rattle_rush",
	&"spit_up_splash",
	&"cuddle_heal",
]
const STATUS_IDS: Array[StringName] = [&"sticky", &"sleepy", &"hyped", &"spooked", &"cozy"]
const ENEMY_IDS: Array[StringName] = [&"sock_monster", &"haunted_mobile"]


static func move(id: StringName) -> HllMove:
	return load(MOVE_DIR + "%s.tres" % id) as HllMove


static func enemy(id: StringName) -> HllEnemy:
	return load(ENEMY_DIR + "%s.tres" % id) as HllEnemy


static func statuses() -> Dictionary:
	var defs := {}
	for id in STATUS_IDS:
		defs[id] = load(STATUS_DIR + "%s.tres" % id)
	return defs
