class_name HllBattleEngine
extends HllBattleState
## Authoritative, deterministic battle core (decisions D004, D010).
##
## One round: the host publishes the enemy intent, each party member submits
## one action (move, target and the bounded rhythm accuracies the client
## judged), then the round resolves in a fixed order: status upkeep, party
## actions, team combos, enemy action, recovery. The engine reads no clock and
## no global RNG. Time arrives as `now_msec` arguments from the host clock and
## randomness comes from a seeded HllBattleRng, so the same seed and the same
## accepted inputs always produce the same event log.
##
## Trust boundary: `submit` validates everything a client sends (actor, round,
## phase, move, target, accuracy bounds, chart duration against the host
## clock, duplicates). A rejected call changes no state.


## Enemy HP for a party of `size`: grows with each extra member after the first.
static func scaled_enemy_hp(base_hp: int, size: int) -> int:
	return roundi(float(base_hp) * (1.0 + HP_SCALE_PER_EXTRA_MEMBER * float(maxi(size, 1) - 1)))


## Extra enemy attacks per round for a party of `size`.
@warning_ignore("integer_division")
static func extra_enemy_attacks(size: int) -> int:
	return maxi(size - 1, 0) / EXTRA_ATTACK_PARTY_STEP


## Builds an engine from authored data. Returns the engine, or null with the
## error code in `error` when the setup is invalid.
static func create_default(
	seed_value_in: int,
	party: Array[HllBattleParticipant],
	enemy_data_id: StringName,
	start_msec: int = 0
) -> HllBattleEngine:
	var engine := HllBattleEngine.new()
	var error := engine.setup(
		seed_value_in,
		party,
		HllBattleData.enemy(enemy_data_id),
		HllBattleData.all_moves(),
		HllBattleData.statuses(),
		HllBattleData.combos(),
		start_msec
	)
	return engine if error == &"" else null


## Validates the inputs and starts round 1. Returns an ERR_* code, or an empty
## name on success. On error the engine stays finished and unusable.
func setup(
	seed_value_in: int,
	party: Array[HllBattleParticipant],
	enemy: HllEnemy,
	moves: Dictionary,
	statuses: Dictionary,
	combos: Array[HllCombo],
	start_msec: int = 0
) -> StringName:
	var error := _validate_setup(party, enemy, moves, statuses, combos)
	if error != &"":
		return error
	seed_value = seed_value_in
	_rng = HllBattleRng.from_seed(seed_value_in)
	_moves = moves
	_status_defs = statuses
	_combos = combos
	_enemy = enemy
	enemy_id = enemy.id
	party_size = party.size()
	_fighters.clear()
	_roster.clear()
	_pending.clear()
	event_log.clear()
	_seq = 0
	_guard_open_rounds = 0
	_outcome_applied = false
	outcome = &""
	round_number = 1
	for seat in party:
		var fighter := HllBattleFighter.new()
		fighter.id = seat.id
		fighter.display_name = seat.display_name
		fighter.hp = seat.max_hp
		fighter.max_hp = seat.max_hp
		fighter.move_ids = seat.move_ids.duplicate()
		_fighters[seat.id] = fighter
		_roster.append(seat.id)
	var boss := HllBattleFighter.new()
	boss.id = enemy.id
	boss.display_name = enemy.display_name
	boss.side = &"enemy"
	boss.hp = scaled_enemy_hp(enemy.hp, party.size())
	boss.max_hp = boss.hp
	boss.weakness = enemy.weakness
	_fighters[enemy.id] = boss
	phase = HllBattleEngine.Phase.PLANNING
	_emit(&"battle_start", enemy_id, enemy_id, boss.max_hp, &"")
	_open_round(start_msec)
	return &""


## Marks a standing baby as away at once, so the round stops waiting for it (its player
## left). It acts again as soon as it submits. A baby that already submitted this round
## keeps its action. Returns false when nothing changed.
func mark_away(actor_id: StringName) -> bool:
	var member := fighter(actor_id)
	if (
		phase != HllBattleEngine.Phase.PLANNING
		or member == null
		or member.side != &"party"
		or member.away
		or not member.alive()
		or _pending.has(actor_id)
	):
		return false
	member.away = true
	_emit(&"away", actor_id, actor_id, 0, &"")
	return true


