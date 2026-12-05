class_name HllBossMechanic
extends RefCounted
## The one rule only a boss has. A mechanic reads what happened in the round that just
## resolved and changes the boss through the HllBossBattle context: statuses, guard,
## weakness, healing and what it announces next. It never touches the engine's
## private state and never draws from any random source except `ctx.rng`.
##
## Subclasses override what they need. The defaults do nothing.


func id() -> StringName:
	return &""


## Problems with the boss data this mechanic needs (statuses, params, tagged moves).
func validate(_def: HllBossDef) -> Array[String]:
	return []


func on_start(_ctx: HllBossBattle) -> void:
	pass


func on_phase(_ctx: HllBossBattle) -> void:
	pass


## The weak point just opened.
func on_exposed(_ctx: HllBossBattle) -> void:
	pass


## A round resolved. `events` are the engine events of that round.
func on_round_end(_ctx: HllBossBattle, _events: Array[Dictionary]) -> void:
	pass


## The moves the boss may announce this round. Return `candidates` to leave them alone.
func filter(_ctx: HllBossBattle, candidates: Array[HllBossMove]) -> Array[HllBossMove]:
	return candidates


## A move the boss must announce, or null to pick as usual.
func force(_ctx: HllBossBattle, _candidates: Array[HllBossMove]) -> HllBossMove:
	return null


## Turns the chosen move into this round's plan.
func resolve(ctx: HllBossBattle, choice: HllBossMove) -> HllBossPlan:
	return ctx.plan_for(choice)


## What a screen needs to show about the mechanic: counters, meters, who is bound.
func state() -> Dictionary:
	return {}


## Problems for each of `ids` that `def` has no status for.
static func missing_statuses(def: HllBossDef, ids: Array[StringName]) -> Array[String]:
	var out: Array[String] = []
	for status_id in ids:
		if def.status_by_id(status_id) == null:
			out.append("mechanic needs the status '%s'" % status_id)
	return out


## Problems for each of `keys` that the boss's params do not set.
static func missing_params(def: HllBossDef, keys: Array[StringName]) -> Array[String]:
	var out: Array[String] = []
	for key in keys:
		if not def.params.has(key) and not def.params.has(String(key)):
			out.append("mechanic needs the param '%s'" % key)
	return out


## Problems when no move in any phase carries `tag`.
static func missing_tag(def: HllBossDef, tag: StringName) -> Array[String]:
	for phase in def.phases:
		for boss_move in phase.moves:
			if boss_move.tag == tag:
				return []
	return ["mechanic needs a move tagged '%s'" % tag]


static func events_of(events: Array[Dictionary], type: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event in events:
		if event["type"] == type:
			out.append(event)
	return out


static func tagged(candidates: Array[HllBossMove], tag: StringName) -> HllBossMove:
	for boss_move in candidates:
		if boss_move.tag == tag:
			return boss_move
	return null


static func untagged(candidates: Array[HllBossMove], tag: StringName) -> Array[HllBossMove]:
	var out: Array[HllBossMove] = []
	for boss_move in candidates:
		if boss_move.tag != tag:
			out.append(boss_move)
	return out
