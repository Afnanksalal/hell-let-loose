class_name HllFoe
extends RefCounted
## The enemy of one night, as the live battle sees it (D201). It is either a classic enemy of
## the registry or a boss of the boss layer (`HllBossBattle`), and the battle scene and the
## networked battle treat both alike: they ask it to tick the round, to name the defense chart
## and the intent, and to say which fight sequence this round asks for.
##
## Authority (solo or host): `start_classic` or `start_boss` builds the engine. A boss fight is
## driven only through `tick`, so the boss can plan the next round.
##
## Client: a peer that has no engine builds a stand-in with `for_client` and feeds it the `foe`
## part of every battle view (`apply_view`). The view carries what a screen needs to play the
## round: the boss's name, weak spot, the announced intent, the sequence it asks for, the
## defense chart and the boss's own statuses. It never carries anything a client could use to
## pick an easier sequence: the host plans the kind itself and checks every log against it.

const KIND_CLASSIC: StringName = &"classic"
const KIND_BOSS: StringName = &"boss"
const MAX_CHART_NOTES: int = 64
const MAX_STATUSES: int = 16
const MAX_SAID: int = 6
const SAID_TYPES: Array[StringName] = [&"bark", &"phase", &"quirk"]
const STAGGERED_KEY: String = "battle.intent.staggered"
const PHASE_KEY: String = "battle.boss.phase"
const WEAK_KEY: String = "battle.boss.weak_open"

var kind: StringName = KIND_CLASSIC
var enemy: HllEnemy = null
## The engine, on the authority. Null on a client.
var engine: HllBattleEngine = null
var boss: HllBossBattle = null
## Why the fight could not start (an engine or boss error code), or empty.
var error: StringName = &""
## Statuses the shipped content does not know (the boss's own), by id, for the stage.
var statuses: Dictionary = {}

var _extra_statuses: Array[Dictionary] = []
var _defense: HllMove = null
var _label: String = ""
var _sequence: StringName = &""
var _plan_round: int = 0
var _said: Array[Dictionary] = []
var _said_total: int = 0
var _phase_name: String = ""
var _phases: int = 1
var _exposed: bool = false
var _lines_shown: int = 0


## A fight against a classic enemy of the registry, on the engine tables of the live game.
static func start_classic(
	enemy: HllEnemy,
	seed_value: int,
	seats: Array[HllBattleParticipant],
	progress: HllCampaignProgress = null,
	round_msec: int = 0,
	start_msec: int = 0
) -> HllFoe:
	var foe := HllFoe.new()
	foe.enemy = enemy
	foe.engine = HllBattleEngine.new()
	foe.engine.progress = progress
	if round_msec > 0:
		foe.engine.round_msec = round_msec
	foe.error = foe.engine.setup(
		seed_value,
		seats,
		enemy,
		HllEffectsBattle.shared().moves(),
		HllEffectsBattle.shared().statuses(),
		HllEffectsBattle.shared().combos(),
		start_msec
	)
	return foe


## The authority's foe of a night: the boss of `plan` when there is one (HllFoeDesk), else the
## classic enemy `enemy_id`. An unknown enemy gives a foe with no enemy, which the battle refuses.
static func for_night(
	enemy_id: StringName,
	plan: HllFoeDesk.Plan,
	seed_value: int,
	seats: Array[HllBattleParticipant],
	progress: HllCampaignProgress,
	round_msec: int,
	start_msec: int
) -> HllFoe:
	if plan != null:
		var setup := plan.setup(seed_value, seats)
		setup.start_msec = start_msec
		setup.round_msec = round_msec
		setup.progress = progress
		return start_boss(setup)
	var known := HllBattleData.enemy(enemy_id)
	if known == null:
		return HllFoe.new()
	return start_classic(known, seed_value, seats, progress, round_msec, start_msec)


