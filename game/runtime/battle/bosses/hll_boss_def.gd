class_name HllBossDef
extends Resource
## A boss: hand-designed (a .tres in game/data/bosses) or built from parts by
## HllEnemyGenerator. Phases run from fresh to desperate. `mechanic` names the one
## rule only this boss has, and `mechanic_text` explains it in a sentence the party can
## read. `weak_point_text` explains the cooperative opening.
##
## `barks` maps a trigger (open, exposed, hurt, downed, adapt, defeat, victory) to the
## lines it may say. `lines` holds extra named texts the mechanic needs, such as
## the label of a copied move. `statuses` are the conditions only this boss uses; the
## status `exposed` is required, the engine applies it when the weak point opens.
##
## `unlock_id` gates the boss behind a discovery. An empty id means it is always open.

const EXPOSED_STATUS: StringName = &"exposed"

@export var id: StringName = &""
@export var display_name: String = ""
@export var look: StringName = &""
@export var tier: int = 1
@export var base_hp: int = 200
@export var unlock_id: StringName = &""
@export var mechanic: StringName = &""
@export var mechanic_name: String = ""
@export_multiline var mechanic_text: String = ""
@export_multiline var weak_point_text: String = ""
@export_multiline var flavor: String = ""
@export var phases: Array[HllBossPhase] = []
@export var statuses: Array[HllStatus] = []
@export var barks: Dictionary = {}
@export var lines: Dictionary = {}
@export var params: Dictionary = {}
@export var tags: Array[StringName] = []


func phase_count() -> int:
	return phases.size()


## Every engine move the boss uses in any phase, once, in phase order.
func all_moves() -> Array[HllMove]:
	var out: Array[HllMove] = []
	var seen: Dictionary = {}
	for phase in phases:
		for boss_move in phase.moves:
			if boss_move.move != null and not seen.has(boss_move.move.id):
				seen[boss_move.move.id] = true
				out.append(boss_move.move)
	return out


func status_by_id(status_id: StringName) -> HllStatus:
	for status in statuses:
		if status.id == status_id:
			return status
	return null
