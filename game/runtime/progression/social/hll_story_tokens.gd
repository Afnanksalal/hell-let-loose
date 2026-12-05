class_name HllStoryTokens
extends RefCounted
## Story tokens (D163): a small currency earned from notable actions and spent to steer the
## story. The data (game/data/social/tokens.json) lists what earns tokens and what each spend
## does, what it costs and how often it may be used.
##
## Earning is hard to farm. Each rule pays once per thing (the first win over each foe, the
## first time a secret is found), and a day pays only so many tokens. A reward that is held
## back by the day's limit or a full purse is not used up, so it can still pay later.
##
## Spending is checked first (`check_spend`) and paid only when the action works
## (`commit_spend`), so a failed action never costs a token. The three spends are:
##   force_storylet  the chosen storylet plays next (a directive for the story selector),
##   reroll          today's offer is thrown away and a different scene is drawn,
##   call_mentor     a mentor acts at once, ignoring their cooldown.
##
## Tokens do not carry over a generation. The host owns the only writable copy.

const SAVE_VERSION: int = 1
const MAX_REROLLED: int = 16
const DIRECTIVE_FORCE: String = "force_storylet"
const DIRECTIVE_REROLL: String = "reroll"

var data: HllSocialData
var balance: int = 0
var earned_day: int = -1
var earned_today: int = 0
var spent_day: int = -1
## spend id -> uses today / uses this generation.
var spent_today: Dictionary = {}
var spent_generation: Dictionary = {}
## "rule|key" -> day it paid. Keeps a rule from paying twice for one thing.
var earned_keys: Dictionary = {}
## The directive the story selector has not taken yet: {} or {directive, day, ...}.
var pending: Dictionary = {}
var reroll_nonce: int = 0
var rerolled_offers: Array[String] = []

var _log: HllSocialEvents.Log = HllSocialEvents.Log.new()


func _init(p_data: HllSocialData) -> void:
	data = p_data


## Pays what an observed event earns. The result's data holds `awarded`, `clipped` (what the
## day's limit or the purse held back) and the `rules` that paid.
func earn(event: Dictionary, day: int) -> HllSocialResult:
	var problem := HllSocialEvents.problem_with(event)
	if not problem.is_empty() or day < 0 or day > HllSaveCodec.MAX_DAY:
		return HllSocialResult.refuse(
			HllSocialResult.Status.INVALID, problem if not problem.is_empty() else "bad day"
		)
	var event_id: String = event["event_id"]
	if _log.has(event_id):
		var again := HllSocialResult.refuse(HllSocialResult.Status.DUPLICATE, "already counted")
		again.duplicate = true
		return again
	_roll_day(day)
	var rules: Dictionary = data.tokens["earn"]
	var ids: Array = rules.keys()
	ids.sort()
	var awarded := 0
	var clipped := 0
	var paid: Array[String] = []
	var blocked := false
	for id: String in ids:
		var rule: Dictionary = rules[id]
		if (
			rule["event"] != event["type"]
			or not HllSocialEvents.matches(event, rule["match"] as Dictionary)
		):
			continue
		var key := HllSocialEvents.key_for(rule["once_per"] as String, event)
		var slot := "%s|%s" % [id, key]
		if key.is_empty() or earned_keys.has(slot):
			continue
		if earned_keys.size() >= int(data.tokens["max_earn_keys"]):
			blocked = true
			continue
		var room := mini(
			int(data.tokens["daily_earn_cap"]) - earned_today,
			int(data.tokens["balance_cap"]) - balance
		)
		var amount := int(rule["amount"])
		var given := clampi(mini(amount, room), 0, amount)
		if given <= 0:
			clipped += amount
			blocked = true
			continue
		balance += given
		earned_today += given
		earned_keys[slot] = day
		awarded += given
		clipped += amount - given
		paid.append(id)
	if awarded <= 0:
		var why := "enough tokens for now" if blocked else "nothing to earn here"
		return HllSocialResult.refuse(
			HllSocialResult.Status.LIMIT if blocked else HllSocialResult.Status.NOTHING_TO_DO, why
		)
	_log.add(event_id, day)
	return HllSocialResult.success(
		{"awarded": awarded, "clipped": clipped, "rules": paid, "balance": balance}
	)


## Pays a fixed reward (a finished quest) once per `key`. It ignores the day's limit but not
## the purse.
func grant(amount: int, key: String, day: int) -> HllSocialResult:
	if amount < 0 or amount > 9 or day < 0 or day > HllSaveCodec.MAX_DAY:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad reward")
	if RegEx.create_from_string("^[a-z0-9_]{1,64}$").search(key) == null:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad reward key")
	var slot := "grant|%s" % key
	if earned_keys.has(slot):
		var again := HllSocialResult.refuse(HllSocialResult.Status.DUPLICATE, "already paid")
		again.duplicate = true
		return again
	if earned_keys.size() >= int(data.tokens["max_earn_keys"]):
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "too many rewards paid")
	var given := mini(amount, int(data.tokens["balance_cap"]) - balance)
	balance += given
	earned_keys[slot] = day
	return HllSocialResult.success(
		{"awarded": given, "clipped": amount - given, "balance": balance}
	)


