class_name HllMove
extends Resource
## One battle move. The chart is data: notes are {"beat": float, "lane": int 0..3}.

enum Kind { ATTACK, HEAL, BUFF, DEBUFF }
enum Target { ENEMY, ALLY, SELF }

@export var id: StringName = &""
@export var display_name: String = ""
@export var kind: Kind = Kind.ATTACK
@export var power: int = 0
@export var status_id: StringName = &""
@export_range(0.0, 1.0) var status_chance: float = 0.0
@export var target: Target = Target.ENEMY
@export var chart: Array = []
@export var length_beats: float = 8.0
@export_multiline var flavor: String = ""


func kind_label() -> String:
	return ["ATTACK", "HEAL", "BUFF", "DEBUFF"][kind]
