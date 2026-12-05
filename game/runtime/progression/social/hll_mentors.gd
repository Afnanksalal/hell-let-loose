class_name HllMentors
extends RefCounted
## Mentors (D161): adults of earlier generations who stay in the world. A mentor teaches
## lessons, gives quests and helps in fights. How much they can do follows their strength,
## which is a blend of the bond with the party and how present they still are (data:
## game/data/social/mentors.json). Each season a mentor fades; the bond slows the fade. A
## mentor whose presence falls under the active level can no longer act, but stays on record
## as a memory of the family.
##
## Lessons raise a level per mentee up to a cap and have a cooldown per mentor. Quests are
## built from parts (a goal, a count and a reason) by a seeded pick that avoids recent
## combinations, and finish from events the host observed. In a fight a mentor gives one free
## helping hand; calling one (a story token) allows a second. Every action is counted once per
## event id, and every refusal leaves the state unchanged.

const SAVE_VERSION: int = 1
const MAX_MENTEES: int = 16
const MAX_SEEN: int = 64
const MAX_SERIAL: int = 1000000

var data: HllSocialData
## actor -> {actor, archetype, from_generation, bond, presence, joined_day, last_teach_day,
## last_quest_day, battle, battle_assists}
var mentors: Dictionary = {}
## mentee -> {lesson -> level}
var lessons: Dictionary = {}
## quest id -> {id, mentor, goal, need, have, day, expires, reason, tokens, bond}
var quests: Dictionary = {}
var quest_serial: int = 0
## Codes of the quests made lately (goal, count and reason), oldest first.
var seen_quests: Array[int] = []

var _log: HllSocialEvents.Log = HllSocialEvents.Log.new()


func _init(p_data: HllSocialData) -> void:
	data = p_data


## Welcomes an adult of an earlier generation as a mentor. `bond` is how close they were to the
## family (0 to 100). Without an archetype one is picked from the seed, preferring a kind no
## other mentor has. A full roster only makes room by letting its most faded mentor go.
func adopt(
	actor: StringName,
	from_generation: int,
	bond: int,
	day: int,
	seed_value: int,
	archetype: StringName = &""
) -> HllSocialResult:
	if not _is_id(actor) or bond < 0 or bond > 100 or from_generation < 1 or from_generation > 9999:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad mentor")
	if day < 0 or day > HllSaveCodec.MAX_DAY:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad day")
	if mentors.has(String(actor)):
		var again := HllSocialResult.refuse(HllSocialResult.Status.DUPLICATE, "already a mentor")
		again.duplicate = true
		return again
	var archetypes: Dictionary = data.mentors["archetypes"]
	if archetype != &"" and not archetypes.has(String(archetype)):
		return HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "unknown archetype")
	if mentors.size() >= int(data.mentors["limits"]["max_mentors"]) and not _make_room():
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "no room for another mentor")
	var chosen := String(archetype) if archetype != &"" else _pick_archetype(actor, seed_value)
	mentors[String(actor)] = {
		"actor": String(actor),
		"archetype": chosen,
		"from_generation": from_generation,
		"bond": bond,
		"presence": 100,
		"joined_day": day,
		"last_teach_day": -1,
		"last_quest_day": -1,
		"battle": "",
		"battle_assists": 0,
	}
	return HllSocialResult.success({"mentor": String(actor), "archetype": chosen})


func has_mentor(actor: StringName) -> bool:
	return mentors.has(String(actor))


## 0 to 1: the bond and the presence blended by the data's weights.
func strength_of(actor: StringName) -> float:
	var mentor: Dictionary = mentors.get(String(actor), {})
	if mentor.is_empty():
		return 0.0
	var weights: Dictionary = data.mentors["strength"]
	var blended := (
		float(mentor["bond"]) * float(weights["bond_weight"])
		+ float(mentor["presence"]) * float(weights["presence_weight"])
	)
	return clampf(blended / 100.0, 0.0, 1.0)


## True while the mentor is present enough to act.
func is_active(actor: StringName) -> bool:
	var mentor: Dictionary = mentors.get(String(actor), {})
	return (
		not mentor.is_empty() and int(mentor["presence"]) >= int(data.mentors["fade"]["active_min"])
	)


