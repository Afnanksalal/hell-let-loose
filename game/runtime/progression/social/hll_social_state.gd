class_name HllSocialState
extends RefCounted
## The `social` section of the campaign: keepsakes, trust, mentors and story tokens (D160 to
## D163). The feedback lines are marked in the campaign's shared novelty history and the unlocks
## go to the world's shared list (D231). It joins the four systems so one host
## action can touch several of them without ever leaving one half done:
##
##   a keepsake bond changes trust, a gate that opens grants an unlock and earns a token,
##   a finished quest pays tokens and deepens the bond, a called mentor is paid for in tokens
##   only when the mentor's action worked.
##
## Every method is host side and returns an HllSocialResult. A refusal changes nothing. Each
## result carries a funny `line` and, when other things happened on the way, `data.notes`
## (more lines). Everything is deterministic from the campaign seed and the saved state.

const SAVE_VERSION: int = 1
const KIND_KEEPSAKE: String = "keepsake"
const KIND_TOKEN: String = "token"
const KIND_QUEST: String = "quest"
const KIND_TRUST: String = "trust"
const KIND_MENTOR: String = "mentor"

var data: HllSocialData
## The campaign's unlock list (the world's HllUnlocks): opened gates and keepsakes grant here.
var unlocks: HllUnlocks
## `func(id: StringName) -> bool`: may this storylet be forced to play next? Unset, the
## storylet must exist in the content.
var storylet_ok: Callable = Callable()
var generation: int = 1
var keepsakes: HllKeepsakes
var trust: HllTrust
var mentors: HllMentors
var tokens: HllStoryTokens
var lines: HllSocialLines


func _init(
	p_data: HllSocialData,
	p_generation: int = 1,
	p_unlocks: HllUnlocks = null,
	p_novelty: HllNovelty = null
) -> void:
	data = p_data
	unlocks = p_unlocks if p_unlocks != null else HllUnlocks.new()
	generation = p_generation
	keepsakes = HllKeepsakes.new(data, generation)
	trust = HllTrust.new(data)
	mentors = HllMentors.new(data)
	tokens = HllStoryTokens.new(data)
	lines = HllSocialLines.new(data, p_novelty)


# --- what the host observes ---------------------------------------------------------


## One observed event. It can earn tokens, move open quests and, with a memory book, make new
## keepsakes. Returns one result per thing that happened (empty when nothing did).
func observe(
	event: Dictionary, state: CampaignState, book: HllMemoryBook = null
) -> Array[HllSocialResult]:
	var out: Array[HllSocialResult] = []
	var earned := tokens.earn(event, state.day_index)
	if earned.ok():
		earned.data["kind"] = KIND_TOKEN
		var what := _earn_text(earned.data["rules"] as Array)
		_say(
			earned,
			&"token_earned",
			{"amount": earned.data["awarded"], "cause": what},
			state,
			String(event["event_id"])
		)
		out.append(earned)
	if HllSocialEvents.problem_with(event).is_empty():
		for step: Dictionary in mentors.progress(event, state.day_index):
			if bool(step["done"]):
				out.append(_finish_quest(step, state))
	if book != null:
		out.append_array(_new_keepsakes(book, state))
	return out


## Sets trust from something that happened between two characters. The relationship is
## created at its starting trust the first time. Gates that open grant their unlock and earn a
## token; gates that close are reported.
func apply_trust(
	a: StringName,
	role_a: StringName,
	b: StringName,
	role_b: StringName,
	cause: StringName,
	event_id: String,
	state: CampaignState
) -> HllSocialResult:
	var made := trust.ensure(a, role_a, b, role_b, state.day_index)
	if not made.ok():
		return _refused(made, state, event_id)
	var applied := trust.apply(a, b, cause, event_id, state.day_index)
	if not applied.ok():
		return _refused(applied, state, event_id)
	return _trust_result(applied, a, b, cause, state, event_id)


# --- keepsakes ----------------------------------------------------------------------