## True when `actor_id` may wake `target_id` with an item right now: the battle
## is in its planning phase, the actor stands and the target is a downed baby.
func can_revive_with_item(actor_id: StringName, target_id: StringName) -> bool:
	return revive_refusal(actor_id, target_id) == &""


## The reject code for an item revive, or an empty name when it is legal.
func revive_refusal(actor_id: StringName, target_id: StringName) -> StringName:
	if phase != HllBattleEngine.Phase.PLANNING:
		return REJECT_WRONG_PHASE
	var actor := fighter(actor_id)
	if actor == null or actor.side != &"party":
		return REJECT_UNKNOWN_ACTOR
	if actor.downed:
		return REJECT_DOWNED
	var target := fighter(target_id)
	if target == null or target.side != &"party" or not target.downed:
		return REJECT_BAD_TARGET
	return &""


## Wakes a downed baby with an item the caller already took from the ledger.
## It is a free action: the actor still submits a move this round. The baby
## returns with half its hp. A refused call changes nothing.
func revive_with_item(
	actor_id: StringName, target_id: StringName, item_ref: StringName
) -> HllBattleReceipt:
	var refusal := revive_refusal(actor_id, target_id)
	if refusal != &"":
		return HllBattleReceipt.reject(refusal)
	var target := fighter(target_id)
	target.hp = mini(target.max_hp, maxi(1, ceili(float(target.max_hp) * ITEM_REVIVE_FRACTION)))
	target.downed = false
	target.downed_rounds = 0
	_emit(&"revived", actor_id, target_id, target.hp, item_ref)
	return HllBattleReceipt.ok()


## Validates and records one party action. `accuracy` and `defense_accuracy`
## are the client's rhythm results in 0..1; `now_msec` is the host clock when
## the request arrived. A rejected request changes nothing.
func submit(
	actor_id: StringName,
	round_in: int,
	move_id: StringName,
	target_id: StringName,
	accuracy: float,
	defense_accuracy: float,
	crit: bool,
	now_msec: int
) -> HllBattleReceipt:
	var refusal := _who_may_act(actor_id, round_in, now_msec)
	if refusal == &"":
		refusal = _what_may_be_done(actor_id, move_id, target_id, accuracy, defense_accuracy, crit)
	if refusal == &"" and accuracy > 0.0:
		var move: HllMove = _moves[move_id]
		if now_msec - round_started_msec < int(move.length_beats * BEAT_MSEC):
			refusal = REJECT_TOO_EARLY
	if refusal != &"":
		return HllBattleReceipt.reject(refusal)
	var member := fighter(actor_id)
	var action := HllBattleAction.new()
	action.actor_id = actor_id
	action.move_id = move_id
	action.target_id = target_id
	action.accuracy = accuracy
	action.defense_accuracy = defense_accuracy
	action.crit = crit
	action.received_msec = now_msec
	_pending[actor_id] = action
	if member.away or member.idle_streak > 0:
		member.away = false
		member.idle_streak = 0
		_emit(&"returned", actor_id, actor_id, 0, &"")
	_emit(&"action_accepted", actor_id, target_id, roundi(accuracy * 100.0), move_id)
	return HllBattleReceipt.ok()


## Why `actor_id` may not act in round `round_in` at `now_msec`, or &"".
func _who_may_act(actor_id: StringName, round_in: int, now_msec: int) -> StringName:
	var member := fighter(actor_id)
	var code: StringName = &""
	if phase != HllBattleEngine.Phase.PLANNING:
		code = REJECT_WRONG_PHASE
	elif member == null or member.side != &"party":
		code = REJECT_UNKNOWN_ACTOR
	elif round_in < round_number:
		code = REJECT_STALE_ROUND
	elif round_in > round_number:
		code = REJECT_FUTURE_ROUND
	elif now_msec < round_started_msec:
		code = REJECT_BAD_CLOCK
	elif now_msec > round_deadline_msec:
		code = REJECT_LATE
	elif member.downed:
		code = REJECT_DOWNED
	elif _pending.has(actor_id):
		code = REJECT_DUPLICATE
	return code