## True when the mentor is active and strong enough to be called.
func can_be_called(actor: StringName) -> bool:
	return is_active(actor) and strength_of(actor) >= float(data.mentors["strength"]["call_min"])


func archetype_of(actor: StringName) -> StringName:
	return StringName((mentors.get(String(actor), {}) as Dictionary).get("archetype", ""))


## Makes the bond closer (or looser with a negative amount), within 0 to 100.
func deepen(actor: StringName, amount: int) -> bool:
	if not mentors.has(String(actor)):
		return false
	var mentor: Dictionary = mentors[String(actor)]
	mentor["bond"] = clampi(int(mentor["bond"]) + amount, 0, 100)
	return true


## Teaches a lesson to a mentee. `force` ignores the cooldown (a called mentor).
func teach(
	mentor_id: StringName,
	mentee: StringName,
	lesson: StringName,
	event_id: String,
	day: int,
	force: bool = false
) -> HllSocialResult:
	var refusal := _action_refusal(mentor_id, event_id, day)
	if refusal != null:
		return refusal
	var mentor: Dictionary = mentors[String(mentor_id)]
	var spec: Dictionary = (data.mentors["lessons"] as Dictionary).get(String(lesson), {})
	var lesson_refusal := _lesson_refusal(mentor_id, mentee, lesson, spec)
	if lesson_refusal != null:
		return lesson_refusal
	var pupil_refusal := _pupil_refusal(mentor, mentee, lesson, spec, day, force)
	if pupil_refusal != null:
		return pupil_refusal
	var known: Dictionary = lessons.get(String(mentee), {})
	var level := int(known.get(String(lesson), 0))
	known[String(lesson)] = level + 1
	lessons[String(mentee)] = known
	mentor["last_teach_day"] = day
	_log.add(event_id, day)
	deepen(mentor_id, 1)
	return (
		HllSocialResult
		. success(
			{
				"mentor": String(mentor_id),
				"mentee": String(mentee),
				"lesson": String(lesson),
				"level": level + 1,
				"quality": String(spec["quality"]),
			}
		)
	)


func _lesson_refusal(
	mentor_id: StringName, mentee: StringName, lesson: StringName, spec: Dictionary
) -> HllSocialResult:
	var mentor: Dictionary = mentors[String(mentor_id)]
	var archetype: Dictionary = (data.mentors["archetypes"] as Dictionary)[mentor["archetype"]]
	if not _is_id(mentee) or spec.is_empty():
		return HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "unknown lesson or pupil")
	if not (archetype["teaches"] as Array).has(String(lesson)):
		return HllSocialResult.refuse(HllSocialResult.Status.NOT_ALLOWED, "not their lesson")
	if strength_of(mentor_id) < float(spec["min_strength"]):
		return HllSocialResult.refuse(HllSocialResult.Status.LOCKED, "not close enough yet")
	return null


func _pupil_refusal(
	mentor: Dictionary,
	mentee: StringName,
	lesson: StringName,
	spec: Dictionary,
	day: int,
	force: bool
) -> HllSocialResult:
	var last := int(mentor["last_teach_day"])
	if not force and last >= 0 and day - last < int(spec["cooldown_days"]):
		return HllSocialResult.refuse(HllSocialResult.Status.TOO_SOON, "still resting")
	if not lessons.has(String(mentee)) and lessons.size() >= MAX_MENTEES:
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "too many pupils")
	if lesson_level(mentee, lesson) >= int(data.mentors["limits"]["max_lesson_level"]):
		return HllSocialResult.refuse(HllSocialResult.Status.NOTHING_TO_DO, "nothing left to learn")
	return null


func lesson_level(mentee: StringName, lesson: StringName) -> int:
	return int((lessons.get(String(mentee), {}) as Dictionary).get(String(lesson), 0))


