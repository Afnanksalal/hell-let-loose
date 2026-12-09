class_name HllBattleData
extends RefCounted
## The authored battle Resources, read through the content registry: found by
## stable id, never by file order, and checked before play.

## A baby created for checking the content in check.
const CHECK_SEAT_HP := 60

## A move chart shorter than this many notes is topped up from the track chart.
const MIN_NOTES := 8
const BEATMAP_PATH := "res://assets/audio/beatmap_battle_01.json"
## The beatmap the move charts are topped up from: the chart of the fight track that plays.
## HllBattle sets it when a fight starts; peers pick the same track from the same enemy id.
static var beatmap_path: String = BEATMAP_PATH
const PAD_SPAN_BEATS := 16.0


## The chart to play for a move. Short move charts get extra notes from the
## easy chart of the battle track, so the filler follows the music. The result
## depends only on the move and the turn id, so every peer builds the same chart.
static func chart_for(for_move: HllMove, turn_id: int) -> Array:
	if for_move.chart.size() >= MIN_NOTES:
		return for_move.chart
	var beatmap := HllBeatmap.load_from(beatmap_path)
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


## A move by id: a shipped move, or one of the household's lent skills (D201), which the plain
## tables below do not hold but a card, a caption and a chart must still find.
static func move(id: StringName) -> HllMove:
	var shared := HllContent.shared()
	var found := shared.get_resource(HllContent.KIND_MOVE, id) as HllMove
	if found == null:
		found = shared.get_resource(HllEffectsContent.KIND_MOVE, id) as HllMove
	return found


static func enemy(id: StringName) -> HllEnemy:
	return HllContent.shared().get_resource(HllContent.KIND_ENEMY, id) as HllEnemy


static func enemy_ids() -> Array[StringName]:
	return HllContent.shared().ids(HllContent.KIND_ENEMY)


## Every move, keyed by id: baby moves and enemy moves.
static func all_moves() -> Dictionary:
	return _table(HllContent.shared(), HllContent.KIND_MOVE)


## The moves a baby can learn: every move that no enemy uses. Sorted.
static func baby_move_ids(registry: HllRegistry = null) -> Array[StringName]:
	var source := registry if registry != null else HllContent.shared()
	var enemy_moves: Dictionary = {}
	for enemy_id in source.ids(HllContent.KIND_ENEMY):
		var foe := source.get_resource(HllContent.KIND_ENEMY, enemy_id) as HllEnemy
		for enemy_move in foe.moves:
			if enemy_move != null:
				enemy_moves[enemy_move.id] = true
	var out: Array[StringName] = []
	for id in source.ids(HllContent.KIND_MOVE):
		if not enemy_moves.has(id):
			out.append(id)
	return out


## Team combos, sorted by id.
static func combos() -> Array[HllCombo]:
	return _combos_of(HllContent.shared())


static func statuses() -> Dictionary:
	return _table(HllContent.shared(), HllContent.KIND_STATUS)


## Problems in the shipped content, or in `registry`: the registry and
## localization checks plus `trial_battles`. Empty when all is well. The smoke
## test fails when this is not empty.
static func check(registry: HllRegistry = null) -> Array[String]:
	var source := registry if registry != null else HllContent.shared()
	var problems := HllContent.check(source)
	problems.append_array(trial_battles(source))
	problems.append_array(HllSceneActivities.problems(HllEffectsCatalogue.from_registry(source)))
	problems.sort()
	return problems


## Starts a battle against every enemy of `registry` with a baby that knows every
## baby move, so content the engine would refuse fails here and not in the middle
## of a night. Returns the problems.
static func trial_battles(registry: HllRegistry) -> Array[String]:
	var problems: Array[String] = []
	var enemies := registry.ids(HllContent.KIND_ENEMY)
	var baby_moves := baby_move_ids(registry)
	if enemies.is_empty():
		problems.append("battle: there are no enemies")
	if baby_moves.is_empty():
		problems.append("battle: there are no baby moves")
		return problems
	var seats: Array[HllBattleParticipant] = [
		HllBattleParticipant.make(&"check_baby", "Check", CHECK_SEAT_HP, baby_moves)
	]
	for enemy_id in enemies:
		var engine := HllBattleEngine.new()
		var error := engine.setup(
			0,
			seats,
			registry.get_resource(HllContent.KIND_ENEMY, enemy_id) as HllEnemy,
			_table(registry, HllContent.KIND_MOVE),
			_table(registry, HllContent.KIND_STATUS),
			_combos_of(registry)
		)
		if error != &"":
			problems.append("battle: enemy '%s' cannot start a battle (%s)" % [enemy_id, error])
	return problems


static func _combos_of(registry: HllRegistry) -> Array[HllCombo]:
	var out: Array[HllCombo] = []
	for id in registry.ids(HllContent.KIND_COMBO):
		out.append(registry.get_resource(HllContent.KIND_COMBO, id) as HllCombo)
	return out


static func _table(registry: HllRegistry, kind: StringName) -> Dictionary:
	var out: Dictionary = {}
	for id in registry.ids(kind):
		out[id] = registry.get_resource(kind, id)
	return out