## Why the action itself is not allowed (move, target, accuracies), or &"".
func _what_may_be_done(
	actor_id: StringName,
	move_id: StringName,
	target_id: StringName,
	accuracy: float,
	defense_accuracy: float,
	crit: bool
) -> StringName:
	var code: StringName = &""
	if not legal_moves(actor_id).has(move_id):
		code = REJECT_ILLEGAL_MOVE
	elif not legal_targets(actor_id, move_id).has(target_id):
		code = REJECT_BAD_TARGET
	elif not _valid_accuracy(accuracy) or not _valid_accuracy(defense_accuracy):
		code = REJECT_BAD_ACCURACY
	elif crit and accuracy < CRIT_MIN_ACCURACY:
		code = REJECT_BAD_ACCURACY
	return code


## Advances the host clock. Resolves the round when every expected member has
## submitted or the deadline has passed. Returns true when a round resolved.
func tick(now_msec: int) -> bool:
	if phase != HllBattleEngine.Phase.PLANNING or now_msec < round_started_msec:
		return false
	var waiting := false
	for id in expected_ids():
		if not _pending.has(id):
			waiting = true
			break
	var everyone_ready := not waiting and not expected_ids().is_empty()
	if not everyone_ready and now_msec < round_deadline_msec:
		return false
	_resolve_round(now_msec)
	return true


func _resolve_round(now_msec: int) -> void:
	_landed.clear()
	_fired.clear()
	_emit(&"round_start", enemy_id, enemy_id, round_number, &"")
	for id in _roster:
		_upkeep(_fighters[id])
	_upkeep(fighter(enemy_id))
	_life_round()
	if not _check_end():
		_mark_idle()
		for id in _rotated_roster():
			if phase == HllBattleEngine.Phase.FINISHED:
				break
			if _pending.has(id):
				_run_action(_pending[id])
		if phase == HllBattleEngine.Phase.PLANNING:
			_enemy_phase()
	if phase == HllBattleEngine.Phase.PLANNING:
		_close_round(now_msec)


## The life stage and the elders act at the start of every round (D225): the diaper bombs hit
## the enemy and the present elders mend each fighter a little.
func _life_round() -> void:
	if life == null:
		return
	var boss := fighter(enemy_id)
	if life.bomb_damage > 0 and boss.alive():
		var dealt := mini(life.bomb_damage, boss.hp)
		boss.hp -= dealt
		_emit(&"diaper_bomb", enemy_id, enemy_id, dealt, &"")
		if boss.hp <= 0:
			_down(boss, &"diaper_bomb")
	if life.heal_share <= 0.0:
		return
	for id in _roster:
		var member: HllBattleFighter = _fighters[id]
		if member.alive() and member.hp < member.max_hp:
			var healed := mini(
				maxi(1, roundi(float(member.max_hp) * life.heal_share)), member.max_hp - member.hp
			)
			member.hp += healed
			_emit(&"elder_help", id, id, healed, &"")


## A mentor lends a hand during planning (D226): `kind` is heal, shield, damage or distract and
## `amount` its size (see HllMentors.assist). The host calls this after the social host
## accepted the request. Returns false when the battle is not waiting for plans.
func mentor_help(kind: StringName, amount: int, mentor: StringName) -> bool:
	if phase != HllBattleEngine.Phase.PLANNING or amount < 1 or amount > MAX_HP:
		return false
	var boss := fighter(enemy_id)
	match kind:
		&"heal":
			var hurt: HllBattleFighter = null
			for id in _roster:
				var member: HllBattleFighter = _fighters[id]
				if member.alive() and (hurt == null or member.hp < hurt.hp):
					hurt = member
			if hurt == null:
				return false
			var healed := mini(amount, hurt.max_hp - hurt.hp)
			hurt.hp += healed
			_emit(&"mentor_help", mentor, hurt.id, healed, kind)
		&"shield":
			ward = clampf(float(amount) / 20.0, 0.0, 0.6)
			_emit(&"mentor_help", mentor, enemy_id, amount, kind)
		&"damage":
			# A mentor softens the foe but leaves the final blow to the babies.
			var dealt := mini(amount, boss.hp - 1)
			boss.hp -= dealt
			_emit(&"mentor_help", mentor, enemy_id, dealt, kind)
		&"distract":
			intent.staggered = true
			_emit(&"mentor_help", mentor, enemy_id, amount, kind)
		_:
			return false
	return true


func _rotated_roster() -> Array[StringName]:
	var order: Array[StringName] = []
	var shift := (round_number - 1) % _roster.size()
	for i in _roster.size():
		order.append(_roster[(i + shift) % _roster.size()])
	return order