## Lessons a mentor could teach right now, with the reason a lesson is out of reach left out.
func teachable(mentor_id: StringName, mentee: StringName, day: int) -> Array[StringName]:
	var out: Array[StringName] = []
	if not is_active(mentor_id):
		return out
	var mentor: Dictionary = mentors[String(mentor_id)]
	var archetype: Dictionary = (data.mentors["archetypes"] as Dictionary)[mentor["archetype"]]
	for lesson: String in archetype["teaches"]:
		var spec: Dictionary = (data.mentors["lessons"] as Dictionary)[lesson]
		var last := int(mentor["last_teach_day"])
		var rested := last < 0 or day - last >= int(spec["cooldown_days"])
		if (
			rested
			and strength_of(mentor_id) >= float(spec["min_strength"])
			and (
				lesson_level(mentee, StringName(lesson))
				< int(data.mentors["limits"]["max_lesson_level"])
			)
		):
			out.append(StringName(lesson))
	return out


## The mentor sets a quest built from parts. One active quest per mentor, and the party holds
## only so many. `force` skips the wait after the mentor's last quest (a called mentor).
func offer_quest(
	mentor_id: StringName, event_id: String, day: int, seed_value: int, force: bool = false
) -> HllSocialResult:
	var refusal := _action_refusal(mentor_id, event_id, day)
	if refusal != null:
		return refusal
	var mentor: Dictionary = mentors[String(mentor_id)]
	var limits: Dictionary = data.mentors["limits"]
	if quests.size() >= int(limits["max_active_quests"]):
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "too many quests at once")
	if quest_serial >= MAX_SERIAL:
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "too many quests made")
	for quest: Dictionary in quests.values():
		if quest["mentor"] == String(mentor_id):
			return HllSocialResult.refuse(HllSocialResult.Status.NOTHING_TO_DO, "a quest is open")
	var last := int(mentor["last_quest_day"])
	if not force and last >= 0 and day - last < 1:
		return HllSocialResult.refuse(HllSocialResult.Status.TOO_SOON, "one quest a day")
	var made := _make_quest(mentor_id, day, seed_value)
	quests[made["id"]] = made
	mentor["last_quest_day"] = day
	_log.add(event_id, day)
	return (
		HllSocialResult
		. success(
			{
				"quest": made["id"],
				"mentor": String(mentor_id),
				"goal": made["goal"],
				"need": made["need"],
				"expires": made["expires"],
				"tokens": made["tokens"],
			}
		)
	)


## The words of a quest: its goal with the count, then the reason.
func quest_text(quest_id: StringName) -> String:
	var quest: Dictionary = quests.get(String(quest_id), {})
	if quest.is_empty():
		return ""
	return (
		"%s, %s"
		% [
			data.fill("social.goal.%s" % quest["goal"], {"n": quest["need"]}),
			data.text("social.reason.%d" % int(quest["reason"])),
		]
	)


## Counts one observed event toward the open quests. Returns what moved, as
## [{quest, mentor, have, need, done, tokens, bond}]; a finished quest is removed.
func progress(event: Dictionary, day: int) -> Array[Dictionary]:
	var moved: Array[Dictionary] = []
	var event_id: String = event.get("event_id", "")
	if not HllSocialEvents.problem_with(event).is_empty() or _log.has(event_id) or _log.full():
		return moved
	var ids: Array = quests.keys()
	ids.sort()
	var counted := false
	for id: String in ids:
		var quest: Dictionary = quests[id]
		var goal: Dictionary = (data.mentors["quest_goals"] as Dictionary)[quest["goal"]]
		if (
			goal["event"] != event["type"]
			or not HllSocialEvents.matches(event, goal["match"] as Dictionary)
			or day > int(quest["expires"])
		):
			continue
		counted = true
		quest["have"] = mini(int(quest["have"]) + 1, int(quest["need"]))
		var done := int(quest["have"]) >= int(quest["need"])
		(
			moved
			. append(
				{
					"quest": id,
					"mentor": quest["mentor"],
					"have": quest["have"],
					"need": quest["need"],
					"done": done,
					"tokens": quest["tokens"],
					"bond": quest["bond"],
				}
			)
		)
		if done:
			deepen(StringName(quest["mentor"] as String), int(quest["bond"]))
			quests.erase(id)
	if counted:
		_log.add(event_id, day)
	return moved


