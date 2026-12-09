class_name HllContent
extends RefCounted
## The authored content of the game as one HllRegistry: which kinds exist, where
## their files live, what they refer to and which of their texts are localized.

const KIND_MOVE: StringName = &"move"
const KIND_STATUS: StringName = &"status"
const KIND_ENEMY: StringName = &"enemy"
const KIND_STORYLET: StringName = &"storylet"
const KIND_COMBO: StringName = &"combo"
const KIND_CLUE: StringName = &"clue"
const KIND_OBJECTIVE: StringName = &"objective"
const KIND_NARRATION: StringName = &"narration"
const KIND_LINE_PACK: StringName = &"linepack"

const MOVE_DIR: String = "res://game/data/moves"
const STATUS_DIR: String = "res://game/data/moves/statuses"
const ENEMY_DIR: String = "res://game/data/moves/enemies"
const STORY_DIR: String = "res://game/data/story"
const COMBO_DIR: String = "res://game/data/moves/combos"
const CLUE_DIR: String = "res://game/data/story/clues"
const OBJECTIVE_DIR: String = "res://game/data/story/objectives"
const NARRATION_DIR: String = "res://game/data/story/narration"
const LINES_DIR: String = "res://game/data/lines"

## Texts the game shows that no authored Resource holds: key -> source text. They
## are part of the base-language catalogue and checked with it. Intent labels take
## the move, target and enemy names as arguments, in this order.
const UI_TEXTS: Dictionary = {
	"battle.intent.attack": "%s on %s",
	"battle.intent.self": "%s on itself",
	"battle.intent.surge": "%s: hits everyone. A team combo staggers it.",
	"battle.intent.staggered": "%s is staggered",
	"battle.boss.phase": "%s: %s",
	"battle.boss.weak_open": "%s  [WEAK SPOT OPEN]",
	"settings.subtitle_size": "Subtitle size",
	"settings.size_value": "%d%%",
	"settings.subtitle_contrast": "High-contrast subtitles",
	"settings.subtitle_sample": "Narration looks like this.",
	"lobby.dress_up": "DRESS UP",
	"customize.title": "YOUR BABY",
	"customize.none": "None",
	"customize.done": "DONE",
	"customize.surprise": "SURPRISE ME",
	"customize.reset": "RESET",
	"customize.back": "BACK",
	"customize.slot.body": "Body",
	"customize.slot.face": "Face",
	"customize.slot.outfit": "Outfit",
	"customize.slot.hair": "Hair",
	"customize.slot.headwear": "Headwear",
	"customize.role.skin": "Skin",
	"customize.role.clothing": "Colour",
	"customize.role.hair": "Hair colour",
	"customize.pose.idle": "Idle",
	"customize.pose.move": "Move",
	"customize.pose.interact": "Interact",
	"customize.pose.attack": "Attack",
	"workshop.open": "WORKSHOP",
	"workshop.title": "WORKSHOP",
	"workshop.done": "DONE",
	"workshop.owned": "Owned",
	"workshop.cost": "Cost: %s",
	"workshop.needs": "Needs %s first.",
	"workshop.short": "Not enough %s.",
	"workshop.bought": "Bought. It works from now on.",
	"workshop.balance": "%s: %d",
	"workshop.nothing": "Nothing to buy yet.",
	"workshop.resource.toy_parts": "toy parts",
	"workshop.resource.nightmare_essence": "nightmare essence",
	"workshop.resource.stickers": "stickers",
	"workshop.upgrade.rattle_shockwave":
	"Rattle: shockwave. A team combo also staggers the enemy for the round.",
	"workshop.upgrade.wagon_hitch": "Toy wagon: hitch. A baby can carry one more thing.",
	"workshop.upgrade.wagon_lantern":
	"Toy wagon: lantern. Shows which room the parent checks next.",
	"workshop.haul": "Night haul: %s",
	"workshop.grew": "%s grew up: %s.",
	"world.discovered": "You discovered %s because %s.",
	"world.neighbour_arrives": "%s stops by.",
	"epilogue.continue": "BEGIN THE NEXT GENERATION",
	"world.neighbour_fond": "%s stops by, still fond of the time the party %s.",
	"world.neighbour_grudge": "%s stops by, still sore about the time the party %s.",
	"endings.and": "%s and %s",
	"endings.no_memory": "the Incident Nobody Talks About",
	"endings.no_neighbour": "the neighbour behind the tall hedge",
	"endings.generated_boss": "The Spare Parts Monster",
}

static var _shared: HllRegistry = null
static var _locale: HllLocale = null


