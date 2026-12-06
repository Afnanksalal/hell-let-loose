class_name HllHomeFront
extends RefCounted
## The game's side of the household: it owns the HllHouseHost on the authority (solo or
## the host of a co-op game), gives each player's house scene its link, and carries the
## household over the network. The game calls `begin`, `enter_phase` and `advance`; the
## house scene only ever sees an HllHouseLink.
##
## Authority: requests arrive as HllNet actions (`house_act`, `house_seen`,
## `bedtime_result`), each with a spec that fixes the schema, the phases and the baby the
## sender may act for. Every accepted request is answered to everyone as a state event
## carrying the sender's peer id and the household's answer; the scene of that peer picks
## its answer out. The household's view of each baby goes out twice a second.
##
## Client: the link sends the same three actions and shows the answers, events and views
## the host broadcasts. A client holds no household.
##
## The household is mirrored into the campaign (suspicion, flags, cookies) after each
## change, so the story keeps reading the campaign as before.

## The household accepted a verb for a baby (not a claim of being seen). The game turns it into
## a memory (HllGrowthFront.note_verb).
signal verb_accepted(verb: StringName, baby: StringName, kind: StringName)
## A baby walked into a room (the host measured it). The game turns it into a discovery.
signal room_entered(baby: StringName, room: StringName)

const ACT_KIND: StringName = &"house_act"
const SEEN_KIND: StringName = &"house_seen"
const BEDTIME_KIND: StringName = &"bedtime_result"
const POSITION_KIND: StringName = &"house_pos"
const VIEW_KIND: StringName = &"house_view"
const EVENTS_KIND: StringName = &"house_events"
const HOUSE_PHASES: Array[int] = [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.DAWN]
const SEEN_PHASES: Array[int] = [Phase.Id.DAY, Phase.Id.SUNSET]
const BEDTIME_PHASES: Array[int] = [Phase.Id.SUNSET]
const DOG_VERBS: Array[StringName] = [&"feed_dog", &"pet_dog"]
## Least time between two requests of one kind from one player.
const ACT_GAP_MSEC: int = 60
const SEEN_GAP_MSEC: int = 1500
const VIEW_EVERY_MSEC: int = 500
## A client tells the host where its baby is this often (household time).
const POSITION_EVERY_MSEC: int = 400
const MAX_WORLD: float = 4000.0

var host: HllHouseHost
## True on the host and in a solo game.
var authority: bool = true
var coop: bool = false
## The baby this peer plays, or &"" for a helper with no baby.
var actor: StringName = &""
## The link of this peer's house scene.
var link: HllHouseLink
## The household's equipment, set on the engine after every setup (carry_extra, night_sight).
var progress: HllCampaignProgress
## The life stage's rules and the elders' help for the household (D225), set like progress.
var life: HllLifeEffects
## The battle sections of the save. The household's body states live in its `effects` section.
var arena: HllBattleSections
## The neighbour of the day, set by the game (HllWorldFront.visitor) before `begin` (D243).
var visitor: HllVisitor

var _net: HllNet
var _campaign: CampaignState
var _habits: HllMemory
var _local: HllLocalHouse
var _clock_msec: int = 0
## peer id -> the baby it plays; pid -> the same.
var _peer_actor: Dictionary = {}
var _pid_actor: Dictionary = {}
var _reports: Dictionary = {}
var _view_at: int = -VIEW_EVERY_MSEC
var _dirty: bool = false
var _position_at: int = -POSITION_EVERY_MSEC


func _init(p_net: HllNet) -> void:
	_net = p_net


# --- starting ------------------------------------------------------------------------


## Starts the household of `babies` on the authority. `saved` is a loaded save ({household,
## items}) or empty for a new game. Returns "" or what went wrong with the save; a save the
## household refuses starts a new household and says why.
func begin(
	p_campaign: CampaignState,
	p_habits: HllMemory,
	babies: Array[StringName],
	p_actor: StringName,
	saved: Dictionary = {}
) -> String:
	authority = true
	_campaign = p_campaign
	_habits = p_habits
	actor = p_actor
	_clock_msec = 0
	_reports.clear()
	host = HllHouseHost.new(Callable(self, "household_msec"))
	var problem := host.setup(p_campaign.rng_seed, babies)
	assert(problem.is_empty(), problem)
	var refused := ""
	if not saved.is_empty():
		refused = host.restore(saved["household"], saved["items"])
		if refused.is_empty() and not _follows(p_campaign.day_index):
			refused = "the saved household is from another day"
			host.setup(p_campaign.rng_seed, babies)
	_equip_engine()
	if saved.is_empty() or not refused.is_empty():
		host.engine.day = p_campaign.day_index
	_local = HllLocalHouse.new(host, actor, _changed)
	link = _local.link
	host.engine.mirror_to(_campaign)
	_local.refresh()
	return refused


