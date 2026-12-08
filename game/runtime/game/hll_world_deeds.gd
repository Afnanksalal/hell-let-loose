class_name HllWorldDeeds
extends RefCounted
## What the party really did, turned into the world's memory and into reputation deeds that had
## no source before (D233). HllWorldFront calls it on the authority as the household, the battle
## and the story report things:
##
## - a discovery the world announces is a secret found (`household.secret.found`) for every baby;
## - on a day a neighbour visits, the first friendly verb of a baby is a wave and the first
##   mischievous one a prank (`household.neighbour.wave` / `.prank`), and the neighbour remembers
##   a fitting deed (`HllWorld.remember_deed`, a fond one for a wave, a grudge for a prank);
## - a mischievous verb in a room leaves a mark on the house, at most one a day
##   (`HllWorld.leave_mark`, a mark of that room);
## - a body state a baby gains at sunset is `household.effect.<state>`;
## - a night won after the party chose to ask the monster nicely is `battle.boss.spared`;
## - a round a helper's perfect notes lifted is `battle.cheer.perfect` for every fighter;
## - a generation that ends hands one heirloom down (`HllWorld.hand_down`).
##
## Each deed carries a source key (`HllReputation.KEY_PATTERN`), so a repeated report counts once.
## Each pick of a deed, a mark or an heirloom prefers what the shared novelty history has seen
## least, with ties broken by the campaign seed, so the same campaign always remembers the same.

const SECRET_TRIGGER: StringName = &"household.secret.found"
const WAVE_TRIGGER: StringName = &"household.neighbour.wave"
const PRANK_TRIGGER: StringName = &"household.neighbour.prank"
const EFFECT_PREFIX: String = "household.effect."
const SPARED_TRIGGER: StringName = &"battle.boss.spared"
const CHEER_TRIGGER: StringName = &"battle.cheer.perfect"
const WAVE_VERBS: Array[StringName] = [&"hug", &"pet_dog", &"feed_dog", &"assist", &"feed"]
const PRANK_VERBS: Array[StringName] = [&"drop", &"break_vase", &"distract"]
const MARK_VERBS: Array[StringName] = [&"drop", &"break_vase", &"climb"]
## The household events that mean a baby gained or strengthened a body state.
const EFFECT_GAINS: Array[StringName] = [
	&"effect_gained", &"effect_intensified", &"effect_extended", &"effect_refreshed"
]
## The story choice that asks the night's monster nicely: choice 1 of a `night_open_*` storylet.
const SPARE_STORY_PREFIX: String = "night_open_"
const SPARE_CHOICE: int = 1
const MARKS_PER_DAY: int = 1
const NOVELTY_DEED: StringName = &"world_deed"
const NOVELTY_MARK: StringName = &"world_mark"
const NOVELTY_HEIRLOOM: StringName = &"world_heirloom"

var world: HllWorld
var reputation: HllReputation
var novelty: HllNovelty
var seed_value: int = 0

## "kind|day|who" -> true: what was done once on a day already.
var _once: Dictionary = {}
var _once_day: int = -1


func _init(
	p_world: HllWorld, p_reputation: HllReputation, p_novelty: HllNovelty, p_seed: int
) -> void:
	world = p_world
	reputation = p_reputation
	novelty = p_novelty
	seed_value = p_seed


## Discoveries the world just announced: each is a secret every baby found. Returns how many
## deeds were counted.
func secrets(found: Array[Dictionary], actors: Array[StringName], day: int) -> int:
	var counted := 0
	for discovery in found:
		for actor in actors:
			var key := "secret:%s:%s" % [discovery.get("id", ""), actor]
			if reputation.observe(SECRET_TRIGGER, actor, day, key).ok():
				counted += 1
	return counted


## A household verb the host accepted, done in `room`. Returns what the world remembered:
## {"deed": the neighbour's new memory or "", "mark": the house's new mark or ""}.
func on_verb(verb: StringName, actor: StringName, room: StringName, day: int) -> Dictionary:
	var out := {"deed": "", "mark": ""}
	if WAVE_VERBS.has(verb) or PRANK_VERBS.has(verb):
		out["deed"] = on_visit(WAVE_VERBS.has(verb), actor, day)
	if MARK_VERBS.has(verb) and _count_today("mark", day) < MARKS_PER_DAY:
		var mark := _pick(
			&"house_mark",
			NOVELTY_MARK,
			day,
			func(part: HllDayPart) -> bool: return part.room == room
		)
		if mark != &"" and world.leave_mark(mark, "%s: %s" % [actor, verb]).is_empty():
			novelty.mark(NOVELTY_MARK, String(mark))
			_first_today("mark|%d" % _count_today("mark", day), day)
			out["mark"] = String(mark)
	return out


