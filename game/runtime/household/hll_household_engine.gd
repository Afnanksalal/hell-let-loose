class_name HllHouseholdEngine
extends HllHouseholdState
## The authoritative household: baby needs, parent routine and suspicion, daytime powers,
## the crib escape and the dawn return (epic #13, issues #4, #24, #25, #26, #27).
##
## Pure and deterministic. It reads no clock and no global random source: time arrives as
## the host's `now_msec`, dice come from `HllHouseRoll` (seed, day, second, salt), and the
## same seed and the same accepted requests give the same state. Time moves in whole
## seconds, so one `advance` of ten seconds equals ten of one.
##
## Trust boundary: a client only names a verb and ids (`handle`). The host supplies the
## actor, the room and the distance it measured, and the clock. Every request is checked
## (shape, ids, phase, room, reach, items, needs, cooldowns) before anything changes, and a
## refusal changes nothing. A repeated request id returns the first answer.
##
## Items belong to `ledger` (an HllItemLedger) and to nothing else (D051).

## A baby walked into a room the host measured. The game turns it into a discovery (D204).
signal room_entered(actor: StringName, room: StringName)


## Prepares a household for `babies` (1 to 6 ids) from a seed. Returns "" or the problem.
func setup(p_seed: int, p_tuning: HllHouseholdTuning, babies: Array[StringName]) -> String:
	_id_pattern = RegEx.create_from_string(ID_PATTERN)
	if p_tuning == null:
		return "tuning is missing"
	var problems := p_tuning.validate()
	if not problems.is_empty():
		return "tuning is not valid: %s" % problems[0]
	if babies.is_empty() or babies.size() > MAX_BABIES:
		return "a household has 1 to %d babies" % MAX_BABIES
	var seen: Array[StringName] = []
	for baby in babies:
		if not _valid_id(String(baby)) or seen.has(baby):
			return "baby ids must be unique lower snake case"
		seen.append(baby)
	var built := HllHouseItems.build(babies)
	if not String(built["problem"]).is_empty():
		return built["problem"]
	tuning = p_tuning
	seed_value = p_seed
	ledger = built["ledger"]
	suspicion = HllSuspicion.new(tuning)
	parent = HllParentRoutine.new(tuning)
	powers = HllPowerBook.new(tuning)
	escape = HllEscape.new(tuning)
	effects = null
	_scenes_seen.clear()
	_babies = babies.duplicate()
	_needs.clear()
	_recent.clear()
	for baby in _babies:
		_needs[baby] = HllBabyNeeds.new(tuning)
		powers.add_actor(baby)
		escape.add_actor(baby)
	phase = Phase.Id.DAY
	day = 0
	second = 0
	dog_friend = false
	cookies_eaten = 0
	night_played = false
	night_outcome = &""
	dawn_finished = false
	watch_until = 0
	watch_bonus = 0
	jar_locked_until = 0
	next_day = _next_day_none()
	_phase_start_msec = 0
	return ""


## Turns on body states from the day's activities (D130 to D139) for every baby. The state is
## the campaign section `effects` (`effects.to_dict()`), which the caller saves and restores.
## Returns "" or the problem.
func enable_effects(catalogue: HllEffectsCatalogue = null) -> String:
	var built := HllEffects.new(catalogue)
	for baby in _babies:
		var problem := built.add_actor(baby)
		if not problem.is_empty():
			return problem
	effects = built
	return ""


## Moves to the next phase. The edge must be one the phase machine allows, and a new day
## must be the old day plus one. `now_msec` is the host clock at the change.
func enter_phase(target: Phase.Id, new_day: int, now_msec: int) -> HllHouseholdResult:
	var allowed: Array = HllPhaseMachine.EDGES.get(phase, [])
	if not allowed.has(target):
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.WRONG_PHASE, "That is not the next phase."
		)
	var expected_day: int = day + 1 if target == Phase.Id.DAY else day
	if new_day != expected_day:
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.INVALID, "That is not the right day."
		)
	if now_msec < _phase_start_msec + second * 1000:
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.BAD_CLOCK, "The clock went backwards."
		)
	var result := HllHouseholdResult.new()
	var from := phase
	if from == Phase.Id.DAWN:
		_finish_dawn(result)
	phase = target
	day = new_day
	second = 0
	_phase_start_msec = now_msec
	match target:
		Phase.Id.DAY:
			_start_day(result)
		Phase.Id.SUNSET:
			_start_sunset(result)
		Phase.Id.NIGHT:
			_start_night(result)
		Phase.Id.DAWN:
			_start_dawn(from, result)
	result.events.append({"type": &"phase", "phase": int(target), "day": day})
	return result


## Brings the household up to the host clock. Never goes backwards and never more than
## `max_advance_seconds` at once. Returns the events of the seconds that passed.
func advance(now_msec: int) -> HllHouseholdResult:
	var result := HllHouseholdResult.new()
	if now_msec < _phase_start_msec:
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.BAD_CLOCK, "The clock went backwards."
		)
	var target: int = (now_msec - _phase_start_msec) / 1000
	if target < second:
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.BAD_CLOCK, "The clock went backwards."
		)
	if target - second > tuning.max_advance_seconds:
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.INVALID, "That is too much time at once."
		)
	while second < target:
		second += 1
		_tick(second, result)
	return result