## Reads every authored Resource. Call `validate` on the result before trusting it.
static func load_all() -> HllRegistry:
	var registry := declare()
	registry.scan_dir(KIND_MOVE, MOVE_DIR)
	registry.scan_dir(KIND_STATUS, STATUS_DIR)
	registry.scan_dir(KIND_ENEMY, ENEMY_DIR)
	registry.scan_dir(KIND_STORYLET, STORY_DIR)
	registry.scan_dir(KIND_COMBO, COMBO_DIR)
	registry.scan_dir(KIND_CLUE, CLUE_DIR)
	registry.scan_dir(KIND_OBJECTIVE, OBJECTIVE_DIR)
	registry.scan_dir(KIND_NARRATION, NARRATION_DIR)
	HllIdentityCatalog.scan(registry)
	HllItemContent.scan_into(registry)
	registry.scan_dir(KIND_LINE_PACK, LINES_DIR)
	HllWorldContent.scan_into(registry)
	HllEndingCatalogue.scan(registry)
	registry.scan_dir(HllBossData.KIND_BOSS, HllBossData.BOSS_DIR)
	registry.scan_dir(HllBossData.KIND_PART, HllBossData.PART_DIR)
	HllEffectsContent.scan_into(registry)
	return registry


## The registry the running game reads, loaded once. Tests that need their own
## content build one with `load_all` or `declare`.
static func shared() -> HllRegistry:
	if _shared == null:
		_shared = load_all()
	return _shared


## An empty registry with the game's kinds declared.
static func declare() -> HllRegistry:
	var registry := HllRegistry.new()
	registry.declare(KIND_MOVE, &"HllMove", _move_refs, _move_texts)
	registry.declare(KIND_STATUS, &"HllStatus", Callable(), _status_texts)
	registry.declare(KIND_ENEMY, &"HllEnemy", _enemy_refs, _enemy_texts)
	registry.declare(KIND_STORYLET, &"HllStorylet", _storylet_refs, _storylet_texts)
	registry.declare(KIND_COMBO, &"HllCombo", _combo_refs, _combo_texts)
	registry.declare(KIND_CLUE, &"HllClue", _clue_refs, _clue_texts)
	registry.declare(KIND_OBJECTIVE, &"HllObjective", Callable(), _objective_texts)
	registry.declare(KIND_NARRATION, &"HllNarrationLine", _narration_refs, _narration_texts)
	HllIdentityCatalog.declare(registry)
	HllItemContent.declare_into(registry)
	registry.declare(KIND_LINE_PACK, &"HllLinePack", _line_pack_refs, _line_pack_texts)
	HllWorldContent.declare_into(registry)
	HllEndingCatalogue.declare_kinds(registry)
	registry.declare(
		HllBossData.KIND_BOSS, &"HllBossDef", HllBossData.references, HllBossData.texts
	)
	registry.declare(
		HllBossData.KIND_PART, &"HllBossPart", HllBossData.part_references, HllBossData.part_texts
	)
	HllEffectsContent.declare_into(registry)
	return registry


## The base-language catalogue, loaded once. A catalogue that cannot be read gives an
## empty one, so every lookup falls back to the text the caller passes.
static func locale() -> HllLocale:
	if _locale == null:
		var loaded := HllLocale.load_file(HllLocale.path_for(HllLocale.BASE_LANGUAGE))
		_locale = loaded.locale if loaded.ok() else HllLocale.new()
	return _locale


## Every text no Resource holds: `UI_TEXTS`, the fight sequence words and the texts of the life
## stages and the elders (game/data/aging), the social systems and the items, which are data
## files and not Resources: key -> source text.
static func all_ui_texts() -> Dictionary:
	var out: Dictionary = UI_TEXTS.duplicate()
	out.merge(HllSequenceTexts.TEXTS)
	out.merge(HllStageCatalogue.load_default().texts())
	out.merge(HllElderConfig.load_default().texts())
	out.merge(HllSocialData.load_default().catalogue())
	out.merge(HllItemContent.extra_texts())
	out.merge(HllLifeFront.TEXTS)
	out.merge(HllMemoryBox.TEXTS)
	return out


## The text of a `UI_TEXTS` or fight sequence key in the current language.
static func ui_text(key: String) -> String:
	var source: Variant = UI_TEXTS.get(key, HllSequenceTexts.TEXTS.get(key, key))
	return locale().text(key, String(source))


