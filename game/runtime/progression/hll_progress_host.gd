class_name HllProgressHost
extends RefCounted
## The host's front door for rewards and upgrades (D080, D081). Clients may only ask to
## buy an upgrade; they can never claim a reward. A reward is paid by the host itself from a
## mission outcome it observed (`report_outcome`), under an id built from the generation,
## day, mission and attempt, so a retried mission or a replayed message cannot pay twice.
##
## A client request is {"request_id": int, "kind": "buy_upgrade", "id": String}. It is
## checked for shape, size, sender, phase and rate. A request id is handled once per player:
## a repeat gets the stored verdict and does not run again, even after a reconnect (the
## HllRequestBook is keyed by player id, not peer id). A refusal changes nothing.

const KIND_BUY_UPGRADE: String = "buy_upgrade"
## The morning card (RESULT) is where a night's haul is spent; day and sunset are the quiet
## hours of the next day.
const BUY_PHASES: Array[Phase.Id] = [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.RESULT]
const MAX_REQUEST_ID: int = 2147483647
const MAX_ID_LENGTH: int = 64

var progress: HllCampaignProgress
var requests: HllRequestBook = HllRequestBook.new()
var limiter: HllRateLimiter = HllRateLimiter.new(6.0, 1.0)
var generation: int = 1


func _init(p_progress: HllCampaignProgress, p_generation: int = 1) -> void:
	progress = p_progress
	generation = p_generation


## Pays the reward of a mission the host just saw end. `attempt` counts tries of the same
## mission on the same day (1 for the first). Returns the payout, or DUPLICATE when this
## attempt was already paid. The result's `notices` are for the players to apply.
func report_outcome(
	mission: StringName, outcome: StringName, day: int, attempt: int, actors: Array[StringName]
) -> HllProgressResult:
	if day < 0 or day > HllSaveCodec.MAX_DAY or attempt < 1 or attempt > 999:
		return HllProgressResult.refuse(HllProgressResult.Status.INVALID, "bad day or attempt")
	var reward_id := HllProgressData.make_reward_id(generation, day, mission, attempt)
	return progress.award(reward_id, mission, outcome, actors)


## One client request. `player_id` is the session player (stable across reconnects),
## `actor` the character it controls and `party` the actors in the game now.
func handle(
	player_id: int,
	actor: StringName,
	request: Variant,
	phase: Phase.Id,
	now_msec: int,
	party: Array[StringName]
) -> HllProgressResult:
	var shape := _shape_problem(request)
	if not shape.is_empty():
		return HllProgressResult.refuse(HllProgressResult.Status.INVALID, shape)
	var body: Dictionary = request
	var request_id: int = body["request_id"]
	var stored := requests.recall(player_id, request_id)
	if not stored.is_empty():
		return _replay(stored)
	if not limiter.allow(player_id, now_msec):
		return HllProgressResult.refuse(HllProgressResult.Status.RATE_LIMITED, "too many requests")
	if not party.has(actor):
		return HllProgressResult.refuse(HllProgressResult.Status.NOT_OWNER, "not in this party")
	if not BUY_PHASES.has(phase):
		return _remembered(
			player_id,
			request_id,
			HllProgressResult.refuse(HllProgressResult.Status.WRONG_PHASE, "not now")
		)
	var result := progress.buy_upgrade(StringName(body["id"] as String))
	return _remembered(player_id, request_id, result)


func _remembered(player_id: int, request_id: int, result: HllProgressResult) -> HllProgressResult:
	requests.remember(player_id, request_id, result.to_verdict())
	return result


func _replay(stored: Dictionary) -> HllProgressResult:
	if not stored.has("status"):
		return HllProgressResult.refuse(
			HllProgressResult.Status.INVALID, String(stored.get("reason", "stale request id"))
		)
	var again := HllProgressResult.new()
	again.status = int(stored["status"]) as HllProgressResult.Status
	again.message = String(stored.get("reason", ""))
	again.reward_id = String(stored.get("reward_id", ""))
	again.duplicate = true
	return again


static func _shape_problem(request: Variant) -> String:
	if not request is Dictionary:
		return "request is not a dictionary"
	var body: Dictionary = request
	if body.size() != 3:
		return "request has the wrong fields"
	var request_id: Variant = body.get("request_id")
	if not request_id is int or int(request_id) < 1 or int(request_id) > MAX_REQUEST_ID:
		return "bad request id"
	var kind: Variant = body.get("kind")
	if not kind is String or kind != KIND_BUY_UPGRADE:
		return "unknown request kind"
	var id: Variant = body.get("id")
	if not id is String or (id as String).length() > MAX_ID_LENGTH:
		return "bad id"
	if RegEx.create_from_string(HllProgressData.ID_PATTERN).search(id as String) == null:
		return "bad id"
	return ""