## Handles one request from a client. `actor`, `room` and `distance` are what the host
## measured; `payload` is untrusted: {"id", "verb"} plus "item", "spot" or "target" as
## the verb needs. Nothing changes unless the whole request is valid.
func handle(
	actor: StringName, now_msec: int, room: StringName, distance: float, payload: Variant
) -> HllHouseholdResult:
	var request := _parse(payload)
	if request.is_empty():
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.INVALID, "That request makes no sense."
		)
	if not _needs.has(actor):
		return HllHouseholdResult.refuse(HllHouseholdResult.Code.UNKNOWN_ACTOR, "Who is that?")
	var request_id: StringName = request["id"]
	var stored := _lookup(actor, request_id)
	if stored != null:
		return stored.copy_as_duplicate()
	if not HllHouseholdTuning.ROOMS.has(room) or not is_finite(distance) or distance < 0.0:
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.INVALID, "That place makes no sense."
		)
	var timed := advance(now_msec)
	if not timed.ok():
		return timed
	_noise_source = actor
	var result := _dispatch(actor, room, distance, request)
	_noise_source = &""
	_note_effects(actor, request, result)
	result.events = timed.events + result.events
	_remember(actor, request_id, result)
	return result


## The host saw the parent notice the baby doing something it should not. Suspicion rises
## with the reason shown. Only the host calls this, never a client.
func report_seen(actor: StringName) -> HllHouseholdResult:
	if not _needs.has(actor) or (phase != Phase.Id.DAY and phase != Phase.Id.SUNSET):
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.NOT_ALLOWED, "Nobody was watching."
		)
	var result := HllHouseholdResult.new()
	_raise(&"seen_mischief", 1.0, result)
	return result


## The host reports where the baby now is. Getting out of the nursery from the floor is
## escaping; coming back during sunset lets the baby help.
func report_room(actor: StringName, room: StringName) -> void:
	if _needs.has(actor) and HllHouseholdTuning.ROOMS.has(room):
		escape.report_room(actor, room, phase)
		note_scene(actor, StringName(HllSceneActivities.ROOM + String(room)))
		room_entered.emit(actor, room)


## Counts a scene for the baby's body states (D204): the activities `HllSceneActivities` lists
## for `key`, once a day for each baby. A household without body states, an unknown baby and a
## scene that counts for nothing change nothing. The events are cures the activity brought.
func note_scene(actor: StringName, key: StringName) -> HllHouseholdResult:
	var result := HllHouseholdResult.new()
	if effects == null or not _needs.has(actor):
		return result
	var token := "%s|%s" % [actor, key]
	if _scenes_seen.has(token):
		return result
	for activity in HllSceneActivities.activities_for(key):
		_scenes_seen[token] = true
		_append_power_events(effects.record(actor, activity, 1).events, result)
	return result


## Records how the night ended. Only during the night or the dawn, and only a known
## outcome; the return at dawn does not depend on it. Returns "" or the problem.
func record_night_outcome(outcome: StringName) -> String:
	if phase != Phase.Id.NIGHT and phase != Phase.Id.DAWN:
		return "There is no night to record."
	if not NIGHT_OUTCOMES.has(outcome):
		return "Unknown outcome."
	night_outcome = outcome
	return ""


## Chooses which powers go into the night. Returns "" or the reason it was refused.
func set_loadout(actor: StringName, ids: Array[StringName]) -> String:
	if phase == Phase.Id.NIGHT or phase == Phase.Id.DAWN:
		return "The night has started."
	return powers.set_loadout(actor, ids)


## Takes in what a story choice changed in the campaign, since `mirror_to` was last called:
## suspicion moves by the difference under the `story_choice` cause, the dog's friendship and
## the cookie count follow the campaign, a vase the story broke is gone, and a flashlight the
## story handed over goes to `actor` when it is still on its shelf and the baby has a free
## hand. Returns the household's answer, with the suspicion change as an event.
func adopt_story(state: CampaignState, actor: StringName) -> HllHouseholdResult:
	var result := HllHouseholdResult.new()
	var wanted: float = float(state.get_q(&"suspicion", suspicion.value))
	if is_finite(wanted) and not is_equal_approx(wanted, suspicion.value):
		var before := tier()
		var entry := suspicion.add_amount(
			&"story_choice", wanted - suspicion.value, day, int(phase)
		)
		result.events.append({"type": &"suspicion", "entry": entry})
		if tier() != before:
			result.events.append(
				{"type": &"tier", "from": before, "to": tier(), "reason": entry["reason"]}
			)
	dog_friend = state.has_flag(&"dog_friend")
	cookies_eaten = maxi(int(state.get_q(&"cookies_eaten", cookies_eaten)), 0)
	if not _needs.has(actor):
		return result
	if state.has_flag(&"vase_broken") and not ledger.is_gone(HllHouseItems.VASE):
		ledger.use(actor, HllHouseItems.VASE, 0.0, phase, StringName("story_vase_%d" % day))
	if (
		state.has_flag(&"has_flashlight")
		and ledger.spot_of(HllHouseItems.FLASHLIGHT) == HllHouseItems.SPOT_SHELF
		and HllHouseItems.carried(ledger, actor) < hold_limit()
	):
		ledger.pick_up(actor, HllHouseItems.FLASHLIGHT, 0.0, StringName("story_light_%d" % day))
	return result