## What every new household engine needs from the game: the equipment, the body states (the
## `effects` section of the save, D203) and the room signal.
func _equip_engine() -> void:
	host.visitor = visitor
	var engine := host.engine
	engine.progress = progress
	engine.life = life
	if arena != null:
		var problem := arena.attach_effects(engine)
		if not problem.is_empty():
			push_warning("HllHomeFront: the saved body states were not used: %s" % problem)
	else:
		engine.enable_effects()
	engine.room_entered.connect(room_entered.emit)


## True when the household can go on into the day `day`: it is that day already, or the
## results of the day before.
func _follows(day: int) -> bool:
	var engine := host.engine
	if engine.phase == Phase.Id.DAY:
		return engine.day == day
	return engine.phase == Phase.Id.RESULT and engine.day + 1 == day


## A story choice changed the campaign: the household takes it in, and the campaign then
## shows the household again.
func adopt_story() -> void:
	if not authority or host == null:
		return
	host.engine.adopt_story(_campaign, actor if actor != &"" else host.babies()[0])
	host.engine.mirror_to(_campaign)
	_local.refresh()
	_dirty = true


## Starts a client's side: no household, a link that talks to the host.
func begin_client(p_campaign: CampaignState, p_actor: StringName) -> void:
	authority = false
	_campaign = p_campaign
	actor = p_actor
	host = null
	_local = null
	link = HllHouseLink.new(_send_act, _send_position, _send_seen)


## Who plays which baby: peers (peer id -> {pid, ...}) and owners (baby id -> peer id).
func seat(peers: Dictionary, owners: Dictionary) -> void:
	_peer_actor.clear()
	_pid_actor.clear()
	for baby: Variant in owners:
		var peer_id: int = owners[baby]
		_peer_actor[peer_id] = StringName(baby)
		var pid := int(peers.get(peer_id, {}).get("pid", 0))
		if pid > 0:
			_pid_actor[pid] = StringName(baby)


## Registers the household's requests on the host's request table, each with the schema,
## phases and owner it needs.
func register(net: HllNet) -> void:
	_register(net, ACT_KIND, _act_spec(), _on_act)
	_register(net, SEEN_KIND, _seen_spec(), _on_seen)
	_register(net, BEDTIME_KIND, _bedtime_spec(), _on_bedtime)
	_register(net, POSITION_KIND, _position_spec(), _on_position)


func _register(net: HllNet, kind: StringName, spec: HllActionSpec, handler: Callable) -> void:
	var problem := net.register_action(kind, spec, handler)
	assert(problem.is_empty(), problem)


# --- the clock -----------------------------------------------------------------------


## The household clock, in msec. It only moves when the game does, so a pause is not
## household time.
func household_msec() -> int:
	return _clock_msec


## Moves the household on by `seconds` of game time. On the authority the household acts on
## it (needs drain, the parent walks, suspicion eases) and the players hear what happened.
func advance(seconds: float) -> void:
	_clock_msec += roundi(maxf(seconds, 0.0) * 1000.0)
	if not authority or host == null:
		return
	var result := _local.tick()
	if not result.events.is_empty():
		_dirty = true
		_broadcast_events(HllHouseHost.public_events(result))
	host.engine.mirror_to(_campaign)
	if coop and (_dirty or _clock_msec - _view_at >= VIEW_EVERY_MSEC):
		_broadcast_views()


## Follows the game into `phase` on `day`. Returns the household's answer; a phase it cannot
## follow is a bug in the caller.
func enter_phase(phase: Phase.Id, day: int) -> HllHouseholdResult:
	_reports.clear()
	var result := host.enter_phase(phase, day)
	host.engine.mirror_to(_campaign)
	_local.refresh()
	_dirty = true
	return result


## A household that lost step with the game (a game resumed from a checkpoint starts in the
## middle of a day) starts again as a new household of `day`, walked through the phases
## before `phase`, so it can follow the game from there.
func catch_up(phase: Phase.Id, day: int) -> void:
	var babies := host.babies()
	var old_engine := host.engine
	var problem := host.setup(_campaign.rng_seed, babies)
	assert(problem.is_empty(), problem)
	if arena != null:
		arena.capture_effects(old_engine)
	_equip_engine()
	host.engine.day = day
	for step: Phase.Id in Phase.CYCLE:
		if step == phase:
			break
		if step != Phase.Id.DAY:
			host.enter_phase(step, day)
	if phase != Phase.Id.DAY:
		host.enter_phase(phase, day)
	host.engine.mirror_to(_campaign)
	_local.refresh()
	_dirty = true


# --- the authority's requests --------------------------------------------------------