func _mark_idle() -> void:
	for id in _roster:
		var member: HllBattleFighter = _fighters[id]
		if not member.alive() or _pending.has(id):
			continue
		member.idle_streak += 1
		_emit(&"idle", id, id, member.idle_streak, &"")
		if member.idle_streak >= AWAY_AFTER_IDLE_ROUNDS and not member.away:
			member.away = true
			_emit(&"away", id, id, 0, &"")


func _upkeep(member: HllBattleFighter) -> void:
	if member.downed:
		return
	for sid: StringName in member.statuses.keys():
		var def: HllStatus = _status_defs[sid]
		if def.per_turn_damage > 0:
			var lost := mini(def.per_turn_damage, member.hp)
			member.hp -= lost
			_emit(&"tick_damage", member.id, member.id, lost, sid)
			if member.hp <= 0:
				_down(member, sid)
				return
		if def.per_turn_heal > 0:
			var healed := mini(def.per_turn_heal, member.max_hp - member.hp)
			member.hp += healed
			_emit(&"tick_heal", member.id, member.id, healed, sid)
		member.statuses[sid] = int(member.statuses[sid]) - 1
		if int(member.statuses[sid]) <= 0:
			member.statuses.erase(sid)
			_emit(&"status_expired", member.id, member.id, 0, sid)


func _run_action(action: HllBattleAction) -> void:
	var actor: HllBattleFighter = _fighters[action.actor_id]
	if not actor.alive():
		_emit(&"dropped", actor.id, action.target_id, 0, action.move_id)
		return
	var move: HllMove = _moves[action.move_id]
	var target: HllBattleFighter = _fighters[action.target_id]
	var revive := move.kind == HllMove.Kind.HEAL and target.downed
	if not target.alive() and not revive:
		_emit(&"fizzled", actor.id, target.id, 0, move.id)
		return
	_emit(&"move_used", actor.id, target.id, 0, move.id)
	_apply_move(actor, target, move, action.accuracy, false, action.crit, 1.0)
	if phase == HllBattleEngine.Phase.PLANNING and not _check_end():
		_landed.append({"actor": actor.id, "move": move.id, "accuracy": action.accuracy})
		_check_combos(action)


func _apply_move(
	actor: HllBattleFighter,
	target: HllBattleFighter,
	move: HllMove,
	accuracy: float,
	defended: bool,
	crit: bool,
	extra_mult: float
) -> void:
	if move.kind == HllMove.Kind.ATTACK:
		var scale := (
			HllBattleRules.defended_scale(accuracy)
			if defended
			else HllBattleRules.damage_for(1.0, accuracy)
		)
		var amount := float(move.power) * scale * extra_mult
		amount *= _mult_out(actor) * _mult_in(target)
		if target.weakness == move.id:
			amount *= HllBattleRules.WEAK_MULT
			_emit(&"weakness", actor.id, target.id, 0, move.id)
		if crit and not defended:
			amount *= HllBattleRules.CRIT_MULT
			_emit(&"crit", actor.id, target.id, 0, move.id)
		if target.side == &"enemy" and is_guarded():
			amount *= _enemy.guard_mult
			_emit(&"guarded", actor.id, target.id, roundi(_enemy.guard_mult * 100.0), move.id)
		_damage(actor, target, maxi(1, roundi(amount)), move.id)
	elif move.kind == HllMove.Kind.HEAL:
		_heal_move(actor, target, move, accuracy)
	_roll_status(actor, target, move, accuracy, defended)


func _heal_move(
	actor: HllBattleFighter, target: HllBattleFighter, move: HllMove, accuracy: float
) -> void:
	var raw := roundi(HllBattleRules.damage_for(float(move.power), accuracy))
	if target.downed:
		var floor_hp := ceili(float(target.max_hp) * REVIVE_MIN_FRACTION)
		target.hp = mini(target.max_hp, maxi(raw, floor_hp))
		target.downed = false
		target.downed_rounds = 0
		_emit(&"revived", actor.id, target.id, target.hp, move.id)
		return
	var healed := mini(raw, target.max_hp - target.hp)
	target.hp += healed
	_emit(&"heal", actor.id, target.id, healed, move.id)
	for sid: StringName in target.statuses.keys():
		if not (_status_defs[sid] as HllStatus).beneficial:
			target.statuses.erase(sid)
			_emit(&"status_removed", actor.id, target.id, 0, sid)