func _tick(now: int, result: HllHouseholdResult) -> void:
	match phase:
		Phase.Id.DAY, Phase.Id.SUNSET:
			_tick_home(now, result)
		Phase.Id.DAWN:
			_tick_dawn(now, result)


func _tick_home(now: int, result: HllHouseholdResult) -> void:
	for index in _babies.size():
		var baby := _babies[index]
		var needs: HllBabyNeeds = _needs[baby]
		needs.tick(now)
		var roll := HllHouseRoll.roll(seed_value, day, now + int(phase) * 100000, index + 1)
		if effects != null:
			roll /= float(effects.modifiers(baby)["cry"])
			_drain_for_effects(baby, needs)
		if needs.cry_now(roll, now):
			_cry(baby, needs, result)
	var missing := HllHouseItems.missing(ledger)
	for item in parent.notice(missing, phase, now, tier()):
		result.events.append({"type": &"noticed", "item": item})
		_raise(&"missing_item", 1.0, result)
	var calm := suspicion.calm_tick(day, int(phase), _extra_decay())
	if not calm.is_empty():
		result.events.append({"type": &"suspicion", "entry": calm})
	if phase == Phase.Id.SUNSET:
		_sunset_checks(now, result)


func _extra_decay() -> float:
	var extra := 0.0
	for baby in _babies:
		if _needs[baby].state_of(HllHouseholdTuning.NEED_COMFORT) == HllBabyNeeds.STATE_GOOD:
			extra += tuning.comforted_decay_bonus / float(_babies.size())
	return extra * (life.calm_scale if life != null else 1.0)


func _cry(baby: StringName, needs: HllBabyNeeds, result: HllHouseholdResult) -> void:
	var low := needs.low_needs()
	result.events.append({"type": &"cry", "actor": baby, "needs": low})
	var loudness := tuning.cry_loudness * (life.cry_scale if life != null else 1.0)
	_noise_source = baby
	var heard := _noise(&"nursery", loudness, &"noise_cry", result)
	_noise_source = &""
	_note_activity(baby, HllEffectActivity.VERB_CRY, &"", result)
	if heard and phase == Phase.Id.DAY:
		var amount: float = tuning.need_restore.get(&"parent_soothe", 0.0)
		var soothed: StringName = needs.lowest_need()
		needs.levels[soothed] = HllHouseholdTuning.quantize(
			minf(needs.levels[soothed] + amount, 1.0)
		)
		result.events.append({"type": &"soothed", "actor": baby, "need": soothed})


func _sunset_checks(now: int, result: HllHouseholdResult) -> void:
	var interval: int = int(tuning.tier_info(tier())["check_interval_sec"])
	if interval <= 0:
		escape.next_check = -1
		return
	if escape.next_check < 0:
		escape.next_check = now + interval
		return
	if now < escape.next_check or parent.investigating(now):
		return
	escape.next_check = now + interval
	var decoys := _decoys()
	var events := escape.parent_check(decoys)
	result.events.append({"type": &"check", "second": now})
	for event in events:
		var kind: StringName = event["kind"]
		var stage_event := {"type": &"stage", "actor": event["actor"], "kind": kind}
		result.events.append(stage_event)
		match kind:
			&"seen_escaping":
				_raise(&"seen_escaping", 1.0, result)
			&"empty_crib":
				_raise(&"empty_crib", 1.0, result)


func _decoys() -> Array[StringName]:
	var out: Array[StringName] = []
	for baby in _babies:
		var blanket := HllHouseItems.blanket_of(baby)
		if ledger.spot_of(blanket) == HllHouseItems.crib_spot(baby):
			out.append(baby)
	return out


func _tick_dawn(now: int, result: HllHouseholdResult) -> void:
	if not escape.wake_done and now >= escape.wake_second and not parent.investigating(now):
		escape.wake_check()
		result.events.append({"type": &"check", "second": now, "wake": true})
	if now >= tuning.dawn_seconds and not dawn_finished:
		for late in escape.close_dawn():
			result.events.append({"type": &"dawn_result", "result": late})
		_finish_dawn(result)