## The problems of the shipped content (or of `registry`) and of the base-language
## catalogue. Empty when everything is consistent.
static func check(registry: HllRegistry = null) -> Array[String]:
	if registry == null:
		registry = load_all()
	var problems := registry.validate()
	problems.append_array(HllStoryValidator.validate(registry))
	problems.append_array(HllIdentityCatalog.validate(registry))
	problems.append_array(HllVarietyValidator.validate(registry))
	problems.append_array(HllWorldContent.validate(registry))
	problems.append_array(HllEndingValidator.validate(registry))
	problems.append_array(HllBossData.check(registry))
	problems.append_array(HllEffectsValidator.validate(registry))
	problems.append_array(HllUnlockCatalog.problems(registry))
	var loaded := HllLocale.load_file(HllLocale.path_for(HllLocale.BASE_LANGUAGE))
	if not loaded.ok():
		problems.append("locale %s: %s" % [HllLocale.BASE_LANGUAGE, loaded.error])
		return problems
	problems.append_array(HllSocialData.load_default().problems)
	problems.append_array(HllLifeFront.data_problems())
	problems.append_array(registry.check_locale(loaded.locale, all_ui_texts()))
	return problems


## The base-language catalogue the content calls for, as JSON text.
static func base_catalogue_json(registry: HllRegistry) -> String:
	var locale := HllLocale.new()
	var strings := registry.source_texts()
	strings.merge(all_ui_texts())
	locale.set_strings(HllLocale.BASE_LANGUAGE, strings)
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
	return {"name": enemy.display_name, "flavor": enemy.flavor, "surge_name": enemy.surge_name}


static func _storylet_refs(resource: Resource) -> Array[Dictionary]:
	var storylet := resource as HllStorylet
	var out: Array[Dictionary] = []
	if storylet.fallback_id != &"":
		out.append({"kind": KIND_STORYLET, "id": storylet.fallback_id, "field": "fallback_id"})
	for i in storylet.choices.size():
		var follow_up := StringName(storylet.choices[i].get("follow_up", ""))
		if follow_up != &"":
			out.append({"kind": KIND_STORYLET, "id": follow_up, "field": "choice %d" % i})
		for entry: Variant in storylet.choices[i].get("journal", []):
			if not entry is Dictionary:
				continue
			var op := String((entry as Dictionary).get("op", ""))
			var target := StringName(str((entry as Dictionary).get("id", "")))
			if op == "discover":
				out.append({"kind": KIND_CLUE, "id": target, "field": "choice %d" % i})
			elif op in ["open", "complete", "fail"]:
				out.append({"kind": KIND_OBJECTIVE, "id": target, "field": "choice %d" % i})
	return out


static func _storylet_texts(resource: Resource) -> Dictionary:
	var storylet := resource as HllStorylet
	var out: Dictionary = {"text": storylet.text}
	for i in storylet.choices.size():
		out["choice_%d_label" % i] = String(storylet.choices[i].get("label", ""))
	return out


static func _combo_refs(resource: Resource) -> Array[Dictionary]:
	var combo := resource as HllCombo
	var out: Array[Dictionary] = [
		{"kind": KIND_MOVE, "id": combo.move_a, "field": "move_a"},
		{"kind": KIND_MOVE, "id": combo.move_b, "field": "move_b"},
	]
	if combo.status_id != &"":
		out.append({"kind": KIND_STATUS, "id": combo.status_id, "field": "status_id"})
	return out


static func _combo_texts(resource: Resource) -> Dictionary:
	var combo := resource as HllCombo
	return {"name": combo.display_name, "flavor": combo.flavor}


static func _clue_refs(resource: Resource) -> Array[Dictionary]:
	var clue := resource as HllClue
	var out: Array[Dictionary] = []
	if clue.objective != &"":
		out.append({"kind": KIND_OBJECTIVE, "id": clue.objective, "field": "objective"})
	return out


static func _clue_texts(resource: Resource) -> Dictionary:
	var clue := resource as HllClue
	return {"title": clue.title, "text": clue.text}


static func _objective_texts(resource: Resource) -> Dictionary:
	var objective := resource as HllObjective
	return {"title": objective.title, "text": objective.text}


static func _narration_refs(resource: Resource) -> Array[Dictionary]:
	var line := resource as HllNarrationLine
	var out: Array[Dictionary] = []
	if line.after_clue != &"":
		out.append({"kind": KIND_CLUE, "id": line.after_clue, "field": "after_clue"})
	if not line.after_choice.is_empty():
		var storylet := StringName(line.after_choice.get("storylet", ""))
		out.append({"kind": KIND_STORYLET, "id": storylet, "field": "after_choice"})
	return out


static func _narration_texts(resource: Resource) -> Dictionary:
	return {"text": (resource as HllNarrationLine).text}


static func _line_pack_refs(resource: Resource) -> Array[Dictionary]:
	return (resource as HllLinePack).references()


static func _line_pack_texts(resource: Resource) -> Dictionary:
	return (resource as HllLinePack).texts()


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	_shared = null
	_locale = null
