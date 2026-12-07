class_name HllBattleFront
extends RefCounted
## The game's side of the battle wiring (D200 to D205). It holds the save's battle sections
## (`HllBattleSections`: fight patterns played, boss history, body states), picks each night's
## foe with the enemy generator, turns rooms into discoveries and counts story and battle scenes
## as daily activities. The game calls it at fixed points; the authority runs it, a client only
## holds the replicated copy.

var arena: HllBattleSections = HllBattleSections.new()
## The campaign's shared unlock list and novelty history (the world's and the variety's, D231),
## set by the game before `begin`: rooms are discovered in it and the foe is chosen from it.
var unlocks: HllUnlocks = HllUnlocks.new()
var novelty: HllNovelty = HllNovelty.new()
## The household of the game (the authority's engine is `home.host.engine`).
var home: HllHomeFront

## Host: the sections of a checkpoint the lobby is hosting, until the game begins.
var _resumed: Dictionary = {}
## Authority: the foe chosen for the battle that is starting.
var _plan: HllFoeDesk.Plan = null


## Declares the replicated `arena` domain on this peer and follows `home`'s rooms. Returns "" or
## the problem. Only the host's domain is published; a client accepts what fits.
func attach(net: HllNet, p_home: HllHomeFront) -> String:
	home = p_home
	home.room_entered.connect(_on_baby_entered)
	return HllBattleSections.declare(net, state)


## Host: a checkpoint is being resumed; its sections carry on in the new game.
func resume_from(checkpoint: Dictionary) -> void:
	_resumed = HllCheckpoint.arena_of(checkpoint)


## Starts the sections of a game: a loaded save's, a resumed checkpoint's or new ones. Returns
## them, so the household can take its body states from them.
func begin(saved: Dictionary = {}) -> HllBattleSections:
	if saved.has("arena"):
		arena = saved["arena"]
	else:
		arena = (
			HllBattleSections.from_state(_resumed)
			if not _resumed.is_empty()
			else (HllBattleSections.new())
		)
	_resumed = {}
	_plan = null
	return arena


## Authority: tonight's foe. Returns the enemy id every peer is told: the chosen boss's, or
## `fallback` (the story's `night_enemy`) when no boss can be made.
func choose_foe(campaign: CampaignState, fallback: StringName) -> StringName:
	_plan = HllFoeDesk.choose(arena, novelty, unlocks, campaign.rng_seed, campaign.day_index)
	return _plan.enemy_id() if _plan != null else fallback


## The battle's options from the wiring: the sections and the foe chosen for it (once).
func battle_options() -> Dictionary:
	var out := {"arena": arena, "foe_plan": _plan}
	_plan = null
	return out


## A baby walked into a room: the room is discovered (HllUnlockCatalog.room_unlock), which can
## open a boss or an item.
## A method, not a lambda: a lambda would hold this front and home would keep it alive.
func _on_baby_entered(_baby: StringName, room: StringName) -> void:
	on_room_entered(room)


func on_room_entered(room: StringName) -> void:
	unlocks.grant(HllUnlockCatalog.room_unlock(room), HllUnlockCatalog.ROOM_CAUSE)


## The battle accepted a move: a move that is a scene (a burp, a gnaw) counts as an activity.
func note_move(actor: StringName, move_id: StringName) -> void:
	var engine := _engine()
	if engine != null:
		engine.note_scene(actor, StringName(HllSceneActivities.MOVE + String(move_id)))


## A storylet was settled: a story that is a scene (a bath, a tea party) counts for every baby.
func note_story(babies: Array[StringName], story_id: StringName) -> void:
	var engine := _engine()
	if engine == null:
		return
	for baby in babies:
		engine.note_scene(baby, StringName(HllSceneActivities.STORY + String(story_id)))


## The sections with the household's live body states, as plain data (the replicated domain).
func state() -> Dictionary:
	arena.capture_effects(_engine())
	return arena.state()


## Writes the sections, with the live body states, into a campaign save payload. Returns it.
func put_in(payload: Dictionary) -> Dictionary:
	arena.capture_effects(_engine())
	arena.put_in(payload)
	return payload


func _engine() -> HllHouseholdEngine:
	return home.host.engine if home != null and home.host != null else null