func _damage(
	actor: HllBattleFighter, target: HllBattleFighter, amount: int, ref: StringName
) -> void:
	var dealt := mini(amount, target.hp)
	target.hp -= dealt
	_emit(&"damage", actor.id, target.id, dealt, ref)
	if target.hp <= 0:
		_down(target, ref)


func _down(member: HllBattleFighter, ref: StringName) -> void:
	member.hp = 0
	member.downed = true
	member.downed_rounds = 0
	member.statuses.clear()
	_emit(&"downed", member.id, member.id, 0, ref)


func _roll_status(
	actor: HllBattleFighter,
	target: HllBattleFighter,
	move: HllMove,
	accuracy: float,
	defended: bool
) -> void:
	if move.status_id == &"" or move.status_chance <= 0.0 or not target.alive():
		return
	var chance := move.status_chance
	if defended:
		chance *= 1.0 - accuracy * HllBattleRules.DEFEND_STATUS_CUT
	elif accuracy < HllBattleRules.MIN_STATUS_ACCURACY:
		return
	if _rng.next_float() >= chance:
		return
	_add_status(actor.id, target, move.status_id)


## Status rules: cancelled statuses are removed first, then the stacking mode
## of the status decides how a running copy changes.
func _add_status(source_id: StringName, target: HllBattleFighter, status_id: StringName) -> void:
	if not target.alive():
		return
	var def: HllStatus = _status_defs[status_id]
	for cancelled in def.cancels:
		if target.statuses.has(cancelled):
			target.statuses.erase(cancelled)
			_emit(&"status_removed", source_id, target.id, 0, cancelled)
	if target.statuses.has(status_id):
		var running := int(target.statuses[status_id])
		match def.stacking:
			HllStatus.Stacking.IGNORE:
				_emit(&"status_resisted", source_id, target.id, running, status_id)
				return
			HllStatus.Stacking.EXTEND:
				target.statuses[status_id] = mini(
					running + def.turns, maxi(def.max_turns, def.turns)
				)
			_:
				target.statuses[status_id] = maxi(running, def.turns)
		_emit(&"status_refreshed", source_id, target.id, target.statuses[status_id], status_id)
		return
	target.statuses[status_id] = def.turns
	_emit(&"status_applied", source_id, target.id, def.turns, status_id)


func _check_combos(action: HllBattleAction) -> void:
	if action.accuracy < COMBO_MIN_ACCURACY:
		return
	for combo in _combos:
		if _fired.has(combo.id):
			continue
		for earlier in _landed:
			if (
				earlier["actor"] != action.actor_id
				and float(earlier["accuracy"]) >= COMBO_MIN_ACCURACY
				and combo.matches(earlier["move"], action.move_id)
			):
				_fired.append(combo.id)
				_fire_combo(combo, action.actor_id, earlier["actor"])
				break
		if phase == HllBattleEngine.Phase.FINISHED:
			return


func _fire_combo(combo: HllCombo, first: StringName, second: StringName) -> void:
	var boss := fighter(enemy_id)
	_emit(&"combo", first, second, 0, combo.id)
	if combo.bonus_damage > 0 and boss.alive():
		_damage(fighter(first), boss, combo.bonus_damage, combo.id)
	if combo.status_id != &"" and boss.alive():
		_add_status(first, boss, combo.status_id)
	if combo.bonus_heal > 0:
		for id: StringName in [first, second]:
			var member := fighter(id)
			var healed := mini(combo.bonus_heal, member.max_hp - member.hp)
			if member.alive() and healed > 0:
				member.hp += healed
				_emit(&"heal", first, id, healed, combo.id)
	if combo.breaks_guard and boss.alive():
		if is_guarded():
			_guard_open_rounds = _enemy.guard_break_rounds
			_emit(&"guard_broken", first, enemy_id, _guard_open_rounds, combo.id)
		if intent.kind == HllBattleIntent.Kind.SURGE and not intent.staggered:
			intent.staggered = true
			_emit(&"surge_staggered", first, enemy_id, 0, combo.id)
	# Shockwave (the rattle upgrade): any team combo staggers the enemy for the round.
	if boss.alive() and not intent.staggered and has_function(SHOCKWAVE):
		intent.staggered = true
		_emit(&"shockwave", first, enemy_id, 0, combo.id)
	_check_end()