## A mentor lends a hand in a fight. The first help in a battle is free, a second needs a
## called mentor (`force`). Returns {mentor, help, amount}: the kind of help (shield, heal,
## damage or distract) and its size, scaled by strength and capped.
func assist(
	mentor_id: StringName, battle_id: String, event_id: String, day: int, force: bool = false
) -> HllSocialResult:
	var refusal := _action_refusal(mentor_id, event_id, day)
	if refusal != null:
		return refusal
	if RegEx.create_from_string(HllSocialData.ID_PATTERN).search(battle_id) == null:
		return HllSocialResult.refuse(HllSocialResult.Status.INVALID, "bad battle id")
	var mentor: Dictionary = mentors[String(mentor_id)]
	var limits: Dictionary = data.mentors["limits"]
	var used := int(mentor["battle_assists"]) if mentor["battle"] == battle_id else 0
	var allowed := (
		int(limits["max_assists_per_battle"]) if force else int(limits["free_assists_per_battle"])
	)
	if used >= allowed:
		return HllSocialResult.refuse(HllSocialResult.Status.LIMIT, "already helped this fight")
	if strength_of(mentor_id) < float(data.mentors["strength"]["call_min"]):
		return HllSocialResult.refuse(HllSocialResult.Status.LOCKED, "not close enough yet")
	var spec: Dictionary = (data.mentors["archetypes"] as Dictionary)[mentor["archetype"]]["assist"]
	var amount := mini(
		int(spec["cap"]),
		int(spec["base"]) + int(floorf(float(spec["per_strength"]) * strength_of(mentor_id)))
	)
	mentor["battle"] = battle_id
	mentor["battle_assists"] = used + 1
	_log.add(event_id, day)
	return HllSocialResult.success(
		{"mentor": String(mentor_id), "help": String(spec["kind"]), "amount": amount}
	)


## A season ends: every mentor fades, slower when the bond is strong. Returns
## [{mentor, presence, faded}] where `faded` is true for a mentor who just stopped being active.
func end_season() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var fade: Dictionary = data.mentors["fade"]
	var ids: Array = mentors.keys()
	ids.sort()
	for id: String in ids:
		var mentor: Dictionary = mentors[id]
		var before := int(mentor["presence"])
		var shield := float(fade["bond_shield"]) * float(mentor["bond"]) / 100.0
		var loss := roundi(float(fade["per_season"]) * (1.0 - shield))
		if int(fade["per_season"]) > 0:
			loss = maxi(loss, 1)
		var after := maxi(int(fade["floor"]), before - loss)
		mentor["presence"] = mini(before, after)
		var active_min := int(fade["active_min"])
		(
			out
			. append(
				{
					"mentor": id,
					"presence": mentor["presence"],
					"faded": before >= active_min and int(mentor["presence"]) < active_min,
				}
			)
		)
	return out


## A generation change: quests, lessons and what happened in fights start again. The mentors
## themselves stay, with the presence they have left.
func next_generation() -> void:
	lessons = {}
	quests = {}
	seen_quests.clear()
	for mentor: Dictionary in mentors.values():
		mentor["battle"] = ""
		mentor["battle_assists"] = 0
		mentor["last_teach_day"] = -1
		mentor["last_quest_day"] = -1
	_log = HllSocialEvents.Log.new()


## One day passes: quests that ran out fail. Returns [{quest, mentor}] for each.
func end_day(day: int) -> Array[Dictionary]:
	var failed: Array[Dictionary] = []
	var ids: Array = quests.keys()
	ids.sort()
	for id: String in ids:
		if day > int((quests[id] as Dictionary)["expires"]):
			failed.append({"quest": id, "mentor": (quests[id] as Dictionary)["mentor"]})
			quests.erase(id)
	_log.prune(day, int(data.mentors["limits"]["event_window_days"]))
	return failed


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"mentors": mentors.duplicate(true),
		"lessons": lessons.duplicate(true),
		"quests": quests.duplicate(true),
		"quest_serial": quest_serial,
		"seen_quests": seen_quests.duplicate(),
		"processed": _log.to_dict(),
	}


## Builds the state from a dictionary that passed `problem_with`.
static func from_dict(raw: Dictionary, p_data: HllSocialData) -> HllMentors:
	var out := HllMentors.new(p_data)
	out.mentors = (raw["mentors"] as Dictionary).duplicate(true)
	out.lessons = (raw["lessons"] as Dictionary).duplicate(true)
	out.quests = (raw["quests"] as Dictionary).duplicate(true)
	out.quest_serial = int(raw["quest_serial"])
	for code: Variant in raw["seen_quests"]:
		out.seen_quests.append(int(code))
	out._log.load_dict(raw["processed"] as Dictionary)
	return out


