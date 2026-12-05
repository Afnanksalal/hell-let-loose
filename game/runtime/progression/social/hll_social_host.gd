class_name HllSocialHost
extends RefCounted
## The host's front door for the social systems (D160 to D163). A client may ask for three
## things: use a keepsake, spend story tokens, or ask a mentor for something. A client can never
## report an event, set trust or earn a token: those come only from what the host observes
## (see HllSocialState.observe and apply_trust).
##
## A client request is {"request_id": int, "kind": String, "id": String, "use": String,
## "arg": String}, checked for shape, size, sender, ownership, phase and rate. A request id is
## handled once per player: a repeat gets the stored verdict, even after a reconnect (the
## HllRequestBook is keyed by player id, not peer id). A refusal changes nothing.
##
## kind            id            use                 arg
## use_keepsake    keepsake id   restore_memory      the memory id
##                               unlock_callback     the callback scene id
##                               boost_bond          "actor|other" (the sender is one of them)
## spend_token     spend id      (empty)             storylet, offered scene or "mentor|mode|more"
## ask_mentor      mentor id     teach / quest /     the lesson, nothing, or the battle id
##                               assist

const KIND_USE_KEEPSAKE: String = "use_keepsake"
const KIND_SPEND_TOKEN: String = "spend_token"
const KIND_ASK_MENTOR: String = "ask_mentor"
const KINDS: Array[String] = [KIND_USE_KEEPSAKE, KIND_SPEND_TOKEN, KIND_ASK_MENTOR]
const KEEPSAKE_PHASES: Array[Phase.Id] = [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.DAWN]
const TEACH_PHASES: Array[Phase.Id] = [Phase.Id.DAY, Phase.Id.SUNSET]
const ASSIST_PHASES: Array[Phase.Id] = [Phase.Id.DAY, Phase.Id.NIGHT]
const MAX_REQUEST_ID: int = 2147483647
const ID_TEXT: String = "^[a-z][a-z0-9_]{0,63}$"
const USE_TEXT: String = "^[a-z_]{0,32}$"
const ARG_TEXT: String = "^[a-z0-9_|]{0,140}$"

var social: HllSocialState
var requests: HllRequestBook = HllRequestBook.new()
var limiter: HllRateLimiter = HllRateLimiter.new(6.0, 1.0)


func _init(p_social: HllSocialState) -> void:
	social = p_social


## One client request. `player_id` is the session player (stable across reconnects), `actor`
## the character it controls and `party` the characters in the game now.
func handle(
	player_id: int,
	actor: StringName,
	request: Variant,
	phase: Phase.Id,
	now_msec: int,
	party: Array[StringName],
	state: CampaignState,
	book: HllMemoryBook
) -> HllSocialResult:
	var shape := _shape_problem(request)
	if not shape.is_empty():
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, shape)
	var body: Dictionary = request
	var request_id: int = body["request_id"]
	var stored := requests.recall(player_id, request_id)
	if not stored.is_empty():
		return HllSocialResult.from_verdict(stored)
	if not limiter.allow(player_id, now_msec):
		return HllSocialResult.refuse(HllSocialResult.Status.RATE_LIMITED, "too many requests")
	if not party.has(actor):
		return HllSocialResult.refuse(HllSocialResult.Status.NOT_OWNER, "not in this party")
	var event_id := "g%d_d%d_p%d_r%d" % [social.generation, state.day_index, player_id, request_id]
	var result := _route(actor, body, phase, event_id, state, book)
	requests.remember(player_id, request_id, result.to_verdict())
	return result


static func _shape_problem(request: Variant) -> String:
	if not request is Dictionary:
		return "request is not a dictionary"
	var body: Dictionary = request
	if body.size() != 5:
		return "request has the wrong fields"
	var request_id: Variant = body.get("request_id")
	if not request_id is int or int(request_id) < 1 or int(request_id) > MAX_REQUEST_ID:
		return "bad request id"
	var kind: Variant = body.get("kind")
	if not kind is String or not KINDS.has(kind as String):
		return "unknown request kind"
	var checks: Dictionary = {"id": ID_TEXT, "use": USE_TEXT, "arg": ARG_TEXT}
	for field: String in checks:
		var value: Variant = body.get(field)
		if (
			not value is String
			or RegEx.create_from_string(checks[field]).search(value as String) == null
		):
			return "bad %s" % field
	return ""


func _route(
	actor: StringName,
	body: Dictionary,
	phase: Phase.Id,
	event_id: String,
	state: CampaignState,
	book: HllMemoryBook
) -> HllSocialResult:
	var id := StringName(body["id"] as String)
	var arg: String = body["arg"]
	match body["kind"]:
		KIND_USE_KEEPSAKE:
			if not KEEPSAKE_PHASES.has(phase):
				return HllSocialResult.refuse(HllSocialResult.Status.WRONG_PHASE, "not now")
			if body["use"] == String(HllSocialData.USE_BOND) and not _involves(actor, arg):
				return HllSocialResult.refuse(HllSocialResult.Status.NOT_OWNER, "not your bond")
			return social.use_keepsake(
				id, StringName(body["use"] as String), arg, event_id, state, book
			)
		KIND_SPEND_TOKEN:
			return social.spend_token(id, arg, actor, phase, event_id, state)
	return _ask_mentor(actor, id, body["use"] as String, arg, phase, event_id, state)


func _ask_mentor(
	actor: StringName,
	mentor_id: StringName,
	mode: String,
	arg: String,
	phase: Phase.Id,
	event_id: String,
	state: CampaignState
) -> HllSocialResult:
	var allowed: Array = []
	match mode:
		"teach", "quest":
			allowed = TEACH_PHASES
		"assist":
			allowed = ASSIST_PHASES
		_:
			return HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "unknown way to ask")
	if not allowed.has(phase):
		return HllSocialResult.refuse(HllSocialResult.Status.WRONG_PHASE, "not now")
	if mode == "teach":
		return social.mentor_teach(mentor_id, actor, StringName(arg), event_id, state)
	if mode == "quest":
		return social.mentor_quest(mentor_id, event_id, state)
	return social.mentor_assist(mentor_id, arg, event_id, state)


static func _involves(actor: StringName, pair: String) -> bool:
	return (pair.split("|") as Array).has(String(actor))