## Uses a keepsake. `use` is restore_memory, unlock_callback or boost_bond; `target` is the
## memory id, the callback id, or "a|b" for the two characters.
func use_keepsake(
	keepsake_id: StringName,
	use: StringName,
	target: String,
	event_id: String,
	state: CampaignState,
	book: HllMemoryBook
) -> HllSocialResult:
	var result: HllSocialResult
	match use:
		HllSocialData.USE_RESTORE:
			result = keepsakes.use_restore(keepsake_id, StringName(target), event_id, book, state)
		HllSocialData.USE_CALLBACK:
			result = keepsakes.use_callback(
				keepsake_id, StringName(target), event_id, state.day_index
			)
			if result.ok():
				unlocks.grant(StringName(result.data["unlock"] as String), "keepsake")
		HllSocialData.USE_BOND:
			result = _use_bond(keepsake_id, target, event_id, state)
		_:
			result = HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "unknown use")
	if not result.ok():
		return _refused(result, state, event_id)
	result.data["kind"] = KIND_KEEPSAKE
	var thing := keepsakes.display_name(keepsake_id)
	var situation := &"keepsake_restore"
	var args: Dictionary = {"thing": thing}
	if use == HllSocialData.USE_CALLBACK:
		situation = &"keepsake_callback"
	elif use == HllSocialData.USE_BOND:
		situation = &"keepsake_bond"
		var pair := _pair(target)
		args["a"] = name_of(pair[0])
		args["b"] = name_of(pair[1])
	_say(result, situation, args, state, event_id)
	if bool(result.data["spent"]):
		_note(result, &"keepsake_spent", {"thing": thing}, state, event_id)
	return result


# --- mentors ------------------------------------------------------------------------


## A mentor teaches a lesson. Sets the lesson's quality in the campaign to the new level.
func mentor_teach(
	mentor_id: StringName,
	mentee: StringName,
	lesson: StringName,
	event_id: String,
	state: CampaignState,
	force: bool = false
) -> HllSocialResult:
	var result := mentors.teach(mentor_id, mentee, lesson, event_id, state.day_index, force)
	if not result.ok():
		return _refused(result, state, event_id)
	state.set_q(StringName("%s_%s" % [result.data["quality"], mentee]), int(result.data["level"]))
	result.data["kind"] = KIND_MENTOR
	_say(
		result,
		&"mentor_taught",
		{
			"mentor": _mentor_name(mentor_id),
			"lesson": data.text("social.lesson.%s" % lesson),
			"mentee": name_of(mentee),
		},
		state,
		event_id
	)
	return result


## A mentor sets a quest.
func mentor_quest(
	mentor_id: StringName, event_id: String, state: CampaignState, force: bool = false
) -> HllSocialResult:
	var result := mentors.offer_quest(mentor_id, event_id, state.day_index, state.rng_seed, force)
	if not result.ok():
		return _refused(result, state, event_id)
	result.data["kind"] = KIND_MENTOR
	var quest_text := mentors.quest_text(StringName(result.data["quest"] as String))
	result.data["text"] = quest_text
	var parts := quest_text.split(", ", true, 1)
	_say(
		result,
		&"mentor_quest",
		{
			"mentor": _mentor_name(mentor_id),
			"goal": parts[0],
			"reason": parts[1] if parts.size() > 1 else "",
		},
		state,
		event_id
	)
	return result


## A mentor lends a hand in a fight. The result's data says what kind of help and how much.
func mentor_assist(
	mentor_id: StringName,
	battle_id: String,
	event_id: String,
	state: CampaignState,
	force: bool = false
) -> HllSocialResult:
	var result := mentors.assist(mentor_id, battle_id, event_id, state.day_index, force)
	if not result.ok():
		return _refused(result, state, event_id)
	result.data["kind"] = KIND_MENTOR
	_say(
		result,
		&"mentor_assist",
		{
			"mentor": _mentor_name(mentor_id),
			"help": _help_text(mentor_id, String(result.data["help"]), int(result.data["amount"])),
		},
		state,
		event_id
	)
	return result


## A season ends. Every mentor fades; one that stops being active says goodbye with a line.
func end_season(state: CampaignState) -> Array[HllSocialResult]:
	var out: Array[HllSocialResult] = []
	for step: Dictionary in mentors.end_season():
		var result := HllSocialResult.success(step)
		result.data["kind"] = KIND_MENTOR
		if bool(step["faded"]):
			_say(
				result,
				&"mentor_fade",
				{"mentor": _mentor_name(StringName(step["mentor"] as String))},
				state,
				"fade_%s_%d" % [step["mentor"], state.day_index]
			)
			out.append(result)
	return out


