class_name HllHouseholdState
extends RefCounted
## What the household is: the babies and their needs, suspicion, the parent, powers, the
## crib escape and the items, with what the players may read of it, its saved form and
## its invariants. It also holds the helpers every change goes through, so each change
## of suspicion has a cause and each item answer a sentence. HllHouseholdEngine, which
## extends it, is what moves it: time, phases and the players' requests.

const MAX_BABIES: int = 6
const SAVE_VERSION: int = 1
const MAX_ID_LENGTH: int = 64
const RECENT_LIMIT: int = 64
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
## The fields a client request may have.
const REQUEST_FIELDS: Array[String] = ["id", "verb", "item", "spot", "target"]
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
## The function that shows which room the parent goes to next.
const NIGHT_SIGHT: StringName = &"night_sight"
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
## Body states from the day's activities (D130 to D139). Null until `enable_effects`, so a
## household without it behaves exactly as before.
var effects: HllEffects = null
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
## The household's equipment (D080). Null means none: the base rules apply. Set by the game
## after setup and after a load; it is not part of the household's own save, the campaign's
## progression section holds it.
var progress: HllCampaignProgress = null
## What the life stage and the elders do to the day (D225). Null means nothing: the base rules
## apply. Set by the game; the campaign's qualities hold what it needs, so it is not saved.
var life: HllLifeEffects = null
var _babies: Array[StringName] = []
var _needs: Dictionary[StringName, HllBabyNeeds] = {}
var _phase_start_msec: int = 0
var _recent: Dictionary[StringName, Array] = {}
var _id_pattern: RegEx
## The baby whose action is being handled, so a noise it makes can be scaled by its states.
var _noise_source: StringName = &""
## "baby|scene key" of the scenes already counted for the body states today (D204).
var _scenes_seen: Dictionary = {}


## True when an owned upgrade adds the function `function_id`.
func has_function(function_id: StringName) -> bool:
	return progress != null and progress.has_function(function_id)


## How many household things one baby may carry: two, three with `carry_extra`.
func hold_limit() -> int:
	var extra := HllHouseItems.EXTRA_HOLD if has_function(HllHouseItems.CARRY_FUNCTION) else 0
	return HllHouseItems.HOLD_LIMIT + extra


## With `night_sight`, the room the parent goes to after the one they are in, or &"" when
## the upgrade is not owned or nothing changes soon. By day it is the next room of the
## routine (after a noise, the room the routine returns to); at night the nursery when a
## check of the crib is due.
func parent_next_room() -> StringName:
	if not has_function(HllHouseholdState.NIGHT_SIGHT):
		return &""
	var current := tier()
	var here := parent.room_at(phase, second, current)
	if phase == Phase.Id.NIGHT:
		return &"nursery" if escape.next_check >= 0 and here != &"nursery" else &""
	if phase != Phase.Id.DAY:
		return &""
	var start := parent.investigate_until if parent.investigating(second) else second
	var cycle := tuning.routine_cycle_seconds
	for step in range(1, cycle + 1):
		var room := parent.room_at(phase, start + step, current)
		if room != here:
			return room
	return &""


func babies() -> Array[StringName]:
	return _babies.duplicate()


func needs_of(baby: StringName) -> HllBabyNeeds:
	return _needs.get(baby)


## Tells the engine what the host clock reads now for the phase's current second. Call it
## after loading a save, so time carries on from where it stopped.
func rebase_clock(now_msec: int) -> void:
	_phase_start_msec = now_msec - second * 1000


## The supervision tier now, including a close watch carried over from last night.
func tier() -> int:
	var base: int = suspicion.tier()
	if phase == Phase.Id.DAY and second < watch_until:
		base += watch_bonus
	if life != null:
		base += life.tier_shift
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
	var bonus := powers.bonus(seat.id)
	if effects != null:
		effects.apply_battle(seat.id, bonus)
	return HllPowerBook.apply_to(seat, bonus, known_moves, extra)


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


## A noise in a room. The parent investigates when they hear it, and the cause raises
## suspicion only then, so a noise nobody heard costs nothing. Returns whether it was heard.
func _noise(
	room: StringName, loudness: float, cause: StringName, result: HllHouseholdResult
) -> bool:
	if effects != null:
		loudness *= float(effects.modifiers(_noise_source)["noise"])
	var heard := parent.on_noise(room, loudness, phase, second, tier())
	result.events.append({"type": &"noise", "room": room, "heard": heard["heard"], "cause": cause})
	if heard["heard"]:
		_raise(cause, 1.0, result)
	return heard["heard"]


func _raise(cause: StringName, scale: float, result: HllHouseholdResult) -> void:
	if effects != null and tuning.cause_deltas.get(cause, 0.0) > 0.0:
		scale *= float(effects.modifiers()["suspicion"])
	var before := tier()
	var entry := suspicion.add(
		cause, day, int(phase), scale * (life.suspicion_scale if life != null else 1.0)
	)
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
