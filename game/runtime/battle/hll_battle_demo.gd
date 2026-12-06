class_name HllBattleDemo
extends RefCounted
## The standalone demo of the battle scene: battle.tscn run on its own fights the sock
## monster with two babies, and Space fights again. Tests and benchmarks use the same party.

const PARTY: Array[Dictionary] = [
	{
		"id": &"ana",
		"name": "Ana",
		"max_hp": 70,
		"onesie": 0,
		"skin": 1,
		"moves": [&"tantrum_wail", &"diaper_bomb", &"binky_blast", &"nap_shield"],
	},
	{
		"id": &"bo",
		"name": "Bo",
		"max_hp": 64,
		"onesie": 1,
		"skin": 2,
		"moves": [&"teething_chomp", &"rattle_rush", &"spit_up_splash", &"cuddle_heal"],
	},
]


## Starts the demo fight on `battle`, which nobody else started.
static func start(battle: HllBattle) -> void:
	var demo := CampaignState.new()
	demo.set_q(&"mem_nap_shield", 0.1)  # shows a forgotten card
	battle.finished.connect(func(_won: bool) -> void: _replay(battle))
	battle.start(demo, PARTY, &"sock_monster")


static func _replay(battle: HllBattle) -> void:
	battle.caption("Press Space to fight again")
	while not Input.is_action_just_pressed(&"confirm"):
		await battle.get_tree().process_frame
	battle.get_tree().reload_current_scene()