# --- story tokens -------------------------------------------------------------------


## Spends tokens. `arg` is the storylet (force_storylet), the offered scene (reroll) or
## "mentor|mode|more" for call_mentor, where mode is teach (more: the lesson), quest or assist
## (more: the battle). `actor` is the character asking. Tokens are paid only when the action
## worked.
func spend_token(
	spend_id: StringName,
	arg: String,
	actor: StringName,
	phase: Phase.Id,
	event_id: String,
	state: CampaignState
) -> HllSocialResult:
	var refusal := tokens.check_spend(spend_id, phase, state.day_index, event_id)
	if refusal != null:
		return _refused(refusal, state, event_id)
	var effect := StringName(
		((data.tokens["spend"] as Dictionary)[String(spend_id)] as Dictionary)["effect"] as String
	)
	var result: HllSocialResult
	match effect:
		HllSocialData.EFFECT_FORCE:
			result = _force(arg, state)
		HllSocialData.EFFECT_REROLL:
			result = tokens.set_reroll(StringName(arg), state.day_index)
		HllSocialData.EFFECT_CALL:
			result = _call_mentor(arg, actor, event_id, state)
		_:
			result = HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "unknown spend")
	if not result.ok():
		return _refused(result, state, event_id)
	tokens.commit_spend(spend_id, state.day_index, event_id)
	result.data["kind"] = KIND_TOKEN
	result.data["spend"] = String(spend_id)
	result.data["balance"] = tokens.balance
	match effect:
		HllSocialData.EFFECT_FORCE:
			_say(result, &"token_force", {"storylet": arg}, state, event_id)
		HllSocialData.EFFECT_REROLL:
			_say(result, &"token_reroll", {}, state, event_id)
		_:
			_say(
				result,
				&"token_call",
				{"mentor": _mentor_name(StringName(arg.split("|")[0]))},
				state,
				event_id
			)
	return result


# --- time ---------------------------------------------------------------------------


## One day passes (call it once per day, after the memory tables' own end of day): trust
## drifts, spent keepsakes are retired, late quests fail, directives lapse, and new memories
## may have made new keepsakes.
func end_day(state: CampaignState, book: HllMemoryBook = null) -> Array[HllSocialResult]:
	var out: Array[HllSocialResult] = []
	var day := state.day_index
	for change: Dictionary in trust.end_day(day):
		var pair := String(change["key"]).split("|")
		var result := HllSocialResult.success(
			{
				"kind": KIND_TRUST,
				"key": change["key"],
				"gate": change["gate"],
				"opened": change["opened"]
			}
		)
		var gate_name := data.text("social.gate.%s.name" % change["gate"])
		var situation := &"gate_open" if bool(change["opened"]) else &"gate_close"
		_say(
			result,
			situation,
			{
				"a": name_of(StringName(pair[0])),
				"b": name_of(StringName(pair[1])),
				"gate": gate_name
			},
			state,
			"day_%d" % day
		)
		if bool(change["opened"]):
			unlocks.grant(StringName("gate_%s" % change["gate"]), "trust")
		out.append(result)
	for id: String in keepsakes.end_day(day):
		var gone := HllSocialResult.success({"kind": KIND_KEEPSAKE, "retired": id})
		out.append(gone)
	for failed: Dictionary in mentors.end_day(day):
		var result := HllSocialResult.success({"kind": KIND_QUEST, "failed": failed["quest"]})
		_say(
			result,
			&"mentor_quest_failed",
			{"mentor": _mentor_name(StringName(failed["mentor"] as String))},
			state,
			"fail_%s" % failed["quest"]
		)
		out.append(result)
	tokens.end_day(day)
	if book != null:
		out.append_array(_new_keepsakes(book, state))
	return out