## Something the household did for one of the babies: the campaign follows it, and feeding
## or petting the dog is practising the dog habit.
func _changed(
	verb: StringName, result: HllHouseholdResult, baby: StringName = &"", kind: StringName = &""
) -> void:
	host.engine.mirror_to(_campaign)
	if result.ok() and DOG_VERBS.has(verb):
		HllLoopRules.practise(_habits, _campaign, HllLoopRules.HABIT_DOG)
	if result.ok() and verb != &"seen":
		verb_accepted.emit(verb, baby if baby != &"" else actor, kind)
	_dirty = true


## The household forgets the dog when the morning's habit check says the dog forgot the
## baby (the campaign is where that is decided).
func adopt_campaign() -> void:
	if host != null and host.engine.dog_friend and not _campaign.has_flag(&"dog_friend"):
		host.engine.dog_friend = false


func _on_act(sender: int, payload: Dictionary) -> Variant:
	var baby := StringName(payload["actor"])
	var data := payload.duplicate()
	data.erase("actor")
	var result := host.act(baby, data)
	_changed(StringName(payload["verb"]), result, baby, StringName(payload.get("kind", "")))
	if baby == actor:
		_local.refresh()
	payload["peer"] = sender
	payload["answer"] = HllHouseHost.answer_of(result)
	return true


func _on_seen(sender: int, payload: Dictionary) -> Variant:
	var baby := StringName(payload["actor"])
	host.report_position(baby, Vector2(float(payload["x"]), float(payload["y"])))
	var info := host.claim_seen(baby, bool(payload["bedtime"]))
	var result: HllHouseholdResult = info.get("result")
	info.erase("result")
	_changed(&"seen", result if result != null else HllHouseholdResult.new())
	payload["peer"] = sender
	payload["info"] = info
	if result != null:
		payload["events"] = HllHouseHost.public_events(result)
	return true


## One baby says whether it got out of its room at bedtime. The household decides: the baby
## is out only when the host saw it leave the nursery. The night goes ahead when any baby
## got out; when none did, everyone was caught in bed.
func bedtime_report(baby: StringName, pos: Vector2, claimed: bool) -> String:
	if _reports.has(baby):
		return "already reported"
	host.report_position(baby, pos)
	var escaped := claimed and host.escaped(baby)
	_reports[baby] = escaped
	if escaped:
		HllLoopRules.practise(_habits, _campaign, HllLoopRules.HABIT_SNEAK)
	if _reports.size() >= host.babies().size():
		var any_out := _reports.values().has(true)
		_campaign.set_q(&"bedtime_caught", not any_out)
	return ""


func _on_bedtime(_sender: int, payload: Dictionary) -> Variant:
	var problem := bedtime_report(
		StringName(payload["actor"]),
		Vector2(float(payload["x"]), float(payload["y"])),
		bool(payload["escaped"])
	)
	return problem if not problem.is_empty() else true


# --- broadcasting ----------------------------------------------------------------------


func _broadcast_views() -> void:
	_view_at = _clock_msec
	_dirty = false
	var views := host.snapshots()
	_net.broadcast_event(VIEW_KIND, {"views": views, "at": _clock_msec})


func _broadcast_events(events: Array[Dictionary]) -> void:
	if coop:
		_net.broadcast_event(EVENTS_KIND, {"events": events})


## A client reacts to what the host announced. Returns true when the event was ours.
func on_net_event(kind: StringName, payload: Dictionary) -> bool:
	match kind:
		ACT_KIND:
			if int(payload.get("peer", -1)) == _net.local_id() and link != null:
				link.receive_answer(String(payload.get("id", "")), payload.get("answer", {}))
			return true
		SEEN_KIND:
			if int(payload.get("peer", -1)) == _net.local_id() and link != null:
				link.receive_caught(payload.get("info", {}))
			return true
		VIEW_KIND:
			if not authority and link != null:
				var mine: Variant = payload.get("views", {}).get(String(actor))
				if mine is Dictionary:
					link.receive_view(mine)
			return true
		POSITION_KIND:
			return true
		EVENTS_KIND:
			if not authority and link != null:
				link.receive_events(_mine(payload.get("events", [])))
			return true
	return false


func _mine(events: Array) -> Array:
	var out: Array = []
	for event: Dictionary in events:
		if not event.has("actor") or StringName(event["actor"]) == actor:
			out.append(event)
	return out


# --- the client's messages --------------------------------------------------------------


func _send_act(payload: Dictionary) -> void:
	if actor == &"":
		link.receive_answer(
			String(payload["id"]),
			{"ok": false, "code": 1, "reason": "Helpers cheer from the sidelines.", "events": []}
		)
		return
	var message := payload.duplicate()
	message["actor"] = String(actor)
	_net.request_action(ACT_KIND, message)