func _start_day(result: HllHouseholdResult) -> void:
	_scenes_seen.clear()
	var carried := suspicion.carry_to_new_day(day)
	result.events.append({"type": &"suspicion", "entry": carried})
	parent.reset()
	parent.keep_only(HllHouseItems.missing(ledger))
	night_played = false
	dawn_finished = false
	watch_bonus = int(next_day.get("tier_bonus", 0))
	watch_until = int(next_day.get("watch_seconds", 0))
	jar_locked_until = int(next_day.get("jar_lock_seconds", 0))
	var rest_start: float = float(next_day.get("rest_start", -1.0))
	for baby in _babies:
		var overrides: Dictionary = {}
		if rest_start >= 0.0:
			overrides[HllHouseholdTuning.NEED_REST] = rest_start
		_needs[baby].reset_for_day(overrides)
	_restock()
	if next_day.get("kind", NEXT_NONE) != NEXT_NONE:
		result.events.append({"type": &"next_day", "next": next_day.duplicate()})
	escape.dawn_results.clear()


func _start_sunset(result: HllHouseholdResult) -> void:
	if effects != null:
		_append_power_events(effects.settle(seed_value, day).events, result)
	parent.reset()
	escape.begin_sunset(int(tuning.tier_info(tier())["check_interval_sec"]))
	result.events.append({"type": &"supervision", "info": supervision()})


func _start_night(result: HllHouseholdResult) -> void:
	night_played = true
	night_outcome = &""
	parent.reset()
	for baby in _babies:
		powers.lock(baby)
		result.events.append(
			{"type": &"loadout", "actor": baby, "powers": powers.bonus(baby).power_ids}
		)


func _start_dawn(from: Phase.Id, result: HllHouseholdResult) -> void:
	dawn_finished = false
	parent.reset()
	if from == Phase.Id.SUNSET:
		night_played = false
		powers.unlock_all()
		escape.put_all_in_crib()
		_raise(&"seen_escaping", 1.0, result)
		_append_power_events(powers.reset_on(&"caught_sunset"), result)
		if effects != null:
			_append_power_events(effects.reset_on(&"caught_sunset").events, result)
	else:
		_append_power_events(powers.night_passed(), result)
		if effects != null:
			_append_power_events(effects.night_passed().events, result)
	var wake: int = maxi(
		tuning.wake_seconds - tuning.alarm_wake_penalty_seconds * escape.alarmed.size(), 5
	)
	escape.begin_dawn(wake)
	if escape.dawn_resolved():
		_finish_dawn(result)


func _finish_dawn(result: HllHouseholdResult) -> void:
	if dawn_finished:
		return
	dawn_finished = true
	var clean := 0
	var detected := 0
	var late := 0
	for entry in escape.dawn_results:
		match entry["result"]:
			&"clean":
				clean += 1
			&"detected":
				detected += 1
			&"late":
				late += 1
		if entry["result"] != &"stayed_in":
			result.events.append({"type": &"dawn_result", "result": entry})
	if detected + late > 0:
		_raise(&"detected_return", float(detected + late), result)
		if late > 0:
			_raise(&"late_return", float(late), result)
		_append_power_events(powers.reset_on(&"detected_return"), result)
		if effects != null:
			_append_power_events(effects.reset_on(&"detected_return").events, result)
		next_day = _next_day_detected()
	elif clean > 0:
		_raise(&"clean_return", 1.0, result)
		next_day = _next_day_clean()
	else:
		next_day = _next_day_none()
		next_day["kind"] = NEXT_STAYED
		next_day["headline"] = tuning.next_day_text.get(NEXT_STAYED, "")
	result.events.append({"type": &"next_day", "next": next_day.duplicate()})


## Counts what an accepted request meant for the baby's body states, during the day and
## the sunset. The cures an activity brings are events of the request.
func _note_effects(actor: StringName, request: Dictionary, result: HllHouseholdResult) -> void:
	if effects == null or not result.ok():
		return
	var item: StringName = request["item"]
	var kind: StringName = ledger.kind_of(item) if ledger.has_item(item) else &""
	_note_activity(actor, request["verb"], kind, result)


func _note_activity(
	actor: StringName, verb: StringName, kind: StringName, result: HllHouseholdResult
) -> void:
	if effects == null or (phase != Phase.Id.DAY and phase != Phase.Id.SUNSET):
		return
	_append_power_events(effects.record_verb(actor, verb, kind).events, result)


## Body states change how fast a baby's needs fall.
func _drain_for_effects(baby: StringName, needs: HllBabyNeeds) -> void:
	var drain: Dictionary = effects.modifiers(baby)["drain"]
	for need in HllHouseholdTuning.NEEDS:
		var extra: float = float(drain[need]) / 60.0
		if extra != 0.0:
			needs.levels[need] = HllHouseholdTuning.quantize(
				clampf(needs.levels[need] - extra, 0.0, 1.0)
			)


func _next_day_none() -> Dictionary:
	return {
		"kind": NEXT_NONE,
		"tier_bonus": 0,
		"watch_seconds": 0,
		"jar_lock_seconds": 0,
		"rest_start": -1.0,
		"headline": "",
	}