func _enemy_phase() -> void:
	if intent.staggered:
		_emit(&"enemy_staggered", enemy_id, enemy_id, 0, &"")
	elif intent.kind == HllBattleIntent.Kind.SURGE:
		_enemy_surge()
	else:
		_enemy_attack(_moves[intent.move_id], intent.target_id)
	for _i in extra_enemy_attacks(party_size):
		if phase == HllBattleEngine.Phase.FINISHED:
			return
		var move := _pick_enemy_move()
		_enemy_attack(move, &"")
	ward = 0.0


func _enemy_surge() -> void:
	var boss := fighter(enemy_id)
	_emit(&"surge", enemy_id, enemy_id, _enemy.surge_power, &"")
	for id in _roster:
		var target: HllBattleFighter = _fighters[id]
		if not target.alive():
			continue
		var amount := float(_enemy.surge_power)
		amount *= HllBattleRules.defended_scale(_defense_of(id))
		amount *= _mult_out(boss) * _mult_in(target) * _wail_bonus()
		_damage(boss, target, maxi(1, roundi(amount)), &"surge")
	_check_end()


func _enemy_attack(move: HllMove, wanted_target: StringName) -> void:
	var boss := fighter(enemy_id)
	var target_id := wanted_target
	if move.target != HllMove.Target.ENEMY:
		target_id = enemy_id
	elif target_id == &"" or not fighter(target_id).alive():
		target_id = _random_living_party()
	if target_id == &"":
		return
	var target := fighter(target_id)
	_emit(&"move_used", enemy_id, target_id, 0, move.id)
	var self_target := target.side == &"enemy"
	_apply_move(boss, target, move, _defense_of(target_id), not self_target, false, _wail_bonus())
	_check_end()


func _defense_of(id: StringName) -> float:
	var action := _pending.get(id) as HllBattleAction
	return action.defense_accuracy if action != null else IDLE_DEFENSE


func _wail_bonus() -> float:
	var downed := 0
	for id in _roster:
		if (_fighters[id] as HllBattleFighter).downed:
			downed += 1
	return 1.0 + WAIL_BONUS_PER_DOWNED * float(mini(downed, WAIL_BONUS_MAX_DOWNED))


func _random_living_party() -> StringName:
	var pool: Array[StringName] = []
	for id in _roster:
		if (_fighters[id] as HllBattleFighter).alive():
			pool.append(id)
	if pool.is_empty():
		return &""
	return pool[_rng.range_int(0, pool.size() - 1)]


func _pick_enemy_move() -> HllMove:
	return _enemy.moves[_rng.range_int(0, _enemy.moves.size() - 1)]


func _close_round(now_msec: int) -> void:
	if _guard_open_rounds > 0:
		_guard_open_rounds -= 1
		if _guard_open_rounds == 0:
			_emit(&"guard_restored", enemy_id, enemy_id, 0, &"")
	for id in _roster:
		var member: HllBattleFighter = _fighters[id]
		if not member.downed:
			continue
		member.downed_rounds += 1
		if member.downed_rounds >= CALM_AFTER_ROUNDS and member.self_calms_left > 0:
			member.self_calms_left -= 1
			member.downed = false
			member.downed_rounds = 0
			member.hp = maxi(1, ceili(float(member.max_hp) * CALM_HP_FRACTION))
			_emit(&"calmed", id, id, member.hp, &"")
	round_number += 1
	if round_number > MAX_ROUNDS:
		_finish(&"lost", &"exhausted")
		return
	_pending.clear()
	_open_round(now_msec)


func _open_round(now_msec: int) -> void:
	round_started_msec = now_msec
	round_deadline_msec = now_msec + round_msec
	intent = _plan_intent()
	_emit(&"intent", enemy_id, intent.target_id, 0, intent.move_id)


func _plan_intent() -> HllBattleIntent:
	var plan := HllBattleIntent.new()
	plan.round_number = round_number
	if _enemy.surge_every > 0 and round_number % _enemy.surge_every == 0:
		plan.kind = HllBattleIntent.Kind.SURGE
		plan.label = "%s: hits everyone. A team combo staggers it." % _enemy.surge_name
		return plan
	var move := _pick_enemy_move()
	plan.move_id = move.id
	if move.target == HllMove.Target.ENEMY:
		plan.target_id = _random_living_party()
		plan.label = "%s on %s" % [move.display_name, fighter(plan.target_id).display_name]
	else:
		plan.target_id = enemy_id
		plan.label = "%s on itself" % move.display_name
	return plan