## The generation changes. Keepsakes carry over as heirlooms (best loved first), chosen
## adults become mentors (their bond is their best trust with anyone), and tokens, trust, open
## quests and lessons start again. Mentors from earlier generations stay. Returns
## {kept, dropped, adopted, refused}.
func next_generation(
	book: HllMemoryBook, adults: Array[StringName], new_generation: int, state: CampaignState
) -> HllSocialResult:
	if new_generation <= generation or new_generation > 9999:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "not a later generation")
	var strengths: Dictionary = {}
	for memory_id: StringName in book.records:
		strengths[String(memory_id)] = book.strength_of(memory_id)
	var bonds: Dictionary = {}
	for adult in adults:
		bonds[String(adult)] = best_bond_of(adult)
	var carried := keepsakes.next_generation(strengths, new_generation)
	var adopted: Array[String] = []
	var refused: Array[String] = []
	var notes: Array[String] = []
	for adult in adults:
		var made := mentors.adopt(
			adult, generation, int(bonds[String(adult)]), state.day_index, state.rng_seed
		)
		if made.ok():
			adopted.append(String(adult))
			var note := HllSocialResult.success(made.data)
			_say(
				note,
				&"mentor_adopted",
				{
					"mentor": _mentor_name(adult),
					"archetype": data.text("social.mentor.%s.name" % made.data["archetype"]),
				},
				state,
				"adopt_%s_%d" % [adult, new_generation]
			)
			notes.append(note.line)
		else:
			refused.append(String(adult))
	mentors.next_generation()
	tokens.next_generation()
	trust = HllTrust.new(data)
	generation = new_generation
	var result := (
		HllSocialResult
		. success(
			{
				"kind": KIND_KEEPSAKE,
				"kept": carried["kept"],
				"dropped": carried["dropped"],
				"adopted": adopted,
				"refused": refused,
				"notes": notes,
			}
		)
	)
	if not (carried["kept"] as Array).is_empty():
		var thing := keepsakes.display_name(StringName((carried["kept"] as Array)[0] as String))
		_say(result, &"keepsake_heirloom", {"thing": thing}, state, "heir_%d" % new_generation)
	return result


## The strongest trust an actor has with anyone: how close they were to the family.
func best_bond_of(actor: StringName) -> int:
	var best := 0
	for key: String in trust.relations:
		var record: Dictionary = trust.relations[key]
		if record["a"] == String(actor) or record["b"] == String(actor):
			best = maxi(best, int(record["value"]))
	return best


# --- persistence --------------------------------------------------------------------


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"generation": generation,
		"keepsakes": keepsakes.to_dict(),
		"trust": trust.to_dict(),
		"mentors": mentors.to_dict(),
		"tokens": tokens.to_dict(),
	}


## Builds the section from a dictionary that passed `problem_with`.
static func from_dict(
	raw: Dictionary,
	p_data: HllSocialData,
	p_unlocks: HllUnlocks = null,
	p_novelty: HllNovelty = null
) -> HllSocialState:
	var out := HllSocialState.new(p_data, int(raw["generation"]), p_unlocks, p_novelty)
	out.keepsakes = HllKeepsakes.from_dict(raw["keepsakes"] as Dictionary, p_data)
	out.trust = HllTrust.from_dict(raw["trust"] as Dictionary, p_data)
	out.mentors = HllMentors.from_dict(raw["mentors"] as Dictionary, p_data)
	out.tokens = HllStoryTokens.from_dict(raw["tokens"] as Dictionary, p_data)
	return out


## "" or the first problem of a saved section: its shape, then each system against the data.
## Untrusted input goes through this before `from_dict`.
static func problem_with(raw: Variant, p_data: HllSocialData) -> String:
	if not raw is Dictionary:
		return "the social section must be an object"
	var body: Dictionary = raw
	var shape := HllSchema.validate(body, schema())
	if not shape.is_empty():
		return shape
	var checks: Array[String] = [
		HllKeepsakes.problem_with(body["keepsakes"] as Dictionary, p_data),
		HllTrust.problem_with(body["trust"] as Dictionary, p_data),
		HllMentors.problem_with(body["mentors"] as Dictionary, p_data),
		HllStoryTokens.problem_with(body["tokens"] as Dictionary, p_data),
	]
	for problem in checks:
		if not problem.is_empty():
			return problem
	if int((body["keepsakes"] as Dictionary)["generation"]) != int(body["generation"]):
		return "the keepsakes belong to another generation"
	return ""


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["generation", "keepsakes", "trust", "mentors", "tokens"],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"generation": {"type": "int", "min": 1, "max": 9999},
			"keepsakes": {"type": "dict"},
			"trust": {"type": "dict"},
			"mentors": {"type": "dict"},
			"tokens": {"type": "dict"},
		},
	}