func _next_day_detected() -> Dictionary:
	var out := _next_day_none()
	out["kind"] = NEXT_DETECTED
	out["tier_bonus"] = tuning.detected_tier_bonus
	out["watch_seconds"] = tuning.detected_watch_seconds
	out["jar_lock_seconds"] = tuning.detected_jar_lock_seconds
	out["rest_start"] = tuning.detected_rest_start
	out["headline"] = tuning.next_day_text.get(NEXT_DETECTED, "")
	return out


func _next_day_clean() -> Dictionary:
	var out := _next_day_none()
	out["kind"] = NEXT_CLEAN
	out["rest_start"] = tuning.clean_rest_start
	out["headline"] = tuning.next_day_text.get(NEXT_CLEAN, "")
	return out


## Refills the cookie jar and the toy chest for a new day. Items used up stay gone from
## the world, so the ledger is compacted first to keep it small.
func _restock() -> void:
	var saved := ledger.to_dict()
	var kept: Dictionary = {}
	for item_name: String in saved["items"]:
		if saved["items"][item_name]["place"] != HllItemLedger.GONE:
			kept[item_name] = saved["items"][item_name]
	ledger.restore({"items": kept})
	_top_up(HllHouseItems.COOKIE, HllHouseItems.SPOT_JAR, HllHouseItems.COOKIES_IN_JAR)
	_top_up(HllHouseItems.TOY, HllHouseItems.SPOT_CHEST, HllHouseItems.TOYS_IN_CHEST)


func _top_up(kind: StringName, spot: StringName, count: int) -> void:
	var have := 0
	for item in ledger.items_at(spot):
		if ledger.kind_of(item) == kind:
			have += 1
	var n := 0
	while have < count:
		n += 1
		var item := StringName("%s_d%d_%d" % [kind, day, n])
		if ledger.has_item(item):
			continue
		if not ledger.add_item(item, kind, spot).is_empty():
			return
		have += 1


## The request as ids, or an empty dictionary when any part of it is malformed.
func _parse(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return {}
	var data: Dictionary = payload
	for key: Variant in data:
		if not key is String or not REQUEST_FIELDS.has(key):
			return {}
	var request_id: Variant = data.get("id")
	var verb: Variant = data.get("verb")
	var well_formed: bool = (
		request_id is String
		and not (request_id as String).is_empty()
		and (request_id as String).length() <= MAX_ID_LENGTH
		and verb is String
		and VERBS.has(StringName(verb as String))
	)
	if not well_formed:
		return {}
	var out: Dictionary = {
		"id": StringName(request_id as String), "verb": StringName(verb as String)
	}
	for field in ["item", "spot", "target"]:
		var raw: Variant = data.get(field, "")
		if not raw is String or ((raw as String) != "" and not _valid_id(raw as String)):
			return {}
		out[field] = StringName(raw as String)
	return out


func _dispatch(
	actor: StringName, room: StringName, distance: float, request: Dictionary
) -> HllHouseholdResult:
	var verb: StringName = request["verb"]
	var allowed: Array = VERB_PHASES[verb]
	if not allowed.has(phase):
		return HllHouseholdResult.refuse(
			HllHouseholdResult.Code.WRONG_PHASE, "Not something to do at this time of day."
		)
	var needs: HllBabyNeeds = _needs[actor]
	if needs.is_napping(second) and verb != &"unhide":
		return HllHouseholdResult.refuse(HllHouseholdResult.Code.BUSY, "Fast asleep.")
	# Every verb in VERBS has a `_verb_<verb>` handler taking the same four arguments.
	var handler := Callable(self, "_verb_%s" % verb)
	var result: HllHouseholdResult = handler.call(actor, room, distance, request)
	return result


func _verb_take(
	actor: StringName, room: StringName, distance: float, request: Dictionary
) -> HllHouseholdResult:
	var item: StringName = request["item"]
	if not ledger.has_item(item):
		return _refused(HllHouseholdResult.Code.INVALID, "There is no such thing.")
	var where := ledger.spot_of(item)
	if where != &"" and HllHouseItems.SPOT_ROOMS.get(where, &"") != room and not _is_crib(where):
		return _refused(HllHouseholdResult.Code.TOO_FAR, "That is in another room.")
	if (
		ledger.kind_of(item) == HllHouseItems.COOKIE
		and phase == Phase.Id.DAY
		and second < jar_locked_until
	):
		return _refused(
			HllHouseholdResult.Code.LOCKED, "The cookie jar is on the high shelf today."
		)
	if ledger.holder_of(item) != actor and HllHouseItems.carried(ledger, actor) >= hold_limit():
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, "Your hands are full.")
	var answer := ledger.pick_up(actor, item, distance, request["id"])
	return _from_ledger(answer, "You pick it up.")