## "" or the first problem of a saved section, checked against the data.
static func problem_with(raw: Dictionary, p_data: HllSocialData) -> String:
	var shape := HllSchema.validate(raw, schema())
	if not shape.is_empty():
		return shape
	var archetypes: Dictionary = p_data.mentors["archetypes"]
	var lesson_data: Dictionary = p_data.mentors["lessons"]
	var goals: Dictionary = p_data.mentors["quest_goals"]
	if (raw["mentors"] as Dictionary).size() > int(p_data.mentors["limits"]["max_mentors"]):
		return "too many mentors"
	if (raw["quests"] as Dictionary).size() > int(p_data.mentors["limits"]["max_active_quests"]):
		return "too many quests"
	for id: String in raw["mentors"]:
		var mentor: Dictionary = raw["mentors"][id]
		if mentor["actor"] != id or not archetypes.has(mentor["archetype"]):
			return "mentor %s is not valid" % id
	for mentee: String in raw["lessons"]:
		for lesson: String in raw["lessons"][mentee]:
			var level := int(raw["lessons"][mentee][lesson])
			if (
				not lesson_data.has(lesson)
				or level > int(p_data.mentors["limits"]["max_lesson_level"])
			):
				return "lesson %s of %s is not valid" % [lesson, mentee]
	for id: String in raw["quests"]:
		var quest: Dictionary = raw["quests"][id]
		if (
			quest["id"] != id
			or not raw["mentors"].has(quest["mentor"])
			or not goals.has(quest["goal"])
		):
			return "quest %s is not valid" % id
		if (
			int(quest["have"]) > int(quest["need"])
			or int(quest["reason"]) >= (p_data.mentors["quest_reasons"] as Array).size()
		):
			return "quest %s is out of range" % id
	return ""


static func schema() -> Dictionary:
	var id_text := {"type": "string", "pattern": HllSocialData.ID_PATTERN}
	var mentor := {
		"type": "dict",
		"strict": true,
		"required":
		[
			"actor",
			"archetype",
			"from_generation",
			"bond",
			"presence",
			"joined_day",
			"last_teach_day",
			"last_quest_day",
			"battle",
			"battle_assists"
		],
		"fields":
		{
			"actor": id_text,
			"archetype": id_text,
			"from_generation": {"type": "int", "min": 1, "max": 9999},
			"bond": {"type": "int", "min": 0, "max": 100},
			"presence": {"type": "int", "min": 0, "max": 100},
			"joined_day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			"last_teach_day": {"type": "int", "min": -1, "max": HllSaveCodec.MAX_DAY},
			"last_quest_day": {"type": "int", "min": -1, "max": HllSaveCodec.MAX_DAY},
			"battle": {"type": "string", "max": 64},
			"battle_assists": {"type": "int", "min": 0, "max": 8},
		},
	}
	var quest := {
		"type": "dict",
		"strict": true,
		"required":
		["id", "mentor", "goal", "need", "have", "day", "expires", "reason", "tokens", "bond"],
		"fields":
		{
			"id": id_text,
			"mentor": id_text,
			"goal": id_text,
			"need": {"type": "int", "min": 1, "max": 10},
			"have": {"type": "int", "min": 0, "max": 10},
			"day": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY},
			"expires": {"type": "int", "min": 0, "max": HllSaveCodec.MAX_DAY + 60},
			"reason": {"type": "int", "min": 0, "max": 63},
			"tokens": {"type": "int", "min": 0, "max": 9},
			"bond": {"type": "int", "min": 0, "max": 30},
		},
	}
	return {
		"type": "dict",
		"strict": true,
		"required": ["mentors", "lessons", "quests", "quest_serial", "seen_quests", "processed"],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"mentors": {"type": "dict", "max": 16, "key_max": 64, "values": mentor},
			"lessons":
			{
				"type": "dict",
				"max": MAX_MENTEES,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"max": 32,
					"key_max": 64,
					"values": {"type": "int", "min": 0, "max": 9},
				},
			},
			"quests": {"type": "dict", "max": 8, "key_max": 64, "values": quest},
			"quest_serial": {"type": "int", "min": 0, "max": MAX_SERIAL},
			"seen_quests":
			{"type": "array", "max": MAX_SEEN, "items": {"type": "int", "min": 0, "max": 1000000}},
			"processed": HllSocialEvents.Log.schema(),
		},
	}


