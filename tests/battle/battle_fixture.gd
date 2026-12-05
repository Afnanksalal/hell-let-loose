class_name HllBattleFixture
extends RefCounted
## Builders shared by the battle engine tests.

const ALL_BABY_MOVES: Array[StringName] = [
	&"tantrum_wail",
	&"diaper_bomb",
	&"binky_blast",
	&"nap_shield",
	&"teething_chomp",
	&"rattle_rush",
	&"spit_up_splash",
	&"cuddle_heal",
]


static func party(size: int, hp: int = 900) -> Array[HllBattleParticipant]:
	var seats: Array[HllBattleParticipant] = []
	for i in size:
		seats.append(
			HllBattleParticipant.make(StringName("baby_%d" % i), "Baby %d" % i, hp, ALL_BABY_MOVES)
		)
	return seats


## Real data, real enemy. Babies get 900 hp so a test controls who falls.
static func engine(
	seed_value: int, size: int, enemy_id: StringName = &"sock_monster"
) -> HllBattleEngine:
	return HllBattleEngine.create_default(seed_value, party(size), enemy_id, 0)


## An engine on invented data: `moves` plus a no-op enemy unless one is given.
static func custom(
	moves: Array[HllMove],
	statuses: Dictionary,
	size: int = 2,
	enemy: HllEnemy = null,
	combos: Array[HllCombo] = []
) -> HllBattleEngine:
	var foe := enemy if enemy != null else plain_enemy([noop_move()])
	var table := {}
	var ids: Array[StringName] = []
	for move in moves:
		table[move.id] = move
		ids.append(move.id)
	for move in foe.moves:
		table[move.id] = move
	var seats: Array[HllBattleParticipant] = []
	for i in size:
		seats.append(HllBattleParticipant.make(StringName("baby_%d" % i), "Baby %d" % i, 900, ids))
	var built := HllBattleEngine.new()
	var error := built.setup(11, seats, foe, table, statuses, combos, 0)
	assert(error == &"", "custom setup failed: %s" % error)
	return built


static func plain_enemy(moves: Array[HllMove], hp: int = 500) -> HllEnemy:
	var foe := HllEnemy.new()
	foe.id = &"test_foe"
	foe.display_name = "Test Foe"
	foe.hp = hp
	foe.moves = moves
	return foe


static func make_move(
	id: StringName,
	kind: HllMove.Kind,
	power: int,
	target: HllMove.Target,
	status_id: StringName = &"",
	chance: float = 0.0
) -> HllMove:
	var move := HllMove.new()
	move.id = id
	move.display_name = String(id)
	move.kind = kind
	move.power = power
	move.target = target
	move.status_id = status_id
	move.status_chance = chance
	move.length_beats = 1.0
	return move


static func noop_move() -> HllMove:
	return make_move(&"noop", HllMove.Kind.BUFF, 0, HllMove.Target.SELF)


static func make_status(
	id: StringName, turns: int, stacking: HllStatus.Stacking = HllStatus.Stacking.REFRESH
) -> HllStatus:
	var def := HllStatus.new()
	def.id = id
	def.turns = turns
	def.stacking = stacking
	return def


## Earliest valid request time for `move_id` this round.
static func at(engine: HllBattleEngine, move_id: StringName) -> int:
	return (
		engine.round_started_msec
		+ int(engine.move_data(move_id).length_beats * HllBattleEngine.BEAT_MSEC)
	)


## Submits with the first legal target unless one is named.
static func act(
	engine: HllBattleEngine,
	actor: StringName,
	move_id: StringName,
	target: StringName = &"",
	accuracy: float = 1.0,
	defense: float = 1.0,
	crit: bool = false
) -> HllBattleReceipt:
	var aim := target
	if aim == &"":
		var legal := engine.legal_targets(actor, move_id)
		aim = legal[0] if not legal.is_empty() else &"nobody"
	return engine.submit(
		actor, engine.round_number, move_id, aim, accuracy, defense, crit, at(engine, move_id)
	)


## Submits for ctor, then advances the host clock to that request.
static func play(
	engine: HllBattleEngine, actor: StringName, move_id: StringName, accuracy: float = 1.0
) -> bool:
	act(engine, actor, move_id, &"", accuracy)
	return engine.tick(at(engine, move_id))


## Lets the round time out with whoever has submitted.
static func expire(engine: HllBattleEngine) -> bool:
	return engine.tick(engine.round_deadline_msec)


static func events(
	engine: HllBattleEngine, type: StringName, round_filter: int = -1
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in engine.event_log:
		if event["type"] == type and (round_filter < 0 or int(event["round"]) == round_filter):
			out.append(event)
	return out


static func has_event(engine: HllBattleEngine, type: StringName, ref: StringName = &"") -> bool:
	for event in events(engine, type):
		if ref == &"" or event["ref"] == ref:
			return true
	return false