## "" or the refusal for a spend: unknown, wrong phase, too poor, or used up for the day or the
## generation. Nothing is changed.
func check_spend(
	spend_id: StringName, phase: Phase.Id, day: int, event_id: String
) -> HllSocialResult:
	var spec: Dictionary = (data.tokens["spend"] as Dictionary).get(String(spend_id), {})
	if spec.is_empty():
		return HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "unknown spend")
	var refusal := _log.refusal(event_id, day)
	if refusal != null:
		return refusal
	if not _phase_allowed(spec, phase):
		return HllSocialResult.refuse(HllSocialResult.Status.WRONG_PHASE, "not now")
	if balance < int(spec["cost"]):
		return HllSocialResult.refuse(HllSocialResult.Status.INSUFFICIENT, "not enough tokens")
	return _use_limit_refusal(spend_id, spec, day)


func _use_limit_refusal(spend_id: StringName, spec: Dictionary, day: int) -> HllSocialResult:
	var today := int(spent_today.get(String(spend_id), 0)) if spent_day == day else 0
	if today >= int(spec["per_day"]):
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "used up for today")
	if int(spent_generation.get(String(spend_id), 0)) >= int(spec["per_generation"]):
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "used up for this generation")
	return null


## Pays for a spend that `check_spend` allowed and whose action worked.
func commit_spend(spend_id: StringName, day: int, event_id: String) -> void:
	var spec: Dictionary = (data.tokens["spend"] as Dictionary)[String(spend_id)]
	balance -= int(spec["cost"])
	if spent_day != day:
		spent_day = day
		spent_today = {}
	spent_today[String(spend_id)] = int(spent_today.get(String(spend_id), 0)) + 1
	spent_generation[String(spend_id)] = int(spent_generation.get(String(spend_id), 0)) + 1
	_log.add(event_id, day)


## The storylet plays next. The caller has checked that the storylet may be forced.
## Refused while another directive waits to be taken.
func set_force(storylet: StringName, day: int) -> HllSocialResult:
	if RegEx.create_from_string(HllSocialData.ID_PATTERN).search(String(storylet)) == null:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad storylet")
	if not pending.is_empty():
		return HllSocialResult.refuse(
			HllSocialResult.Status.NOTHING_TO_DO, "the story is already steered"
		)
	pending = {"directive": DIRECTIVE_FORCE, "storylet": String(storylet), "day": day}
	return HllSocialResult.success(pending.duplicate())


## Throws away the offered scene. A scene is rerolled once; the new draw must avoid it.
func set_reroll(offer: StringName, day: int) -> HllSocialResult:
	if RegEx.create_from_string(HllSocialData.ID_PATTERN).search(String(offer)) == null:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad offer")
	if not pending.is_empty():
		return HllSocialResult.refuse(
			HllSocialResult.Status.NOTHING_TO_DO, "the story is already steered"
		)
	if rerolled_offers.has(String(offer)):
		return HllSocialResult.refuse(
			HllSocialResult.Status.NOT_ALLOWED, "that scene was already rerolled"
		)
	reroll_nonce += 1
	rerolled_offers.append(String(offer))
	while rerolled_offers.size() > MAX_REROLLED:
		rerolled_offers.pop_front()
	pending = {
		"directive": DIRECTIVE_REROLL,
		"avoid": String(offer),
		"nonce": reroll_nonce,
		"day": day,
	}
	return HllSocialResult.success(pending.duplicate())


## What the story selector should do now, or {}. Reading does not use it up.
func peek_directive() -> Dictionary:
	return pending.duplicate()


## The selector took the directive and acted on it.
func take_directive() -> Dictionary:
	var taken := pending.duplicate()
	pending = {}
	return taken


## One day passes: a directive nobody took lapses, and old counters go.
func end_day(day: int) -> void:
	if not pending.is_empty() and day - int(pending["day"]) >= 1:
		pending = {}
	_log.prune(day, int(data.tokens["event_window_days"]))
	var keep_days := int(data.tokens["event_window_days"]) * 4
	if earned_keys.size() > int(data.tokens["max_earn_keys"]) >> 1:
		for slot: String in earned_keys.keys():
			if day - int(earned_keys[slot]) > keep_days and not slot.begins_with("grant|"):
				earned_keys.erase(slot)


## A generation change: tokens, limits and pending steering start again.
func next_generation() -> void:
	balance = 0
	earned_day = -1
	earned_today = 0
	spent_day = -1
	spent_today = {}
	spent_generation = {}
	earned_keys = {}
	pending = {}
	rerolled_offers.clear()
	_log = HllSocialEvents.Log.new()