static func empty_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"mentors": {},
		"lessons": {},
		"quests": {},
		"quest_serial": 0,
		"seen_quests": [],
		"processed": {},
	}


static func _is_id(id: StringName) -> bool:
	return RegEx.create_from_string(HllSocialData.ID_PATTERN).search(String(id)) != null


## The refusal common to every mentor action, or null.
func _action_refusal(mentor_id: StringName, event_id: String, day: int) -> HllSocialResult:
	var refusal := _log.refusal(event_id, day)
	if refusal != null:
		return refusal
	if not mentors.has(String(mentor_id)):
		return HllSocialResult.refuse(HllSocialResult.Status.UNKNOWN, "no such mentor")
	if not is_active(mentor_id):
		return HllSocialResult.refuse(HllSocialResult.Status.FADED, "too faded to help")
	return null


## Lets the most faded mentor go to make room. False when every mentor is still active.
func _make_room() -> bool:
	var weakest := ""
	var active_min := int(data.mentors["fade"]["active_min"])
	var ids: Array = mentors.keys()
	ids.sort()
	for id: String in ids:
		var presence := int((mentors[id] as Dictionary)["presence"])
		if presence >= active_min:
			continue
		if weakest.is_empty() or presence < int((mentors[weakest] as Dictionary)["presence"]):
			weakest = id
	if weakest.is_empty():
		return false
	mentors.erase(weakest)
	for quest_id: String in quests.keys():
		if (quests[quest_id] as Dictionary)["mentor"] == weakest:
			quests.erase(quest_id)
	return true


func _pick_archetype(actor: StringName, seed_value: int) -> String:
	var ids: Array = (data.mentors["archetypes"] as Dictionary).keys()
	ids.sort()
	var unused: Array = []
	for id: String in ids:
		var taken := false
		for mentor: Dictionary in mentors.values():
			taken = taken or mentor["archetype"] == id
		if not taken:
			unused.append(id)
	var pool: Array = unused if not unused.is_empty() else ids
	return pool[HllSocialRoll.pick(seed_value, "archetype|%s" % actor, pool.size())]


func _make_quest(mentor_id: StringName, day: int, seed_value: int) -> Dictionary:
	var goals: Dictionary = data.mentors["quest_goals"]
	var goal_ids: Array = goals.keys()
	goal_ids.sort()
	var reasons := (data.mentors["quest_reasons"] as Array).size()
	var total := goal_ids.size() * reasons
	var start := HllSocialRoll.pick(seed_value, "quest|%s|%d" % [mentor_id, quest_serial], total)
	var code := start
	for step in total:
		var candidate := (start + step) % total
		if not seen_quests.has(candidate):
			code = candidate
			break
	seen_quests.append(code)
	while seen_quests.size() > mini(MAX_SEEN, maxi(total >> 1, 1)):
		seen_quests.pop_front()
	var goal_id: String = goal_ids[code % goal_ids.size()]
	var reason := floori(float(code) / float(goal_ids.size()))
	var goal: Dictionary = goals[goal_id]
	var rewards: Dictionary = data.mentors["quest_rewards"]
	quest_serial += 1
	return {
		"id": "quest_%d" % quest_serial,
		"mentor": String(mentor_id),
		"goal": goal_id,
		"need":
		HllSocialRoll.between(
			seed_value, "need|%d" % quest_serial, int(goal["min"]), int(goal["max"])
		),
		"have": 0,
		"day": day,
		"expires": day + int(data.mentors["limits"]["quest_days"]),
		"reason": reason,
		"tokens":
		HllSocialRoll.between(
			seed_value,
			"tokens|%d" % quest_serial,
			int(rewards["tokens"][0]),
			int(rewards["tokens"][1])
		),
		"bond": int(rewards["bond"]),
	}