## The default section of a new campaign.
static func empty_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"generation": 1,
		"keepsakes": HllKeepsakes.empty_dict(),
		"trust": HllTrust.empty_dict(),
		"mentors": HllMentors.empty_dict(),
		"tokens": HllStoryTokens.empty_dict(),
	}


# --- internals ----------------------------------------------------------------------


func _use_bond(
	keepsake_id: StringName, target: String, event_id: String, state: CampaignState
) -> HllSocialResult:
	var pair := _pair(target)
	if pair.is_empty():
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "name two characters")
	var result := keepsakes.use_bond(
		keepsake_id, pair[0], pair[1], event_id, trust, state.day_index
	)
	if result.ok():
		_after_trust(result.data["trust"] as Dictionary, pair[0], pair[1], state, event_id, result)
	return result


## True when the storylet may be forced: `storylet_ok` says so, or without it the storylet
## exists in the content.
func _can_force(storylet: StringName) -> bool:
	if storylet_ok.is_valid():
		return bool(storylet_ok.call(storylet))
	return HllContent.shared().has(HllContent.KIND_STORYLET, storylet)


func _force(arg: String, state: CampaignState) -> HllSocialResult:
	if RegEx.create_from_string(HllSocialData.ID_PATTERN).search(arg) == null:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad storylet")
	if not _can_force(StringName(arg)):
		return HllSocialResult.refuse(
			HllSocialResult.Status.NOT_ALLOWED, "that scene cannot be forced"
		)
	return tokens.set_force(StringName(arg), state.day_index)


func _call_mentor(
	arg: String, actor: StringName, event_id: String, state: CampaignState
) -> HllSocialResult:
	var parts := arg.split("|")
	if parts.size() < 2 or parts.size() > 3:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "name a mentor and what for")
	var mentor_id := StringName(parts[0])
	if not mentors.can_be_called(mentor_id):
		return HllSocialResult.refuse(HllSocialResult.Status.FADED, "that mentor cannot be called")
	var more := parts[2] if parts.size() == 3 else ""
	var made: HllSocialResult
	match parts[1]:
		"teach":
			made = mentors.teach(
				mentor_id, actor, StringName(more), event_id, state.day_index, true
			)
			if made.ok():
				state.set_q(
					StringName("%s_%s" % [made.data["quality"], actor]), int(made.data["level"])
				)
		"quest":
			made = mentors.offer_quest(mentor_id, event_id, state.day_index, state.rng_seed, true)
			if made.ok():
				made.data["text"] = mentors.quest_text(StringName(made.data["quest"] as String))
		"assist":
			made = mentors.assist(mentor_id, more, event_id, state.day_index, true)
		_:
			made = HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "unknown way to call")
	return made


func _new_keepsakes(book: HllMemoryBook, state: CampaignState) -> Array[HllSocialResult]:
	var out: Array[HllSocialResult] = []
	for id: String in keepsakes.sync(book, state.day_index, state.rng_seed):
		var result := HllSocialResult.success({"kind": KIND_KEEPSAKE, "keepsake": id, "made": true})
		_say(
			result,
			&"keepsake_made",
			{"thing": keepsakes.display_name(StringName(id))},
			state,
			"made_%s" % id
		)
		out.append(result)
	return out


func _finish_quest(step: Dictionary, state: CampaignState) -> HllSocialResult:
	var result := HllSocialResult.success(
		{
			"kind": KIND_QUEST,
			"quest": step["quest"],
			"mentor": step["mentor"],
			"tokens": step["tokens"]
		}
	)
	var paid := tokens.grant(int(step["tokens"]), String(step["quest"]), state.day_index)
	result.data["awarded"] = int(paid.data.get("awarded", 0)) if paid.ok() else 0
	_say(
		result,
		&"mentor_quest_done",
		{"mentor": _mentor_name(StringName(step["mentor"] as String))},
		state,
		"done_%s" % step["quest"]
	)
	return result