## A boss fight from a prepared setup. The household's lent skills are legal in it.
static func start_boss(setup: HllBossBattle.Setup) -> HllFoe:
	var foe := HllFoe.new()
	foe.kind = KIND_BOSS
	setup.arsenal = HllEffectsBattle.shared()
	var fight := HllBossBattle.start(setup)
	foe.error = fight.error
	if fight.error != &"":
		return foe
	foe.boss = fight
	foe.engine = fight.engine
	foe.enemy = fight.enemy
	var shipped := HllEffectsBattle.shared().statuses()
	for id: StringName in fight.status_table():
		if not shipped.has(id):
			var status := fight.status_table()[id] as HllStatus
			foe.statuses[id] = status
			foe._extra_statuses.append(
				{"id": String(id), "name": status.display_name, "icon": status.icon_text}
			)
	foe._extra_statuses.resize(mini(foe._extra_statuses.size(), MAX_STATUSES))
	return foe


## The foe of a peer that has no engine. `enemy_id` is the id the host announced: a classic
## enemy is read from the registry, anything else is a boss the first view describes.
static func for_client(enemy_id: StringName) -> HllFoe:
	var known := HllBattleData.enemy(enemy_id)
	var foe := HllFoe.new()
	if known != null:
		foe.enemy = known
		return foe
	foe.kind = KIND_BOSS
	foe.enemy = HllEnemy.new()
	foe.enemy.id = enemy_id
	foe.enemy.display_name = String(enemy_id).capitalize()
	return foe


func is_boss() -> bool:
	return kind == KIND_BOSS


## True when this foe has the data it needs to be drawn: always for a classic enemy, and for a
## boss on a client once a view described it.
func is_ready() -> bool:
	return not is_boss() or boss != null or _plan_round > 0


## Advances the host clock. Returns true when a round resolved. A boss fight must go through
## here and never through `engine.tick`.
func tick(now_msec: int) -> bool:
	if boss != null:
		return boss.tick(now_msec)
	return engine != null and engine.tick(now_msec)


## A move by id: the foe's own and the lent skills first, then the shipped ones.
func move(id: StringName) -> HllMove:
	if boss != null:
		var own := boss.move_table().get(id) as HllMove
		if own != null:
			return own
	elif _defense != null and _defense.id == id:
		return _defense
	return HllBattleData.move(id)


## The move whose chart the party defends this round, or null when it has none.
func defense_move(intent: Dictionary) -> HllMove:
	if is_boss() and boss == null:
		return _defense if not intent.is_empty() else null
	return HllBattleView.defense_move(intent, enemy, self)


## Every status the stage may draw: the shipped ones and this foe's own.
func status_defs() -> Dictionary:
	var out := HllEffectsBattle.shared().statuses()
	out.merge(statuses, true)
	return out


## The announced action as a sentence. A boss writes its own telegraph; a staggered surge says so.
func intent_text(view: Dictionary, locale: HllLocale) -> String:
	var intent: Dictionary = view.get("intent", {})
	if intent.is_empty() or not is_boss():
		return ""
	if (
		int(intent["kind"]) == HllBattleIntent.Kind.SURGE
		and bool(intent["staggered"])
		and enemy != null
	):
		return (
			locale.text(STAGGERED_KEY, String(HllContent.UI_TEXTS[STAGGERED_KEY]))
			% enemy.surge_name
		)
	var label := boss.plan.label if boss != null and boss.plan != null else _label
	var phases := boss.def.phases.size() if boss != null else _phases
	if phases > 1 and not label.is_empty():
		var phase_name := boss.current_phase().display_name if boss != null else _phase_name
		label = locale.text(PHASE_KEY, String(HllContent.UI_TEXTS[PHASE_KEY])) % [phase_name, label]
	if (boss.is_exposed() if boss != null else _exposed) and not label.is_empty():
		return locale.text(WEAK_KEY, String(HllContent.UI_TEXTS[WEAK_KEY])) % label
	return label


# --- fight sequences -------------------------------------------------------------------


