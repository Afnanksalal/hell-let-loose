class_name HllHouseholdEngine
extends RefCounted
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

const MAX_BABIES: int = 6
const SAVE_VERSION: int = 1
const MAX_ID_LENGTH: int = 64
const RECENT_LIMIT: int = 64
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const VERBS: Array[StringName] = [
	&"take",
	&"drop",
	&"eat",
	&"feed_dog",
	&"feed",
	&"hug",
	&"pet_dog",
	&"nap",
	&"break_vase",
	&"climb",
	&"assist",
	&"hide",
	&"unhide",
	&"distract",
	&"return_home",
]
## verb -> the phases it can be used in.
const VERB_PHASES: Dictionary = {
	&"take": [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.DAWN],
	&"drop": [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.DAWN],
	&"eat": [Phase.Id.DAY],
	&"feed_dog": [Phase.Id.DAY],
	&"feed": [Phase.Id.DAY, Phase.Id.SUNSET],
	&"hug": [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.DAWN],
	&"pet_dog": [Phase.Id.DAY],
	&"nap": [Phase.Id.DAY],
	&"break_vase": [Phase.Id.DAY],
	&"climb": [Phase.Id.SUNSET],
	&"assist": [Phase.Id.SUNSET],
	&"hide": [Phase.Id.SUNSET],
	&"unhide": [Phase.Id.SUNSET],
	&"distract": [Phase.Id.SUNSET, Phase.Id.DAWN],
	&"return_home": [Phase.Id.DAWN],
}
const NIGHT_OUTCOMES: Array[StringName] = [&"won", &"lost", &"abandoned"]
const MALFORMED_LEDGER_CODES: Array[HllItemLedger.Code] = [
	HllItemLedger.Code.UNKNOWN_ACTOR,
	HllItemLedger.Code.UNKNOWN_ITEM,
	HllItemLedger.Code.UNKNOWN_SPOT,
	HllItemLedger.Code.INVALID,
]
const NEXT_NONE: StringName = &"none"
const NEXT_CLEAN: StringName = &"clean"
const NEXT_DETECTED: StringName = &"detected"
const NEXT_STAYED: StringName = &"stayed"

var tuning: HllHouseholdTuning
var seed_value: int = 0
var phase: Phase.Id = Phase.Id.DAY
var day: int = 0
## Whole seconds since the current phase began.
var second: int = 0
var ledger: HllItemLedger
var suspicion: HllSuspicion
var parent: HllParentRoutine
var powers: HllPowerBook
var escape: HllEscape
var dog_friend: bool = false
var cookies_eaten: int = 0
## Set when the night phase was played, so its powers spend a night at dawn.
var night_played: bool = false
## How the night ended (&"won", &"lost" or &"abandoned"), recorded by the host from the
## battle. The dawn return plays the same whichever it was.
var night_outcome: StringName = &""
## Pending consequence of the last dawn, applied when the next day starts.
var next_day: Dictionary = {}
## While `second` is below this on a day, the household watches one tier closer.
var watch_until: int = 0
var watch_bonus: int = 0
## While `second` is below this the cookie jar is out of reach.
var jar_locked_until: int = 0
var dawn_finished: bool = false

var _babies: Array[StringName] = []
var _needs: Dictionary[StringName, HllBabyNeeds] = {}
var _phase_start_msec: int = 0
var _recent: Dictionary[StringName, Array] = {}
var _id_pattern: RegEx

# --- setup ------------------------------------------------------------------------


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


func babies() -> Array[StringName]:
	return _babies.duplicate()


func needs_of(baby: StringName) -> HllBabyNeeds:
	return _needs.get(baby)


## Tells the engine what the host clock reads now for the phase's current second. Call it
## after loading a save, so time carries on from where it stopped.
func rebase_clock(now_msec: int) -> void:
	_phase_start_msec = now_msec - second * 1000


# --- phases -----------------------------------------------------------------------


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


# --- time -------------------------------------------------------------------------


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


# --- requests ---------------------------------------------------------------------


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
	var result := _dispatch(actor, room, distance, request)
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


# --- reading ----------------------------------------------------------------------


## The supervision tier now, including a close watch carried over from last night.
func tier() -> int:
	var base: int = suspicion.tier()
	if phase == Phase.Id.DAY and second < watch_until:
		base += watch_bonus
	return clampi(base, 0, tuning.tier_count() - 1)