func _trust_result(
	applied: HllSocialResult,
	a: StringName,
	b: StringName,
	cause: StringName,
	state: CampaignState,
	event_id: String
) -> HllSocialResult:
	applied.data["kind"] = KIND_TRUST
	var delta := int(applied.data["delta"])
	var args := {
		"a": name_of(a),
		"b": name_of(b),
		"cause": data.text("social.cause.%s" % cause),
		"delta": "+%d" % delta if delta > 0 else str(delta),
	}
	_say(applied, &"trust_up" if delta >= 0 else &"trust_down", args, state, event_id)
	_after_trust(applied.data, a, b, state, event_id, applied)
	return applied


## Reacts to gates that opened or closed: unlocks, tokens and lines (added to `into`).
func _after_trust(
	change: Dictionary,
	a: StringName,
	b: StringName,
	state: CampaignState,
	event_id: String,
	into: HllSocialResult
) -> void:
	for gate: String in change["opened"]:
		unlocks.grant(StringName("gate_%s" % gate), "trust")
		_note(
			into,
			&"gate_open",
			{"a": name_of(a), "b": name_of(b), "gate": data.text("social.gate.%s.name" % gate)},
			state,
			event_id
		)
		var milestone := {
			"type": "trust_gate_opened",
			"event_id": "gate_%s_d%d_g%d" % [gate, state.day_index, generation],
			"gate": gate,
		}
		var earned := tokens.earn(milestone, state.day_index)
		if earned.ok():
			_note(
				into,
				&"token_earned",
				{
					"amount": earned.data["awarded"],
					"cause": data.text("social.token.trust_milestone.text")
				},
				state,
				event_id
			)
	for gate: String in change["closed"]:
		_note(
			into,
			&"gate_close",
			{"a": name_of(a), "b": name_of(b), "gate": data.text("social.gate.%s.name" % gate)},
			state,
			event_id
		)


func _refused(result: HllSocialResult, state: CampaignState, event_id: String) -> HllSocialResult:
	if result.duplicate:
		return result
	result.line = lines.line(
		&"refused", {"reason": result.reason}, state.rng_seed, "%s|%d" % [event_id, state.day_index]
	)
	return result


func _say(
	result: HllSocialResult,
	situation: StringName,
	args: Dictionary,
	state: CampaignState,
	event_id: String
) -> void:
	result.line = lines.line(
		situation, args, state.rng_seed, "%s|%d|%d" % [event_id, state.day_index, generation]
	)


func _note(
	into: HllSocialResult,
	situation: StringName,
	args: Dictionary,
	state: CampaignState,
	event_id: String
) -> void:
	var notes: Array = into.data.get("notes", [])
	notes.append(
		lines.line(
			situation, args, state.rng_seed, "%s|%s|%d" % [event_id, situation, notes.size()]
		)
	)
	into.data["notes"] = notes


## How a character is called in a line.
static func name_of(id: StringName) -> String:
	return String(id).capitalize()


func _mentor_name(mentor_id: StringName) -> String:
	return name_of(mentor_id)


func _earn_text(rule_ids: Array) -> String:
	var parts: Array[String] = []
	for id: String in rule_ids:
		parts.append(data.text("social.token.%s.text" % id))
	return " and ".join(parts)


func _help_text(mentor_id: StringName, kind: String, amount: int) -> String:
	var archetype := String(mentors.archetype_of(mentor_id))
	return "%s (%s %d)" % [data.text("social.mentor.%s.assist" % archetype), kind, amount]


## The two ids of an "a|b" target, or an empty list for anything else.
func _pair(target: String) -> Array[StringName]:
	var out: Array[StringName] = []
	var parts := target.split("|")
	if parts.size() != 2:
		return out
	var pattern := RegEx.create_from_string(HllSocialData.ID_PATTERN)
	for part in parts:
		if pattern.search(part) == null:
			return []
		out.append(StringName(part))
	return out