func _verb_drop(
	actor: StringName, room: StringName, _distance: float, request: Dictionary
) -> HllHouseholdResult:
	var item: StringName = request["item"]
	var spot: StringName = request["spot"]
	if not ledger.has_item(item) or ledger.holder_of(item) != actor:
		return _refused(HllHouseholdResult.Code.NOT_HELD, "You are not holding that.")
	var home := HllHouseItems.home_spot(ledger.kind_of(item))
	if not HllHouseItems.is_drop_spot(spot, actor) and spot != home:
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, "You cannot leave it there.")
	if HllHouseItems.SPOT_ROOMS.get(spot, &"") != room and spot != HllHouseItems.crib_spot(actor):
		return _refused(HllHouseholdResult.Code.TOO_FAR, "That is in another room.")
	if spot == HllHouseItems.crib_spot(actor) and room != &"nursery":
		return _refused(HllHouseholdResult.Code.TOO_FAR, "That is in another room.")
	var answer := ledger.put_down(actor, item, spot, request["id"])
	var result := _from_ledger(answer, "You put it down.")
	if result.ok() and spot == home and parent.noticed.has(item):
		parent.forget(item)
		_raise(&"put_back", 1.0, result)
	return result


func _verb_eat(
	actor: StringName, _room: StringName, _distance: float, request: Dictionary
) -> HllHouseholdResult:
	var item: StringName = request["item"]
	if ledger.kind_of(item) != HllHouseItems.COOKIE:
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, "That is not for eating.")
	var answer := ledger.use(actor, item, 0.0, phase, request["id"])
	var result := _from_ledger(answer, "NOM!")
	if not result.ok():
		return result
	cookies_eaten += 1
	_restore(actor, HllHouseholdTuning.NEED_HUNGER, &"cookie", result)
	_append_power_events(powers.notify(actor, &"ate_cookie"), result)
	return result


func _verb_feed_dog(
	actor: StringName, room: StringName, distance: float, request: Dictionary
) -> HllHouseholdResult:
	var item: StringName = request["item"]
	if ledger.kind_of(item) != HllHouseItems.COOKIE:
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, "The dog wants a cookie.")
	if room != &"hall" or distance > tuning.dog_reach:
		return _refused(HllHouseholdResult.Code.TOO_FAR, "The dog is not here.")
	var answer := ledger.use(actor, item, 0.0, phase, request["id"])
	var result := _from_ledger(answer, "Best friends forever.")
	if not result.ok():
		return result
	dog_friend = true
	_append_power_events(powers.notify(actor, &"fed_dog"), result)
	return result


func _verb_feed(
	actor: StringName, room: StringName, distance: float, request: Dictionary
) -> HllHouseholdResult:
	var needs: HllBabyNeeds = _needs[actor]
	if room != &"kitchen":
		return _refused(HllHouseholdResult.Code.TOO_FAR, "The bottle is in the kitchen.")
	if not needs.wants(HllHouseholdTuning.NEED_HUNGER):
		return _refused(HllHouseholdResult.Code.NOT_NEEDED, "Not hungry right now.")
	var left := needs.cooldown_left(&"bottle", second)
	if left > 0:
		return _refused(HllHouseholdResult.Code.COOLDOWN, "Wait %d more seconds." % left)
	var answer := ledger.use(actor, HllHouseItems.BOTTLE, distance, phase, request["id"])
	var result := _from_ledger(answer, "Glug glug.")
	if result.ok():
		_restore(actor, HllHouseholdTuning.NEED_HUNGER, &"bottle", result)
	return result


func _verb_hug(
	actor: StringName, _room: StringName, _distance: float, request: Dictionary
) -> HllHouseholdResult:
	var needs: HllBabyNeeds = _needs[actor]
	var blanket := HllHouseItems.blanket_of(actor)
	if not needs.wants(HllHouseholdTuning.NEED_COMFORT):
		return _refused(HllHouseholdResult.Code.NOT_NEEDED, "Already snug.")
	var left := needs.cooldown_left(&"blanket", second)
	if left > 0:
		return _refused(HllHouseholdResult.Code.COOLDOWN, "Wait %d more seconds." % left)
	var answer := ledger.use(actor, blanket, 0.0, phase, request["id"])
	var result := _from_ledger(answer, "So soft.")
	if not result.ok():
		return result
	_restore(actor, HllHouseholdTuning.NEED_COMFORT, &"blanket", result)
	_append_power_events(powers.notify(actor, &"comforted"), result)
	return result


func _verb_pet_dog(
	actor: StringName, room: StringName, distance: float, _request: Dictionary
) -> HllHouseholdResult:
	var needs: HllBabyNeeds = _needs[actor]
	if not dog_friend:
		return _refused(
			HllHouseholdResult.Code.NOT_ALLOWED, "The dog does not know you well enough."
		)
	if room != &"hall" or distance > tuning.dog_reach:
		return _refused(HllHouseholdResult.Code.TOO_FAR, "The dog is not here.")
	if not needs.wants(HllHouseholdTuning.NEED_COMFORT):
		return _refused(HllHouseholdResult.Code.NOT_NEEDED, "Already snug.")
	var left := needs.cooldown_left(&"dog_pet", second)
	if left > 0:
		return _refused(HllHouseholdResult.Code.COOLDOWN, "Wait %d more seconds." % left)
	var result := HllHouseholdResult.new()
	result.reason = "The dog licks your whole face."
	_restore(actor, HllHouseholdTuning.NEED_COMFORT, &"dog_pet", result)
	return result


