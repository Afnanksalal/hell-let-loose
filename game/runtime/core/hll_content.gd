class_name HllContent
extends RefCounted
## The authored content of the game as one HllRegistry: which kinds exist, where
## their files live, what they refer to and which of their texts are localized.

const KIND_MOVE: StringName = &"move"
const KIND_STATUS: StringName = &"status"
const KIND_ENEMY: StringName = &"enemy"
const KIND_STORYLET: StringName = &"storylet"

const MOVE_DIR: String = "res://game/data/moves"
const STATUS_DIR: String = "res://game/data/moves/statuses"
const ENEMY_DIR: String = "res://game/data/moves/enemies"
const STORY_DIR: String = "res://game/data/story"


## Reads every authored Resource. Call `validate` on the result before trusting it.
static func load_all() -> HllRegistry:
	var registry := declare()
	registry.scan_dir(KIND_MOVE, MOVE_DIR)
	registry.scan_dir(KIND_STATUS, STATUS_DIR)
	registry.scan_dir(KIND_ENEMY, ENEMY_DIR)
	registry.scan_dir(KIND_STORYLET, STORY_DIR)
	return registry


## An empty registry with the game's kinds declared.
static func declare() -> HllRegistry:
	var registry := HllRegistry.new()
	registry.declare(KIND_MOVE, &"HllMove", _move_refs, _move_texts)
	registry.declare(KIND_STATUS, &"HllStatus", Callable(), _status_texts)
	registry.declare(KIND_ENEMY, &"HllEnemy", _enemy_refs, _enemy_texts)
	registry.declare(KIND_STORYLET, &"HllStorylet", _storylet_refs, _storylet_texts)
	return registry


## The problems of the shipped content and of its base-language catalogue.
## Empty when everything is consistent.
static func check() -> Array[String]:
	var registry := load_all()
	var problems := registry.validate()
	var loaded := HllLocale.load_file(HllLocale.path_for(HllLocale.BASE_LANGUAGE))
	if not loaded.ok():
		problems.append("locale %s: %s" % [HllLocale.BASE_LANGUAGE, loaded.error])
		return problems
	problems.append_array(registry.check_locale(loaded.locale))
	return problems


## The base-language catalogue the content calls for, as JSON text.
static func base_catalogue_json(registry: HllRegistry) -> String:
	var locale := HllLocale.new()
	locale.set_strings(HllLocale.BASE_LANGUAGE, registry.source_texts())
	return locale.to_json()


static func _move_refs(resource: Resource) -> Array[Dictionary]:
	var move := resource as HllMove
	var out: Array[Dictionary] = []
	if move.status_id != &"":
		out.append({"kind": KIND_STATUS, "id": move.status_id, "field": "status_id"})
	return out


static func _move_texts(resource: Resource) -> Dictionary:
	var move := resource as HllMove
	return {"name": move.display_name, "flavor": move.flavor}


static func _status_texts(resource: Resource) -> Dictionary:
	var status := resource as HllStatus
	return {"name": status.display_name, "icon": status.icon_text, "flavor": status.flavor}


static func _enemy_refs(resource: Resource) -> Array[Dictionary]:
	var enemy := resource as HllEnemy
	var out: Array[Dictionary] = []
	for move in enemy.moves:
		out.append({"kind": KIND_MOVE, "id": move.id if move != null else &"", "field": "moves"})
	if enemy.weakness != &"":
		out.append({"kind": KIND_MOVE, "id": enemy.weakness, "field": "weakness"})
	return out


static func _enemy_texts(resource: Resource) -> Dictionary:
	var enemy := resource as HllEnemy
	return {"name": enemy.display_name, "flavor": enemy.flavor}


static func _storylet_refs(resource: Resource) -> Array[Dictionary]:
	var storylet := resource as HllStorylet
	var out: Array[Dictionary] = []
	for i in storylet.choices.size():
		var follow_up := StringName(storylet.choices[i].get("follow_up", ""))
		if follow_up != &"":
			out.append({"kind": KIND_STORYLET, "id": follow_up, "field": "choice %d" % i})
	return out


static func _storylet_texts(resource: Resource) -> Dictionary:
	var storylet := resource as HllStorylet
	var out: Dictionary = {"text": storylet.text}
	for i in storylet.choices.size():
		out["choice_%d_label" % i] = String(storylet.choices[i].get("label", ""))
	return out