func _send_seen(bedtime: bool, pos: Vector2) -> void:
	if actor == &"":
		return
	_net.request_action(
		SEEN_KIND, {"actor": String(actor), "bedtime": bedtime, "x": pos.x, "y": pos.y}
	)


## A client's baby moved. The host is told a few times a second, which is enough for the
## rooms and the reach it measures (and it clamps every report to a walk anyway).
func _send_position(pos: Vector2) -> void:
	if actor == &"" or _clock_msec - _position_at < POSITION_EVERY_MSEC:
		return
	_position_at = _clock_msec
	_net.request_action(POSITION_KIND, {"actor": String(actor), "x": pos.x, "y": pos.y})


func _on_position(_sender: int, payload: Dictionary) -> Variant:
	host.report_position(
		StringName(payload["actor"]), Vector2(float(payload["x"]), float(payload["y"]))
	)
	return true


## Tells the host how bedtime went for this baby. A solo game and the host decide on the
## spot; a client asks.
func report_bedtime(escaped: bool, pos: Vector2) -> void:
	if authority:
		bedtime_report(actor, pos, escaped)
	elif actor != &"":
		_net.request_action(
			BEDTIME_KIND, {"actor": String(actor), "escaped": escaped, "x": pos.x, "y": pos.y}
		)


# --- specs --------------------------------------------------------------------------------


func _owner_check(pid: int, value: Variant) -> bool:
	return value is String and _pid_actor.get(pid, &"") == StringName(value)


func _act_spec() -> HllActionSpec:
	var short := {"type": "string", "max": HllHouseHost.MAX_KIND_LENGTH}
	var spec := (
		HllActionSpec
		. with_schema(
			{
				"type": "dict",
				"strict": true,
				"required": ["actor", "id", "verb", "x", "y"],
				"fields":
				{
					"actor": {"type": "string", "pattern": HllHouseholdEngine.ID_PATTERN},
					"id": {"type": "string", "min": 1, "max": HllHouseholdEngine.MAX_ID_LENGTH},
					"verb": {"type": "string", "max": HllHouseHost.MAX_KIND_LENGTH},
					"kind": short,
					"at": short,
					"spot": short,
					"target": short,
					"x": {"type": "number", "min": -MAX_WORLD, "max": MAX_WORLD},
					"y": {"type": "number", "min": -MAX_WORLD, "max": MAX_WORLD},
				},
			}
		)
	)
	_shape(spec, HOUSE_PHASES, ACT_GAP_MSEC)
	return spec


func _seen_spec() -> HllActionSpec:
	var spec := (
		HllActionSpec
		. with_schema(
			{
				"type": "dict",
				"strict": true,
				"required": ["actor", "bedtime", "x", "y"],
				"fields":
				{
					"actor": {"type": "string", "pattern": HllHouseholdEngine.ID_PATTERN},
					"bedtime": {"type": "bool"},
					"x": {"type": "number", "min": -MAX_WORLD, "max": MAX_WORLD},
					"y": {"type": "number", "min": -MAX_WORLD, "max": MAX_WORLD},
				},
			}
		)
	)
	_shape(spec, SEEN_PHASES, SEEN_GAP_MSEC)
	return spec


func _position_spec() -> HllActionSpec:
	var spec := (
		HllActionSpec
		. with_schema(
			{
				"type": "dict",
				"strict": true,
				"required": ["actor", "x", "y"],
				"fields":
				{
					"actor": {"type": "string", "pattern": HllHouseholdEngine.ID_PATTERN},
					"x": {"type": "number", "min": -MAX_WORLD, "max": MAX_WORLD},
					"y": {"type": "number", "min": -MAX_WORLD, "max": MAX_WORLD},
				},
			}
		)
	)
	_shape(spec, HOUSE_PHASES, POSITION_EVERY_MSEC / 2)
	return spec


func _bedtime_spec() -> HllActionSpec:
	var spec := (
		HllActionSpec
		. with_schema(
			{
				"type": "dict",
				"strict": true,
				"required": ["actor", "escaped", "x", "y"],
				"fields":
				{
					"actor": {"type": "string", "pattern": HllHouseholdEngine.ID_PATTERN},
					"escaped": {"type": "bool"},
					"x": {"type": "number", "min": -MAX_WORLD, "max": MAX_WORLD},
					"y": {"type": "number", "min": -MAX_WORLD, "max": MAX_WORLD},
				},
			}
		)
	)
	_shape(spec, BEDTIME_PHASES, 0)
	return spec


## The parts every household request shares: a running game, the phases it is for, and the
## baby the sender plays.
func _shape(spec: HllActionSpec, phases: Array[int], gap_msec: int) -> void:
	spec.require_running = true
	spec.phases = phases
	spec.owner_field = "actor"
	spec.owner_check = _owner_check
	spec.min_interval_msec = gap_msec