## The sequence kind this round asks for, or empty when the foe leaves the choice to the
## director (a classic enemy, or a round the boss has not planned).
func sequence_for(round_number: int) -> StringName:
	if boss != null:
		var plan := boss.plan
		return plan.sequence_id if plan != null and plan.round_number == round_number else &""
	if is_boss() and _plan_round == round_number:
		return _sequence
	return &""


## The director's plan with the kind the boss asked for. The seed and the difficulty stay the
## director's, so every peer plans the same pattern.
func shape_plan(plan: Dictionary, round_number: int) -> Dictionary:
	var wanted := sequence_for(round_number)
	if wanted == &"" or not HllSequenceRegistry.has(wanted):
		return plan
	var out := plan.duplicate()
	out["kind"] = wanted
	return out


# --- what is replicated ------------------------------------------------------------------


## Host: the part of the battle view that describes the boss. Empty for a classic enemy.
func view() -> Dictionary:
	if boss == null:
		return {}
	var snap: Dictionary = boss.snapshot()["boss"]
	var plan := boss.plan
	var defense := defense_move(engine.intent.to_dict())
	var said := _said_all()
	return {
		"id": String(enemy.id),
		"name": enemy.display_name,
		"look": String(enemy.look),
		"parts": Array(enemy.parts),
		"weakness": String(snap["weakness"]),
		"phase": int(snap["phase"]),
		"phase_name": String(snap["phase_name"]),
		"phases": int(snap["phases"]),
		"exposed": bool(snap["exposed"]),
		"adapt": int(snap["adapt_level"]),
		"round": plan.round_number,
		"sequence": String(plan.sequence_id),
		"label": plan.label,
		"surge_name": enemy.surge_name,
		"defense": _defense_wire(defense),
		"statuses": _extra_statuses.duplicate(true),
		"mechanic": snap["mechanic"],
		"said": _last_said(said),
		"said_total": said.size(),
	}


## Client: takes in the `foe` part of a view. Returns false when it describes no boss.
func apply_view(data: Dictionary) -> bool:
	if data.is_empty() or enemy == null:
		return false
	enemy.display_name = String(data["name"])
	enemy.look = StringName(data["look"])
	enemy.parts = PackedStringArray(data["parts"])
	enemy.weakness = StringName(data["weakness"])
	enemy.surge_name = String(data["surge_name"])
	_phase_name = String(data["phase_name"])
	_phases = int(data["phases"])
	_exposed = bool(data["exposed"])
	_plan_round = int(data["round"])
	_sequence = StringName(data["sequence"])
	_label = String(data["label"])
	_defense = _defense_from(data["defense"])
	enemy.moves = []
	if _defense != null:
		enemy.moves.append(_defense)
	statuses.clear()
	for entry: Dictionary in data["statuses"]:
		var status := HllStatus.new()
		status.id = StringName(entry["id"])
		status.display_name = String(entry["name"])
		status.icon_text = String(entry["icon"])
		statuses[status.id] = status
	_said = []
	for line: Dictionary in data["said"]:
		_said.append(line.duplicate())
	_said_total = int(data["said_total"])
	return true


## What the boss said since the caller last looked: `seen` is how many lines it has taken in.
## Returns {lines: [text], total}. A client reads the replicated tail; the authority its log.
func lines_since(seen: int) -> Dictionary:
	var all := _said_all()
	var total := all.size() if boss != null else _said_total
	var tail: Array[Dictionary] = _last_said(all) if boss != null else _said
	var out: Array[String] = []
	if total > seen:
		for entry in tail.slice(maxi(0, tail.size() - (total - seen))):
			out.append(String(entry["text"]))
	return {"lines": out, "total": total}


## The newest lines (at most `most`) the boss said since this was last asked; none for a classic
## enemy. Each peer has its own foe, so each shows every line once.
func new_lines(most: int) -> Array[String]:
	if not is_boss():
		return []
	var said := lines_since(_lines_shown)
	_lines_shown = int(said["total"])
	var out: Array[String] = []
	out.assign((said["lines"] as Array).slice(-most))
	return out