## What the household is doing about the baby, and why.
func supervision() -> Dictionary:
	var current := tier()
	var info: Dictionary = tuning.tier_info(current)
	return {
		"tier": current,
		"label": info["label"],
		"summary": info["summary"],
		"parent_room": parent.room_at(phase, second, current),
		"activity": parent.activity_at(phase, second, current),
		"monitor": bool(info["monitor"]) and phase != Phase.Id.DAY,
		"check_interval": int(info["check_interval_sec"]),
		"parent_speed": float(info["parent_speed"]),
		"view_mult": float(info["view_mult"]),
		"suspicion": suspicion.value,
		"close_watch": phase == Phase.Id.DAY and second < watch_until,
	}


## Plain sentences explaining the supervision and the latest changes to it.
func explain() -> Array[String]:
	var lines: Array[String] = []
	var info := supervision()
	lines.append("%s: %s" % [info["label"], info["summary"]])
	if bool(info["close_watch"]):
		lines.append(String(next_day_note()))
	var causes: Array[Dictionary] = []
	for entry in suspicion.recent(HllSuspicion.LOG_LIMIT):
		if entry["cause"] != &"calm_decay" and float(entry["delta"]) != 0.0:
			causes.append(entry)
	for entry in causes.slice(maxi(causes.size() - 5, 0)):
		lines.append(String(entry["reason"]))
	if (
		not suspicion.log.is_empty()
		and suspicion.log[suspicion.log.size() - 1]["cause"] == &"calm_decay"
	):
		lines.append("Quiet time is slowly easing the worry.")
	return lines


func next_day_note() -> String:
	return String(next_day.get("headline", ""))


## What the player sees of a baby's needs.
func needs_report(baby: StringName) -> Array[Dictionary]:
	return _needs[baby].report() if _needs.has(baby) else []


## A participant ready for the battle engine: the baby's powers and the preparation from
## its needs applied. The input is not changed. Uses only the battle engine's public
## participant and the move table the caller already passes to it.
func battle_participant(
	seat: HllBattleParticipant, known_moves: Dictionary
) -> HllBattleParticipant:
	var extra := 0
	if _needs.has(seat.id):
		extra = _needs[seat.id].hp_delta()
	return HllPowerBook.apply_to(seat, powers.bonus(seat.id), known_moves, extra)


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
		and HllHouseItems.carried(ledger, actor) < HllHouseItems.HOLD_LIMIT
	):
		ledger.pick_up(actor, HllHouseItems.FLASHLIGHT, 0.0, StringName("story_light_%d" % day))
	return result


## Writes the household's facts into the campaign, where the story and the loop rules read
## them: suspicion, the dog, the vase, the cookies eaten and whether a baby holds the light.
func mirror_to(state: CampaignState) -> void:
	state.set_q(&"suspicion", suspicion.value)
	state.set_q(&"dog_friend", dog_friend)
	state.set_q(&"vase_broken", ledger.is_gone(&"vase"))
	state.set_q(&"cookies_eaten", cookies_eaten)
	var has_light := false
	for baby in _babies:
		has_light = has_light or ledger.held_by(baby).has(&"flashlight")
	state.set_q(&"has_flashlight", has_light)


# --- internals: time --------------------------------------------------------------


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
	return extra


func _cry(baby: StringName, needs: HllBabyNeeds, result: HllHouseholdResult) -> void:
	var low := needs.low_needs()
	result.events.append({"type": &"cry", "actor": baby, "needs": low})
	var heard := _noise(&"nursery", tuning.cry_loudness, &"noise_cry", result)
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


# --- internals: phase starts ------------------------------------------------------


func _start_day(result: HllHouseholdResult) -> void:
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
	else:
		_append_power_events(powers.night_passed(), result)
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
		next_day = _next_day_detected()
	elif clean > 0:
		_raise(&"clean_return", 1.0, result)
		next_day = _next_day_clean()
	else:
		next_day = _next_day_none()
		next_day["kind"] = NEXT_STAYED
		next_day["headline"] = tuning.next_day_text.get(NEXT_STAYED, "")
	result.events.append({"type": &"next_day", "next": next_day.duplicate()})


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


# --- internals: requests ----------------------------------------------------------