func _check_end() -> bool:
	if phase == HllBattleEngine.Phase.FINISHED:
		return true
	var result_now := HllBattleEngine._outcome_of(_fighters)
	if result_now == &"":
		return false
	_finish(result_now, &"")
	return true


func _finish(result_outcome: StringName, reason: StringName) -> void:
	phase = HllBattleEngine.Phase.FINISHED
	outcome = result_outcome
	_emit(&"battle_end", enemy_id, enemy_id, round_number, reason if reason != &"" else outcome)


func _mult_out(member: HllBattleFighter) -> float:
	var total := 1.0
	if life != null and member.side == &"party":
		total *= life.out_scale
	for sid: StringName in member.statuses:
		total *= (_status_defs[sid] as HllStatus).damage_out_mult
	return total


func _mult_in(member: HllBattleFighter) -> float:
	var total := 1.0
	if member.side == &"party":
		total *= 1.0 - ward
	for sid: StringName in member.statuses:
		total *= (_status_defs[sid] as HllStatus).damage_in_mult
	return total


static func _valid_accuracy(value: float) -> bool:
	return not is_nan(value) and not is_inf(value) and value >= 0.0 and value <= 1.0


func _emit(
	type: StringName, actor: StringName, target: StringName, amount: int, ref: StringName
) -> void:
	_seq += 1
	(
		event_log
		. append(
			{
				"seq": _seq,
				"round": round_number,
				"type": type,
				"actor": actor,
				"target": target,
				"amount": amount,
				"ref": ref,
			}
		)
	)


## Validates setup inputs. Returns an ERR_* code or an empty name.
func _validate_setup(
	party: Array[HllBattleParticipant],
	enemy: HllEnemy,
	moves: Dictionary,
	statuses: Dictionary,
	combos: Array[HllCombo]
) -> StringName:
	if party.size() < MIN_PARTY or party.size() > MAX_PARTY:
		return ERR_PARTY_SIZE
	var problem := _enemy_problem(enemy)
	if problem == &"":
		problem = _seats_problem(party, enemy, moves)
	if problem == &"":
		problem = _content_problem(enemy, moves, statuses, combos)
	return problem


func _enemy_problem(enemy: HllEnemy) -> StringName:
	var bad: bool = (
		enemy == null
		or enemy.id == &""
		or enemy.hp < 1
		or enemy.hp > MAX_HP
		or enemy.moves.is_empty()
		or enemy.surge_every == 1
		or enemy.surge_every < 0
		or (enemy.surge_every > 0 and (enemy.surge_power < 1 or enemy.surge_name == ""))
		or enemy.guard_mult <= 0.0
		or enemy.guard_mult > 1.0
		or enemy.guard_break_rounds < 1
	)
	return ERR_BAD_ENEMY if bad else &""


func _seats_problem(
	party: Array[HllBattleParticipant], enemy: HllEnemy, moves: Dictionary
) -> StringName:
	var seen: Dictionary = {}
	for seat in party:
		if seat.id == &"" or seat.id == enemy.id or seat.max_hp < 1 or seat.max_hp > MAX_HP:
			return ERR_BAD_SEAT
		if seat.move_ids.is_empty():
			return ERR_BAD_SEAT
		if seen.has(seat.id):
			return ERR_DUPLICATE_SEAT
		seen[seat.id] = true
		for move_id in seat.move_ids:
			if not moves.has(move_id):
				return ERR_UNKNOWN_MOVE
	return &""


func _content_problem(
	enemy: HllEnemy, moves: Dictionary, statuses: Dictionary, combos: Array[HllCombo]
) -> StringName:
	for enemy_move in enemy.moves:
		if not moves.has(enemy_move.id):
			return ERR_UNKNOWN_MOVE
	for move_id: StringName in moves:
		var status_id: StringName = (moves[move_id] as HllMove).status_id
		if status_id != &"" and not statuses.has(status_id):
			return ERR_UNKNOWN_STATUS
	for combo in combos:
		if combo.status_id != &"" and not statuses.has(combo.status_id):
			return ERR_UNKNOWN_STATUS
		if not moves.has(combo.move_a) or not moves.has(combo.move_b):
			return ERR_UNKNOWN_MOVE
	return &""