## The spec of the `foe` part of a battle view (see `view`).
static func view_spec() -> Dictionary:
	var id := {"type": "string", "max": 64}
	var text := {"type": "string", "max": 240}
	var note := {
		"type": "dict",
		"strict": true,
		"required": ["beat", "lane"],
		"fields":
		{
			"beat": {"type": "number", "min": 0.0, "max": 512.0},
			"lane": {"type": "int", "min": 0, "max": 3},
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"id",
			"name",
			"look",
			"parts",
			"weakness",
			"phase",
			"phase_name",
			"phases",
			"exposed",
			"adapt",
			"round",
			"sequence",
			"label",
			"surge_name",
			"defense",
			"statuses",
			"mechanic",
			"said",
			"said_total",
		],
		"fields":
		{
			"id": id,
			"name": text,
			"look": id,
			"parts": {"type": "array", "max": 5, "items": id},
			"weakness": id,
			"phase": {"type": "int", "min": 0, "max": 16},
			"phase_name": text,
			"phases": {"type": "int", "min": 1, "max": 16},
			"exposed": {"type": "bool"},
			"adapt": {"type": "int", "min": 0, "max": 16},
			"round": {"type": "int", "min": 0, "max": HllBattleEngine.MAX_ROUNDS + 1},
			"sequence": {"type": "string", "max": 24},
			"label": text,
			"surge_name": text,
			"defense":
			{
				"type": "dict",
				"strict": true,
				"fields":
				{
					"id": id,
					"name": text,
					"target": {"type": "int", "min": 0, "max": 2},
					"length_beats": {"type": "number", "min": 0.0, "max": 512.0},
					"chart": {"type": "array", "max": MAX_CHART_NOTES, "items": note},
				},
			},
			"statuses":
			{
				"type": "array",
				"max": MAX_STATUSES,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["id", "name", "icon"],
					"fields": {"id": id, "name": text, "icon": {"type": "string", "max": 8}},
				},
			},
			"mechanic": {"type": "value", "max_depth": 3, "max_items": 32, "max_string": 120},
			"said":
			{
				"type": "array",
				"max": MAX_SAID,
				"items":
				{
					"type": "dict",
					"strict": true,
					"required": ["type", "text"],
					"fields": {"type": id, "text": {"type": "string", "max": 400}},
				},
			},
			"said_total": {"type": "int", "min": 0, "max": HllBossBattle.MAX_LOG},
		},
	}


# --- internals ---------------------------------------------------------------------------


## Everything the boss said so far, oldest first.
func _said_all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if boss == null:
		return out
	for entry in boss.log:
		if SAID_TYPES.has(entry["type"]) and not String(entry["text"]).is_empty():
			out.append({"type": String(entry["type"]), "text": String(entry["text"]).left(400)})
	return out


static func _last_said(all: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(all.slice(maxi(0, all.size() - MAX_SAID)))
	return out


static func _defense_wire(move: HllMove) -> Dictionary:
	if move == null:
		return {}
	var chart: Array = []
	for note: Dictionary in move.chart.slice(0, MAX_CHART_NOTES):
		chart.append({"beat": float(note["beat"]), "lane": int(note["lane"])})
	return {
		"id": String(move.id),
		"name": move.display_name,
		"target": int(move.target),
		"length_beats": move.length_beats,
		"chart": chart,
	}


static func _defense_from(data: Dictionary) -> HllMove:
	if data.is_empty():
		return null
	var out := HllMove.new()
	out.id = StringName(data["id"])
	out.display_name = String(data["name"])
	out.target = int(data["target"]) as HllMove.Target
	out.length_beats = float(data["length_beats"])
	out.chart = (data["chart"] as Array).duplicate(true)
	return out
