class_name HllEffectsBattle
extends RefCounted
## The battle engine's tables with the skills of the body states added (D132, D138).
##
## A state lends moves through the household (`HllHouseholdState.battle_participant`), and the
## engine accepts a seat only when every move of it is in the tables it was set up with. So
## whoever builds the engine passes these tables instead of the shipped ones: the shipped
## moves, statuses and team combos plus the effects ones. The engine itself is unchanged and
## is used only through its public `setup`.

static var _shared: HllEffectsBattle = null

var _moves: Dictionary = {}
var _statuses: Dictionary = {}
var _combos: Array[HllCombo] = []
var _skills: Array[StringName] = []


## The tables of the shipped content, built once.
static func shared() -> HllEffectsBattle:
	if _shared == null:
		_shared = from_registry(HllContent.shared())
	return _shared


## The tables of `registry`: its battle content plus its effects content.
static func from_registry(registry: HllRegistry) -> HllEffectsBattle:
	var out := HllEffectsBattle.new()
	out._moves = _merge(registry, HllContent.KIND_MOVE, HllEffectsContent.KIND_MOVE)
	out._statuses = _merge(registry, HllContent.KIND_STATUS, HllEffectsContent.KIND_STATUS)
	var combos: Array[HllCombo] = []
	for kind in [HllContent.KIND_COMBO, HllEffectsContent.KIND_COMBO]:
		for id in registry.ids(kind):
			combos.append(registry.get_resource(kind, id) as HllCombo)
	out._combos = combos
	out._skills = registry.ids(HllEffectsContent.KIND_MOVE)
	return out


## Every move the engine may be given: the shipped ones and the effects ones.
func moves() -> Dictionary:
	return _moves.duplicate()


func statuses() -> Dictionary:
	return _statuses.duplicate()


## The team combos: the shipped ones first, then the effects ones, each sorted by id.
func combos() -> Array[HllCombo]:
	return _combos.duplicate()


## True when `move_id` is an effects skill, which no baby learns or forgets.
func is_skill(move_id: StringName) -> bool:
	return _skills.has(move_id)


## A battle like `HllBattleEngine.create_default`, with the effects tables. Returns null when
## the party or the enemy does not fit.
func create_engine(
	seed_value: int, party: Array[HllBattleParticipant], enemy_id: StringName, start_msec: int = 0
) -> HllBattleEngine:
	var engine := HllBattleEngine.new()
	var error := engine.setup(
		seed_value, party, HllBattleData.enemy(enemy_id), _moves, _statuses, _combos, start_msec
	)
	return engine if error == &"" else null


static func _merge(registry: HllRegistry, shipped: StringName, effects: StringName) -> Dictionary:
	var out: Dictionary = {}
	for kind in [shipped, effects]:
		for id in registry.ids(kind):
			out[id] = registry.get_resource(kind, id)
	return out


## Drops what the class caches, so no resource is still held when the game quits.
static func release() -> void:
	_shared = null
