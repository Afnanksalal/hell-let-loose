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
const COMBO_IDS: Array[StringName] = [&"wail_and_bomb", &"wet_chomp", &"snuggle_pile"]
const COMBO_DIR := "res://game/data/moves/combos/"

## A move chart shorter than this many notes is topped up from the track chart.
const MIN_NOTES := 8
const BEATMAP_PATH := "res://assets/audio/beatmap_battle_01.json"
const PAD_SPAN_BEATS := 16.0


## The chart to play for a move. Short move charts get extra notes from the
## easy chart of the battle track, so the filler follows the music. The result
## depends only on the move and the turn id, so every peer builds the same chart.
static func chart_for(for_move: HllMove, turn_id: int) -> Array:
	if for_move.chart.size() >= MIN_NOTES:
		return for_move.chart
	var beatmap := HllBeatmap.load_from(BEATMAP_PATH)
	if beatmap == null:
		return for_move.chart
	var easy: Array = beatmap.get_chart(&"easy")
	var segments: int = maxi(1, int(beatmap.length_beats / PAD_SPAN_BEATS))
	var out: Array = for_move.chart.duplicate()
	for k in segments:
		var start: float = float(posmod(turn_id + k, segments)) * PAD_SPAN_BEATS
		for note: Dictionary in easy:
			var beat: float = float(note["beat"])
			if beat < start or beat >= start + PAD_SPAN_BEATS or out.size() >= MIN_NOTES:
				continue
			out.append({"beat": for_move.length_beats + beat - start, "lane": int(note["lane"])})
		if out.size() >= MIN_NOTES:
			break
	return out


static func move(id: StringName) -> HllMove:
	return load(MOVE_DIR + "%s.tres" % id) as HllMove


static func enemy(id: StringName) -> HllEnemy:
	return load(ENEMY_DIR + "%s.tres" % id) as HllEnemy


## Every baby move and every enemy move, keyed by id.
static func all_moves() -> Dictionary:
	var moves := {}
	for id in BABY_MOVE_IDS:
		moves[id] = move(id)
	for enemy_id in ENEMY_IDS:
		for enemy_move: HllMove in enemy(enemy_id).moves:
			moves[enemy_move.id] = enemy_move
	return moves


static func combos() -> Array[HllCombo]:
	var out: Array[HllCombo] = []
	for id in COMBO_IDS:
		out.append(load(COMBO_DIR + "%s.tres" % id) as HllCombo)
	return out


static func statuses() -> Dictionary:
	var defs := {}
	for id in STATUS_IDS:
		defs[id] = load(STATUS_DIR + "%s.tres" % id)
	return defs