func _parse(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return {}
	var data: Dictionary = payload
	for key: Variant in data:
		if not key is String or not ["id", "verb", "item", "spot", "target"].has(key):
			return {}
	var request_id: Variant = data.get("id")
	if not request_id is String or (request_id as String).is_empty():
		return {}
	if (request_id as String).length() > MAX_ID_LENGTH:
		return {}
	var verb: Variant = data.get("verb")
	if not verb is String or not VERBS.has(StringName(verb as String)):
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
	match verb:
		&"take":
			return _take(actor, room, distance, request)
		&"drop":
			return _drop(actor, room, request)
		&"eat":
			return _eat(actor, request)
		&"feed_dog":
			return _feed_dog(actor, room, distance, request)
		&"feed":
			return _feed(actor, room, distance, request)
		&"hug":
			return _hug(actor, request)
		&"pet_dog":
			return _pet_dog(actor, room, distance, request)
		&"nap":
			return _nap(actor, room, distance)
		&"break_vase":
			return _break_vase(actor, room, distance, request)
		&"climb":
			return _climb(actor, room)
		&"assist":
			return _assist(actor, room, distance, request)
		&"hide", &"unhide":
			return _hide(actor, room, distance, verb == &"hide")
		&"distract":
			return _distract(actor, room, request)
		&"return_home":
			return _return_home(actor, room, distance)
	return HllHouseholdResult.refuse(
		HllHouseholdResult.Code.INVALID, "That request makes no sense."
	)


func _take(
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
	if (
		ledger.holder_of(item) != actor
		and HllHouseItems.carried(ledger, actor) >= HllHouseItems.HOLD_LIMIT
	):
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, "Your hands are full.")
	var answer := ledger.pick_up(actor, item, distance, request["id"])
	return _from_ledger(answer, "You pick it up.")


func _drop(actor: StringName, room: StringName, request: Dictionary) -> HllHouseholdResult:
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


func _eat(actor: StringName, request: Dictionary) -> HllHouseholdResult:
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


func _feed_dog(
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


func _feed(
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


func _hug(actor: StringName, request: Dictionary) -> HllHouseholdResult:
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


func _pet_dog(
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


func _nap(actor: StringName, room: StringName, distance: float) -> HllHouseholdResult:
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


func _break_vase(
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


func _climb(actor: StringName, room: StringName) -> HllHouseholdResult:
	if room != &"nursery":
		return _refused(HllHouseholdResult.Code.TOO_FAR, "Climbing happens at the crib.")
	var problem := escape.climb(actor, second)
	if not problem.is_empty():
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, problem)
	var result := HllHouseholdResult.new()
	result.events.append({"type": &"stage", "actor": actor, "stage": int(escape.stage_of(actor))})
	_noise(&"nursery", tuning.climb_loudness, &"noise_climb", result)
	return result


func _assist(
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


func _distract(actor: StringName, room: StringName, request: Dictionary) -> HllHouseholdResult:
	var item: StringName = request["item"]
	if ledger.kind_of(item) != HllHouseItems.TOY:
		return _refused(HllHouseholdResult.Code.NOT_ALLOWED, "That makes no noise.")
	var answer := ledger.use(actor, item, 0.0, phase, request["id"])
	var result := _from_ledger(answer, "Clatter!")
	if result.ok():
		_noise(room, tuning.toy_loudness, &"noise_toy", result)
	return result


func _return_home(actor: StringName, room: StringName, distance: float) -> HllHouseholdResult:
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


# --- internals: shared ------------------------------------------------------------


## A noise in a room. The parent investigates when they hear it, and the cause raises
## suspicion only then, so a noise nobody heard costs nothing. Returns whether it was heard.
func _noise(
	room: StringName, loudness: float, cause: StringName, result: HllHouseholdResult
) -> bool:
	var heard := parent.on_noise(room, loudness, phase, second, tier())
	result.events.append({"type": &"noise", "room": room, "heard": heard["heard"], "cause": cause})
	if heard["heard"]:
		_raise(cause, 1.0, result)
	return heard["heard"]


func _raise(cause: StringName, scale: float, result: HllHouseholdResult) -> void:
	var before := tier()
	var entry := suspicion.add(cause, day, int(phase), scale)
	result.events.append({"type": &"suspicion", "entry": entry})
	var after := tier()
	if after != before:
		result.events.append(
			{"type": &"tier", "from": before, "to": after, "reason": entry["reason"]}
		)


func _restore(
	actor: StringName, need: StringName, action: StringName, result: HllHouseholdResult
) -> void:
	var change := _needs[actor].restore(need, action, second)
	result.events.append({"type": &"need", "actor": actor, "change": change})


func _append_power_events(events: Array[Dictionary], result: HllHouseholdResult) -> void:
	for event in events:
		result.events.append(event)


func _from_ledger(answer: HllItemLedger.Result, success: String) -> HllHouseholdResult:
	var result := HllHouseholdResult.new()
	if answer.ok():
		result.reason = success
		return result
	var code := HllHouseholdResult.Code.NOT_ALLOWED
	if MALFORMED_LEDGER_CODES.has(answer.code):
		code = HllHouseholdResult.Code.INVALID
	match answer.code:
		HllItemLedger.Code.TOO_FAR:
			code = HllHouseholdResult.Code.TOO_FAR
		HllItemLedger.Code.NOT_AVAILABLE:
			code = HllHouseholdResult.Code.UNAVAILABLE
		HllItemLedger.Code.NOT_HELD:
			code = HllHouseholdResult.Code.NOT_HELD
	return _refused(code, _say(answer))


func _say(answer: HllItemLedger.Result) -> String:
	match answer.code:
		HllItemLedger.Code.TOO_FAR:
			return "Too far away."
		HllItemLedger.Code.NOT_AVAILABLE:
			return "It is not there any more."
		HllItemLedger.Code.NOT_HELD:
			return "You are not holding that."
		HllItemLedger.Code.FULL:
			return "Your hands are full."
		HllItemLedger.Code.NOT_ALLOWED:
			return "You cannot do that with it."
	return "That does not work."


func _refused(code: HllHouseholdResult.Code, text: String) -> HllHouseholdResult:
	return HllHouseholdResult.refuse(code, text)


func _is_crib(spot: StringName) -> bool:
	return String(spot).begins_with(HllHouseItems.ACTOR_PREFIX)


func _lookup(actor: StringName, request_id: StringName) -> HllHouseholdResult:
	var list: Array = _recent.get(actor, [])
	for entry: Array in list:
		if entry[0] == request_id:
			return entry[1]
	return null


func _remember(actor: StringName, request_id: StringName, result: HllHouseholdResult) -> void:
	if not _recent.has(actor):
		_recent[actor] = []
	var list: Array = _recent[actor]
	list.append([request_id, result])
	if list.size() > RECENT_LIMIT:
		list.pop_front()


func _valid_id(value: String) -> bool:
	return _id_pattern.search(value) != null


# --- saving -----------------------------------------------------------------------


## The household as plain data. Items are saved by the ledger (`ledger.to_dict()`), in the
## campaign payload's "items".
func to_dict() -> Dictionary:
	var need_data: Dictionary = {}
	var names: Array = []
	for baby in _babies:
		need_data[String(baby)] = _needs[baby].to_dict()
		names.append(String(baby))
	return {
		"version": SAVE_VERSION,
		"seed": seed_value,
		"day": day,
		"phase": int(phase),
		"second": second,
		"babies": names,
		"dog_friend": dog_friend,
		"cookies_eaten": cookies_eaten,
		"night_played": night_played,
		"night_outcome": String(night_outcome),
		"dawn_finished": dawn_finished,
		"watch_until": watch_until,
		"watch_bonus": watch_bonus,
		"jar_locked_until": jar_locked_until,
		"next_day": next_day.duplicate(),
		"needs": need_data,
		"suspicion": suspicion.to_dict(),
		"parent": parent.to_dict(),
		"powers": powers.to_dict(),
		"escape": escape.to_dict(),
	}


## The shape of `to_dict`, as a spec for HllSchema. The save codec uses it.
static func save_schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": ID_PATTERN}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"version",
			"seed",
			"day",
			"phase",
			"second",
			"babies",
			"dog_friend",
			"cookies_eaten",
			"night_played",
			"night_outcome",
			"dawn_finished",
			"watch_until",
			"watch_bonus",
			"jar_locked_until",
			"next_day",
			"needs",
			"suspicion",
			"parent",
			"powers",
			"escape",
		],
		"fields":
		{
			"version": {"type": "int", "min": 1, "max": 1000},
			"seed": {"type": "int", "min": -9007199254740991, "max": 9007199254740991},
			"day": {"type": "int", "min": 0, "max": 100000},
			"phase": {"type": "int", "min": 0, "max": 4},
			"second": {"type": "int", "min": 0, "max": 1000000},
			"babies": {"type": "array", "min": 1, "max": MAX_BABIES, "items": id_text},
			"dog_friend": {"type": "bool"},
			"cookies_eaten": {"type": "int", "min": 0, "max": 1000000},
			"night_played": {"type": "bool"},
			"night_outcome": {"type": "string", "max": 16},
			"dawn_finished": {"type": "bool"},
			"watch_until": {"type": "int", "min": 0, "max": 1000000},
			"watch_bonus": {"type": "int", "min": 0, "max": 10},
			"jar_locked_until": {"type": "int", "min": 0, "max": 1000000},
			"next_day":
			{
				"type": "dict",
				"strict": true,
				"required":
				[
					"kind",
					"tier_bonus",
					"watch_seconds",
					"jar_lock_seconds",
					"rest_start",
					"headline"
				],
				"fields":
				{
					"kind": {"type": "string", "max": 16},
					"tier_bonus": {"type": "int", "min": 0, "max": 10},
					"watch_seconds": {"type": "int", "min": 0, "max": 1000000},
					"jar_lock_seconds": {"type": "int", "min": 0, "max": 1000000},
					"rest_start": {"type": "number", "min": -1.0, "max": 1.0},
					"headline": {"type": "string", "max": 240},
				},
			},
			"needs":
			{"type": "dict", "max": MAX_BABIES, "key_max": 64, "values": HllBabyNeeds.schema()},
			"suspicion": HllSuspicion.schema(),
			"parent": HllParentRoutine.schema(),
			"powers": HllPowerBook.schema(),
			"escape": HllEscape.schema(),
		},
	}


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
	var theirs := names.duplicate()
	var ours := _babies.duplicate()
	theirs.sort()
	ours.sort()
	if theirs != ours:
		return "the saved babies are not these babies"
	if saved["needs"].size() != names.size():
		return "needs do not match the babies"
	# Validate every part on scratch copies first, then commit.
	var probe := HllHouseholdEngine.new()
	var setup_problem := probe.setup(int(saved["seed"]), tuning, names)
	if not setup_problem.is_empty():
		return setup_problem
	var parts := probe._load_parts(saved, items)
	if not parts.is_empty():
		return parts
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
	return ""


func _load_parts(saved: Dictionary, items: Variant) -> String:
	if not items is Dictionary or not (items as Dictionary).get("items") is Dictionary:
		return "items: there is no household ledger"
	if not ((items as Dictionary)["items"] as Dictionary).has(String(HllHouseItems.BOTTLE)):
		return "items: these are not the household items"
	var problem := ledger.restore(items)
	if not problem.is_empty():
		return "items: %s" % problem
	problem = ledger.release_absent(HllHouseItems.SPOT_FLOOR)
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


func _clean_next_day(saved: Dictionary) -> Dictionary:
	var out := _next_day_none()
	out["kind"] = StringName(saved["kind"])
	out["tier_bonus"] = int(saved["tier_bonus"])
	out["watch_seconds"] = int(saved["watch_seconds"])
	out["jar_lock_seconds"] = int(saved["jar_lock_seconds"])
	out["rest_start"] = float(saved["rest_start"])
	out["headline"] = String(saved["headline"])
	return out


## Looks for broken invariants. Empty means the household is consistent.
func check_invariants() -> Array[String]:
	var problems: Array[String] = []
	problems.append_array(ledger.check_invariants())
	if suspicion.value < 0.0 or suspicion.value > tuning.suspicion_max:
		problems.append("suspicion out of range")
	for baby in _babies:
		for need in HllHouseholdTuning.NEEDS:
			var level := _needs[baby].level(need)
			if level < 0.0 or level > 1.0:
				problems.append("%s %s out of range" % [baby, need])
		if _needs[baby].cries_today > tuning.cries_per_day_max:
			problems.append("%s cried too often" % baby)
		if powers.loadout(baby).size() > tuning.power_slots:
			problems.append("%s has too many powers in the loadout" % baby)
		for item in ledger.held_by(baby):
			if not ledger.has_item(item):
				problems.append("%s holds an unknown item" % baby)
	return problems
