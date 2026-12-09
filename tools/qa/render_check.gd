extends SceneTree
## Render-check harness: loads the real house and battle scenes in a real (non headless)
## window, waits a few frames and saves viewport screenshots for a human to look at.
##
##   godot --path . --script res://tools/qa/render_check.gd -- --out D:/hll-genai/qa/run1
##   options: --only rooms|stages|cast|battle   --night-only  --day-only
##
## It never runs headless: a dummy renderer draws nothing. See docs/art/animation-and-import.md
## and tools/qa/run_render_check.ps1 (the same command with a hard timeout).

const ROOMS: Array[StringName] = [
	&"nursery", &"hall", &"kitchen", &"closet", &"bathroom", &"bedroom"
]
const SHARED_STAGES: Array[StringName] = [&"sock_monster", &"haunted_mobile", &"closet_shadow"]
const BOSSES: Array[StringName] = [
	&"bathtime_kraken",
	&"broccoli_lich",
	&"dentist_phantom",
	&"dust_bunny_queen",
	&"lullaby_banshee",
	&"mirror_baby",
	&"mismatched_sock_monster",
	&"vacuum_wraith",
]
const MINION_COMBOS: Array[PackedStringArray] = [
	["body_sock", "trait_fuzzy", "ability_lint_lob", "weak_binky_blast", "quirk_grump"],
	["body_teddy", "trait_gooey", "ability_honk_of_doom", "weak_diaper_bomb", "quirk_hoarder"],
	["body_mop", "trait_moldy", "ability_static_shock", "weak_spit_up_splash", "quirk_flitter"],
]
const PARTIES: Array[Array] = [
	[&"baby", &"toddler", &"kid"],
	[&"teen", &"adult", &"baby"],
]
const SETTLE_FRAMES: int = 6

var _out: String = "user://qa"
var _only: String = ""
var _times: Array[bool] = [false, true]
var _shots: int = 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		match args[i]:
			"--out":
				i += 1
				_out = args[i]
			"--only":
				i += 1
				_only = args[i]
			"--day-only":
				_times = [false]
			"--night-only":
				_times = [true]
		i += 1
	DirAccess.make_dir_recursive_absolute(_out)
	root.size = Vector2i(1280, 720)
	_run.call_deferred()


func _run() -> void:
	if _only in ["", "rooms"]:
		await _rooms()
	if _only in ["", "cast"]:
		await _cast()
	if _only in ["", "stages"]:
		await _stages()
	if _only in ["", "battle"]:
		await _battle()
	print("render_check: %d screenshots in %s" % [_shots, _out])
	HllStageArt.release()
	HllHouseArt.release()
	quit(0)


func _frames(count: int = SETTLE_FRAMES) -> void:
	for _i in count:
		await process_frame


func _save(name: String) -> void:
	await _frames()
	var img: Image = root.get_viewport().get_texture().get_image()
	var path := "%s/%s.png" % [_out, name]
	img.save_png(path)
	_shots += 1
	print("shot ", path)


func _house() -> HllHousehold:
	var scene: PackedScene = load("res://game/scenes/house/house.tscn")
	var house: HllHousehold = scene.instantiate()
	house.auto_start = false
	root.add_child(house)
	await _frames(3)
	house.start_day()
	house.camera.position_smoothing_enabled = false
	return house


## One screenshot per room and per time of day, the camera on the room.
func _rooms() -> void:
	var house := await _house()
	for night in _times:
		if night:
			house.start_bedtime()
		else:
			house.start_day()
		house.camera.position_smoothing_enabled = false
		house.parent_npc.visible = false
		for room in ROOMS:
			var at := _room_center(room)
			house.baby.position = at
			house.camera.reset_smoothing()
			await _save("room_%s_%s" % [room, "night" if night else "day"])
	house.queue_free()
	await _frames(2)