func _verb_nap(
	actor: StringName, room: StringName, distance: float, _request: Dictionary
) -> HllHouseholdResult:
	var needs: HllBabyNeeds = _needs[actor]
	if room != &"nursery" or distance > tuning.crib_reach:
		return _refused(HllHouseholdResult.Code.TOO_FAR, "Naps happen in the crib.")
	if not needs.wants(HllHouseholdTuning.NEED_REST):
		return _refused(HllHouseholdResult.Code.NOT_NEEDED, "Not sleepy.")
	var left := needs.cooldown_left(&"nap", second)
	if left > 0:
		return _refused(HllHouseholdResult.Code.COOLDOWN, "Wait %d more seconds." % left)
	var result := HllHouseholdResult.new()
	result.reason = "Nap time."
	_restore(actor, HllHouseholdTuning.NEED_REST, &"nap", result)
	needs.start_nap(second)
	_raise(&"nap_relief", 1.0, result)
	return result


func _verb_break_vase(
	actor: StringName, room: StringName, distance: float, request: Dictionary
) -> HllHouseholdResult:
	if room != &"hall":
		return _refused(HllHouseholdResult.Code.TOO_FAR, "The vase is in the hall.")
	var answer := ledger.use(actor, HllHouseItems.VASE, distance, phase, request["id"])
	var result := _from_ledger(answer, "CRASH!")
	if not result.ok():
		return result
	_noise(&"hall", 1.0, &"noise_crash", result)
	return result


func _verb_climb(
	actor: StringName, room: StringName, _distance: float, _request: Dictionary
) -> HllHouseholdResult:
	if room != &"nursery":
		return _refused(HllHouseholdResult.Code.TOO_FAR, "Climbing happens at the crib.")
	var problem := escape.climb(actor, second)
	if not problem.is_empty():
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, problem)
	var result := HllHouseholdResult.new()
	result.events.append({"type": &"stage", "actor": actor, "stage": int(escape.stage_of(actor))})
	_noise(&"nursery", tuning.climb_loudness, &"noise_climb", result)
	return result


func _verb_assist(
	actor: StringName, room: StringName, distance: float, request: Dictionary
) -> HllHouseholdResult:
	var target: StringName = request["target"]
	if not _needs.has(target):
		return _refused(HllHouseholdResult.Code.UNKNOWN_ACTOR, "Help whom?")
	if room != &"nursery" or distance > tuning.assist_reach:
		return _refused(HllHouseholdResult.Code.TOO_FAR, "Too far away to help.")
	var problem := escape.assist(actor, target, second)
	if not problem.is_empty():
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, problem)
	var result := HllHouseholdResult.new()
	result.reason = "A helping hand."
	result.events.append({"type": &"stage", "actor": target, "stage": int(escape.stage_of(target))})
	return result


func _verb_hide(
	actor: StringName, room: StringName, distance: float, _request: Dictionary
) -> HllHouseholdResult:
	return _hide(actor, room, distance, true)


func _verb_unhide(
	actor: StringName, room: StringName, distance: float, _request: Dictionary
) -> HllHouseholdResult:
	return _hide(actor, room, distance, false)


func _hide(
	actor: StringName, room: StringName, distance: float, going_in: bool
) -> HllHouseholdResult:
	if room != &"nursery" or distance > tuning.chest_reach:
		return _refused(HllHouseholdResult.Code.TOO_FAR, "The toy chest is not close enough.")
	var problem := escape.hide(actor) if going_in else escape.unhide(actor)
	if not problem.is_empty():
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, problem)
	var result := HllHouseholdResult.new()
	result.reason = "Shh..." if going_in else "Boo!"
	result.events.append({"type": &"stage", "actor": actor, "stage": int(escape.stage_of(actor))})
	return result


func _verb_distract(
	actor: StringName, room: StringName, _distance: float, request: Dictionary
) -> HllHouseholdResult:
	var item: StringName = request["item"]
	if ledger.kind_of(item) != HllHouseItems.TOY:
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, "That makes no noise.")
	var answer := ledger.use(actor, item, 0.0, phase, request["id"])
	var result := _from_ledger(answer, "Clatter!")
	if result.ok():
		_noise(room, tuning.toy_loudness, &"noise_toy", result)
	return result


func _verb_return_home(
	actor: StringName, room: StringName, distance: float, _request: Dictionary
) -> HllHouseholdResult:
	if room != &"nursery" or distance > tuning.crib_reach:
		return _refused(HllHouseholdResult.Code.TOO_FAR, "That is not the crib.")
	var outcome := escape.return_home(actor, second)
	if outcome.is_empty():
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, "Not out of the crib.")
	var result := HllHouseholdResult.new()
	result.reason = String(outcome["why"])
	result.events.append({"type": &"dawn_result", "result": outcome})
	if escape.dawn_resolved():
		_finish_dawn(result)
	return result