## A baby waved (friendly) or pranked at the neighbour who visits today, or did a friendly or
## mischievous verb on a day they visit: the first of each kind a day is a deed for the actor,
## and the neighbour remembers a fitting one. Returns the deed remembered or "".
func on_visit(friendly: bool, actor: StringName, day: int) -> String:
	var neighbour := visiting()
	if (
		neighbour == &""
		or not _first_today("%s|%s" % ["wave" if friendly else "prank", actor], day)
	):
		return ""
	reputation.observe(WAVE_TRIGGER if friendly else PRANK_TRIGGER, actor, day)
	var deed := _pick_deed(friendly, day)
	if deed == &"" or not world.remember_deed(neighbour, deed).is_empty():
		return ""
	novelty.mark(NOVELTY_DEED, String(deed))
	return String(deed)


## Events a household phase change reported: every body state a baby gained is a deed.
func on_household(events: Array[Dictionary], day: int) -> int:
	var counted := 0
	for event in events:
		if not EFFECT_GAINS.has(StringName(event.get("type", ""))):
			continue
		var actor := StringName(String(event.get("actor", "")))
		var state := String(event.get("state", ""))
		var key := "effect:%d:%s:%s" % [day, actor, state]
		if reputation.observe(StringName(EFFECT_PREFIX + state), actor, day, key).ok():
			counted += 1
	return counted


## A night was won. When the party chose to ask the monster nicely that day, every baby spared it.
func on_night_won(campaign: CampaignState, actors: Array[StringName]) -> bool:
	if not asked_nicely(campaign):
		return false
	for actor in actors:
		reputation.observe(
			SPARED_TRIGGER, actor, campaign.day_index, "spared:%d:%s" % [campaign.day_index, actor]
		)
	return true


## True when the journal holds, for today, the choice that asks the night's monster nicely.
static func asked_nicely(campaign: CampaignState) -> bool:
	for entry in campaign.journal:
		if int(entry.get("day", -1)) != campaign.day_index:
			continue
		if entry.get("kind") != HllStorySelector.JOURNAL_CHOICE:
			continue
		var data: Variant = entry.get("data", {})
		var index := int((data as Dictionary).get("index", -1)) if data is Dictionary else -1
		if String(entry.get("id", "")).begins_with(SPARE_STORY_PREFIX) and index == SPARE_CHOICE:
			return true
	return false


## A helper's perfect notes lifted this round: every fighter got a perfect cheer.
func on_cheer(actors: Array[StringName], day: int) -> void:
	for actor in actors:
		reputation.observe(CHEER_TRIGGER, actor, day)


## The battle's note of a helper's cheer for the fighters `actors` (see HllCheerNote.scorer).
func cheer_hook(campaign: CampaignState, actors: Array[StringName]) -> Callable:
	return func(_bonus: float) -> void: on_cheer(actors, campaign.day_index)


## The generation ends: the house keeps one heirloom of it. Returns its id or &"".
func hand_down(generation: int, day: int) -> StringName:
	var heirloom := _pick(
		&"heirloom",
		NOVELTY_HEIRLOOM,
		day,
		func(part: HllDayPart) -> bool: return not world.memory.house.has_heirloom(part.id)
	)
	if heirloom == &"":
		return &""
	if not world.hand_down(heirloom, "generation %d grew up" % generation).is_empty():
		return &""
	novelty.mark(NOVELTY_HEIRLOOM, String(heirloom))
	return heirloom


# --- internals ----------------------------------------------------------------------


## The neighbour of today's plan, when one visits, or &"".
func visiting() -> StringName:
	var neighbour: Variant = world.plan.get("neighbour", {})
	if not neighbour is Dictionary or (neighbour as Dictionary).is_empty():
		return &""
	var id := StringName(String((neighbour as Dictionary).get("id", "")))
	return id if world.memory.has_neighbour(id) else &""


func _pick_deed(friendly: bool, day: int) -> StringName:
	return _pick(
		&"deed",
		NOVELTY_DEED,
		day,
		func(part: HllDayPart) -> bool:
			return (part.memory_weight > 0) == friendly and part.memory_weight != 0
	)


## The part of `slot` that `fits` and the history has seen least; ties go to the seeded order.
func _pick(slot: StringName, kind: StringName, day: int, fits: Callable) -> StringName:
	var best := &""
	var best_score := -1.0
	for part in world.generator.parts_in(slot):
		if not bool(fits.call(part)):
			continue
		var roll := float(absi(hash("%d|%d|%s" % [seed_value, day, part.id])) % 1000) / 1.0e6
		var score := novelty.score(kind, String(part.id)) + roll
		if score > best_score:
			best_score = score
			best = part.id
	return best


func _first_today(what: String, day: int) -> bool:
	if day != _once_day:
		_once.clear()
		_once_day = day
	if _once.has(what):
		return false
	_once[what] = true
	return true


func _count_today(prefix: String, day: int) -> int:
	if day != _once_day:
		return 0
	var count := 0
	for key: String in _once:
		if key.begins_with(prefix + "|"):
			count += 1
	return count