func _room_center(room: StringName) -> Vector2:
	match room:
		&"nursery":
			return Vector2(480, 290)
		&"hall":
			return Vector2(1440, 280)
		&"kitchen":
			return Vector2(2400, 290)
		&"closet":
			return HllHouseLayout.CLOSET.get_center()
		&"bathroom":
			return HllHouseLayout.BATHROOM.get_center()
		&"bedroom":
			return HllHouseLayout.BEDROOM.get_center()
	return Vector2(480, 290)


## The whole cast standing side by side on one floor line in the kitchen and the hallway, at the
## sizes the game draws them.
func _cast() -> void:
	var house := await _house()
	house.parent_npc.position = Vector2(2200, 330)
	house.baby.position = Vector2(2290, 330)
	var neighbour_actor := HllRigActor.create(&"neighbour_gossip", HllNeighbour.HEIGHT)
	var extras: Array[Array] = [
		[&"neighbour_casserole", HllNeighbour.HEIGHT, 2390],
		[&"visitor_grandma", HllNeighbour.HEIGHT, 2470],
		[&"elder_soft", 100.0, 2550],
		[&"biscuit", HllInteractable.DOG_HEIGHT, 2630],
		[&"dad", HllParent.HEIGHT, 2100],
	]
	if neighbour_actor != null:
		neighbour_actor.position = Vector2(2330, 330)
		house.add_child(neighbour_actor)
	for row: Array in extras:
		var actor := HllRigActor.create(row[0], row[1])
		if actor != null:
			actor.position = Vector2(row[2], 330)
			actor.play_first([&"idle"])
			house.add_child(actor)
	house.baby.input_enabled = false
	house.camera.reset_smoothing()
	house.baby.position = Vector2(2290, 330)
	await _save("cast_kitchen_line")
	house.queue_free()
	await _frames(2)


## Every stage with nobody on it, to judge the set pieces and the floor line.
func _stages() -> void:
	var ids: Array[StringName] = []
	ids.append_array(SHARED_STAGES)
	ids.append_array(BOSSES)
	for id in ids:
		var stage := _stage_for(id, PARTIES[0], false)
		root.add_child(stage)
		await _save("stage_%s" % id)
		stage.queue_free()
		await _frames(2)


## Every boss with a party of every age, then minions of different bodies.
func _battle() -> void:
	for id in BOSSES:
		var stage := _stage_for(id, PARTIES[1], true)
		root.add_child(stage)
		await _save("battle_%s" % id)
		stage.queue_free()
		await _frames(2)
	for p in PARTIES.size():
		var stage := _stage_for(&"sock_monster", PARTIES[p], true)
		root.add_child(stage)
		await _save("party_ages_%d" % p)
		stage.queue_free()
		await _frames(2)
	for m in MINION_COMBOS.size():
		var stage := _stage_for(&"sock_monster", PARTIES[0], true, MINION_COMBOS[m])
		root.add_child(stage)
		await _save("minion_%d" % m)
		stage.queue_free()
		await _frames(2)


func _stage_for(
	id: StringName, ages: Array, with_party: bool, parts: PackedStringArray = PackedStringArray()
) -> HllBattleStage:
	var enemy: HllEnemy = HllBattleData.enemy(&"sock_monster").duplicate()
	if not parts.is_empty():
		enemy.id = &"gen_qa"
		enemy.parts = parts
	else:
		enemy.id = id
	var party: Array = HllBattleDemo.PARTY.duplicate(true)
	var third: Dictionary = (party[0] as Dictionary).duplicate(true)
	third["id"] = &"cy"
	party.append(third)
	var seats := HllBattleParty.participants(party, CampaignState.new(), null)
	var looks := {}
	for n in party.size():
		looks[party[n]["id"]] = {"age": ages[n % ages.size()], "onesie": n, "skin": n}
	var engine := HllBattleEngine.new()
	engine.setup(
		1, seats, enemy, HllBattleData.all_moves(), HllBattleData.statuses(), HllBattleData.combos()
	)
	var stage := HllBattleStage.new()
	stage.setup(
		HllBattleView.build(engine),
		enemy,
		HllBattleData.statuses(),
		looks if with_party else {}
	)
	return stage