## The use of a spend, as text for the player.
func use_text(spend_id: StringName) -> String:
	return data.text("social.token.%s.use" % spend_id)


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"balance": balance,
		"earned_day": earned_day,
		"earned_today": earned_today,
		"spent_day": spent_day,
		"spent_today": spent_today.duplicate(),
		"spent_generation": spent_generation.duplicate(),
		"earned_keys": earned_keys.duplicate(),
		"pending": pending.duplicate(true),
		"reroll_nonce": reroll_nonce,
		"rerolled_offers": rerolled_offers.duplicate(),
		"processed": _log.to_dict(),
	}


## Builds the state from a dictionary that passed `problem_with`.
static func from_dict(raw: Dictionary, p_data: HllSocialData) -> HllStoryTokens:
	var tokens := HllStoryTokens.new(p_data)
	tokens.balance = int(raw["balance"])
	tokens.earned_day = int(raw["earned_day"])
	tokens.earned_today = int(raw["earned_today"])
	tokens.spent_day = int(raw["spent_day"])
	tokens.spent_today = (raw["spent_today"] as Dictionary).duplicate()
	tokens.spent_generation = (raw["spent_generation"] as Dictionary).duplicate()
	tokens.earned_keys = (raw["earned_keys"] as Dictionary).duplicate()
	tokens.pending = (raw["pending"] as Dictionary).duplicate(true)
	tokens.reroll_nonce = int(raw["reroll_nonce"])
	for offer: Variant in raw["rerolled_offers"]:
		tokens.rerolled_offers.append(String(offer))
	tokens._log.load_dict(raw["processed"] as Dictionary)
	return tokens


## "" or the first problem of a saved section, checked against the data.
static func problem_with(raw: Dictionary, p_data: HllSocialData) -> String:
	var shape := HllSchema.validate(raw, schema())
	if not shape.is_empty():
		return shape
	var spend: Dictionary = p_data.tokens["spend"]
	if int(raw["balance"]) > int(p_data.tokens["balance_cap"]):
		return "the balance is over the cap"
	if int(raw["earned_today"]) > int(p_data.tokens["daily_earn_cap"]):
		return "earned more than the day allows"
	for counts: Dictionary in [raw["spent_today"], raw["spent_generation"]]:
		for id: String in counts:
			if not spend.has(id):
				return "unknown spend %s" % id
	if (raw["earned_keys"] as Dictionary).size() > int(p_data.tokens["max_earn_keys"]):
		return "too many earned keys"
	var pending: Dictionary = raw["pending"]
	if not pending.is_empty():
		var directive: Variant = pending.get("directive")
		if directive != DIRECTIVE_FORCE and directive != DIRECTIVE_REROLL:
			return "unknown directive"
		if not pending.has("day") or not (pending["day"] is int or pending["day"] is float):
			return "the directive has no day"
	return ""


static func schema() -> Dictionary:
	var counts := {
		"type": "dict",
		"max": 16,
		"key_max": 64,
		"values": {"type": "int", "min": 0, "max": 1000},
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"balance",
			"earned_day",
			"earned_today",
			"spent_day",
			"spent_today",
			"spent_generation",
			"earned_keys",
			"pending",
			"reroll_nonce",
			"rerolled_offers",
			"processed"
		],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"balance": {"type": "int", "min": 0, "max": 99},
			"earned_day": {"type": "int", "min": -1, "max": HllSaveCodec.MAX_DAY},
			"earned_today": {"type": "int", "min": 0, "max": 99},
			"spent_day": {"type": "int", "min": -1, "max": HllSaveCodec.MAX_DAY},
			"spent_today": counts,
			"spent_generation": counts,
			"earned_keys":
			{
				"type": "dict",
				"max": 1024,
				"key_max": 140,
				"values": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			},
			"pending":
			{
				"type": "dict",
				"max": 6,
				"key_max": 16,
				"values": {"type": "value", "max_depth": 1, "max_string": 64},
			},
			"reroll_nonce": {"type": "int", "min": 0, "max": 1000000},
			"rerolled_offers":
			{
				"type": "array",
				"max": MAX_REROLLED,
				"items": {"type": "string", "pattern": HllSocialData.ID_PATTERN},
			},
			"processed": HllSocialEvents.Log.schema(),
		},
	}


static func empty_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"balance": 0,
		"earned_day": -1,
		"earned_today": 0,
		"spent_day": -1,
		"spent_today": {},
		"spent_generation": {},
		"earned_keys": {},
		"pending": {},
		"reroll_nonce": 0,
		"rerolled_offers": [],
		"processed": {},
	}


func _roll_day(day: int) -> void:
	if earned_day != day:
		earned_day = day
		earned_today = 0


func _phase_allowed(spec: Dictionary, phase: Phase.Id) -> bool:
	for name: String in spec["phases"]:
		if HllSocialData.PHASE_NAMES.get(name, -1) == phase:
			return true
	return false