## The household of a game that has not started: what a version 2 save is given when it
## is upgraded. Valid against `save_schema`.
static func fresh_save(babies: Array[StringName] = [&"baby_1"]) -> Dictionary:
	var engine := HllHouseholdEngine.new()
	var problem := engine.setup(0, HllHouseholdTuning.load_default(), babies)
	assert(problem.is_empty(), problem)
	return engine.to_dict()


## Replaces the whole household from saved data and the saved ledger. Both are untrusted:
## the data must fit `save_schema`, name the same babies as this household, and agree with
## the ledger. Returns "" or the problem; nothing changes on a problem. Call `rebase_clock`
## afterwards so time carries on from the saved second.
func restore(data: Variant, items: Variant) -> String:
	if not data is Dictionary:
		return "household is not a dictionary"
	var saved: Dictionary = data
	var problem := HllSchema.validate(saved, save_schema())
	if not problem.is_empty():
		return problem
	var names: Array[StringName] = []
	for text: String in saved["babies"]:
		names.append(StringName(text))
	problem = _babies_problem(names, saved["needs"])
	if not problem.is_empty():
		return problem
	# Validate every part on scratch copies first, then commit.
	var probe := HllHouseholdEngine.new()
	problem = probe.setup(int(saved["seed"]), tuning, names)
	if problem.is_empty():
		problem = probe._load_parts(saved, items)
	if not problem.is_empty():
		return problem
	_adopt(probe)
	return ""


## Why saved babies cannot be this household's, or "".
func _babies_problem(names: Array[StringName], needs: Dictionary) -> String:
	var theirs := names.duplicate()
	var ours := _babies.duplicate()
	theirs.sort()
	ours.sort()
	if theirs != ours:
		return "the saved babies are not these babies"
	if needs.size() != names.size():
		return "needs do not match the babies"
	return ""


## Takes every part of a household that was checked in full.
func _adopt(probe: HllHouseholdEngine) -> void:
	seed_value = probe.seed_value
	phase = probe.phase
	day = probe.day
	second = probe.second
	dog_friend = probe.dog_friend
	cookies_eaten = probe.cookies_eaten
	night_played = probe.night_played
	night_outcome = probe.night_outcome
	dawn_finished = probe.dawn_finished
	watch_until = probe.watch_until
	watch_bonus = probe.watch_bonus
	jar_locked_until = probe.jar_locked_until
	next_day = probe.next_day
	ledger = probe.ledger
	suspicion = probe.suspicion
	parent = probe.parent
	powers = probe.powers
	escape = probe.escape
	_needs = probe._needs
	_babies = probe._babies
	_recent.clear()


func _load_parts(saved: Dictionary, items: Variant) -> String:
	var problem := _load_items(items)
	if not problem.is_empty():
		return "items: %s" % problem
	for baby in _babies:
		problem = _needs[baby].restore_dict(saved["needs"].get(String(baby), {}))
		if not problem.is_empty():
			return "needs: %s" % problem
	problem = suspicion.restore(saved["suspicion"])
	if problem.is_empty():
		problem = parent.restore(saved["parent"])
	if problem.is_empty():
		problem = powers.restore(saved["powers"])
	if problem.is_empty():
		problem = escape.restore(saved["escape"])
	if not problem.is_empty():
		return problem
	phase = int(saved["phase"]) as Phase.Id
	day = int(saved["day"])
	second = int(saved["second"])
	dog_friend = bool(saved["dog_friend"])
	cookies_eaten = int(saved["cookies_eaten"])
	night_played = bool(saved["night_played"])
	night_outcome = StringName(saved["night_outcome"])
	if night_outcome != &"" and not NIGHT_OUTCOMES.has(night_outcome):
		return "night_outcome is not an outcome"
	dawn_finished = bool(saved["dawn_finished"])
	watch_until = int(saved["watch_until"])
	watch_bonus = int(saved["watch_bonus"])
	jar_locked_until = int(saved["jar_locked_until"])
	next_day = _clean_next_day(saved["next_day"])
	return ""


## Restores the household ledger from saved items. Returns "" or the problem.
func _load_items(items: Variant) -> String:
	if not items is Dictionary or not (items as Dictionary).get("items") is Dictionary:
		return "there is no household ledger"
	if not ((items as Dictionary)["items"] as Dictionary).has(String(HllHouseItems.BOTTLE)):
		return "these are not the household items"
	var problem := ledger.restore(items)
	if problem.is_empty():
		problem = ledger.release_absent(HllHouseItems.SPOT_FLOOR)
	return problem


func _clean_next_day(saved: Dictionary) -> Dictionary:
	var out := _next_day_none()
	out["kind"] = StringName(saved["kind"])
	out["tier_bonus"] = int(saved["tier_bonus"])
	out["watch_seconds"] = int(saved["watch_seconds"])
	out["jar_lock_seconds"] = int(saved["jar_lock_seconds"])
	out["rest_start"] = float(saved["rest_start"])
	out["headline"] = String(saved["headline"])
	return out
