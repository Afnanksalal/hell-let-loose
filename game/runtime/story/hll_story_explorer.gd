class_name HllStoryExplorer
extends RefCounted
## Explores every day the story can play, to find what no single storylet shows: a branch
## that leaves rival flags true together, a phase with nothing sure to play, an episode
## that can start and never finish. HllStoryValidator runs it after its static checks pass.
##
## The model is the game's day: day and sunset, then either the bedtime escape fails (the
## party is caught and the night is skipped) or the night plays and a battle writes its
## result, then dawn. One storylet plays per phase, and its follow-ups play at once. The
## party starts each day with any combination of the flags the rest of the game can set.
##
## A state is one byte per flag or enum the story can read or write. Counters are not part of
## it: when asking "can this happen" a counter condition counts as met, and when asking "is
## this guaranteed" it counts as unmet, so reachability never misses a branch and a
## guarantee never leans on luck. A `once` storylet counts as repeatable when asking what can
## happen and as absent when asking what is guaranteed.

const MAX_FOLLOW_UP_DEPTH: int = 8
## More day-start states than this means the story flags have multiplied past what a person
## can review; the validator reports it instead of running on.
const MAX_STATES: int = 20000
const FLAG_FALSE: int = 70
const FLAG_TRUE: int = 84
const ENUM_UNSET: int = 48
const NONE: int = -1

var problems: Array[String] = []

var _registry: HllRegistry
var _flags: Array[StringName] = []
var _slots: Dictionary = {}
var _nodes: Array[StoryStep] = []
var _by_id: Dictionary = {}
var _read: Dictionary = {}
var _groups: Array = []
var _reported: Dictionary = {}
var _phase_nodes: Dictionary = {}
var _caught_slot: int = 0
var _won_slot: int = 0
var _lost_slot: int = 0
var _episodes: Array[Dictionary] = []
## The teen arcs' flags and beats are explored on their own (see `_check_arcs`) so the day
## states of the rest of the story are not multiplied by them: name -> index.
var _arc_slots: Dictionary = {}
var _candidates_seen: Dictionary = {}


## A storylet, reduced to what the exploration reads.
class StoryStep:
	extends RefCounted
	var id: StringName = &""
	var phase: int = 0
	var priority: int = 0
	var once: bool = false
	var conds: PackedInt32Array = PackedInt32Array()
	var counter_gated: bool = false
	var away: PackedInt32Array = PackedInt32Array()
	var fallback: int = -1
	var branches: Array[Branch] = []
	var arc_conds: PackedInt32Array = PackedInt32Array()


## One choice of a storylet.
class Branch:
	extends RefCounted
	var conds: PackedInt32Array = PackedInt32Array()
	var writes: PackedInt32Array = PackedInt32Array()
	var follow: int = -1
	var closes: Array[bool] = []
	var arc_conds: PackedInt32Array = PackedInt32Array()
	var arc_writes: PackedInt32Array = PackedInt32Array()


## Explores `storylets` (id -> HllStorylet). Returns the problems found.
static func explore(
	registry: HllRegistry, storylets: Dictionary, flags: Array[StringName]
) -> Array[String]:
	var explorer := HllStoryExplorer.new()
	explorer._registry = registry
	explorer._flags = flags
	explorer._compile(storylets)
	explorer._run()
	if explorer.problems.is_empty():
		explorer._check_arcs()
	return explorer.problems


# --- compiling --------------------------------------------------------------------


func _slot(quality: StringName) -> int:
	if not _slots.has(quality):
		_slots[quality] = _slots.size()
	return _slots[quality]


func _compile(storylets: Dictionary) -> void:
	for arc: Dictionary in HllStoryContract.ARCS:
		_arc_slots[arc["flag"]] = _arc_slots.size()
		_arc_slots[arc["beat"]] = _arc_slots.size()
		_arc_slots[arc["milestone"]] = _arc_slots.size()
	for flag in _flags:
		if not _arc_slots.has(flag):
			_slot(flag)
	for quality: StringName in HllStoryContract.ENUMS:
		if not _arc_slots.has(quality):
			_slot(quality)
	_caught_slot = _slot(&"bedtime_caught")
	_won_slot = _slot(&"night_won")
	_lost_slot = _slot(&"night_lost")
	for group: Array in HllStoryContract.EXCLUSIVE:
		var slots: Array[int] = []
		for flag: StringName in group:
			slots.append(_slot(flag))
		_groups.append(slots)
	_episodes = []
	for episode: Dictionary in HllStoryContract.EPISODES:
		_episodes.append(episode)
	var ids: Array = storylets.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for id: StringName in ids:
		var node := StoryStep.new()
		node.id = id
		_by_id[id] = _nodes.size()
		_nodes.append(node)
	for node in _nodes:
		_fill(node, storylets[node.id] as HllStorylet)
	for phase: Phase.Id in Phase.ORDER:
		var list: Array[StoryStep] = []
		for node in _nodes:
			if node.phase == phase:
				list.append(node)
		_phase_nodes[phase] = list
	for line_id in _registry.ids(HllContent.KIND_NARRATION):
		var line := _registry.get_resource(HllContent.KIND_NARRATION, line_id) as HllNarrationLine
		_conds(line.conditions)


func _fill(node: StoryStep, s: HllStorylet) -> void:
	node.phase = int(s.phase)
	node.priority = s.priority
	node.once = s.once
	node.conds = _conds(s.conditions)
	node.arc_conds = _conds(s.conditions, _arc_slots)
	node.counter_gated = _gated(s.conditions) or not node.arc_conds.is_empty()
	node.fallback = _by_id.get(s.fallback_id, NONE)
	var away := PackedInt32Array()
	for who in s.participants:
		away.append(_slot(StringName(HllStorylet.AWAY_PREFIX + String(who))))
		_read[away[away.size() - 1]] = true
	node.away = away
	for choice: Dictionary in s.choices:
		var branch := Branch.new()
		branch.conds = _conds(choice.get("conditions", []))
		branch.writes = _writes(choice)
		branch.arc_conds = _conds(choice.get("conditions", []), _arc_slots)
		branch.arc_writes = _arc_writes(choice)
		branch.follow = _by_id.get(StringName(choice.get("follow_up", "")), NONE)
		for episode in _episodes:
			branch.closes.append(_closes(choice, episode))
		node.branches.append(branch)


## Conditions on flags and enums as [slot, byte, 1 = must equal | 0 = must differ] triples.
func _conds(list: Array, slots: Dictionary = _slots) -> PackedInt32Array:
	var out := PackedInt32Array()
	for cond: Dictionary in list:
		var quality := StringName(cond.get("quality", ""))
		if not slots.has(quality):
			continue
		var op := String(cond.get("op", ""))
		var slot: int = slots[quality]
		if slots == _slots:
			_read[slot] = true
		if op == "flag" or op == "not_flag":
			out.append_array([slot, FLAG_TRUE, 1 if op == "flag" else 0])
		elif op == "==":
			out.append_array([slot, _byte_of(quality, cond.get("value")), 1])
	return out


## What a choice writes to the arc flags and beats, as [arc slot, byte] pairs.
func _arc_writes(choice: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	for effect: Dictionary in choice.get("effects", []):
		var quality := StringName(effect.get("quality", ""))
		if String(effect.get("op", "")) == "set" and _arc_slots.has(quality):
			out.append_array([_arc_slots[quality], _byte_of(quality, effect.get("value"))])
	return out


## True when a condition depends on a counter or the day, which the state does not hold.
func _gated(list: Array) -> bool:
	for cond: Dictionary in list:
		var quality := StringName(cond.get("quality", ""))
		var op := String(cond.get("op", ""))
		if op == ">=" or op == "<=" or (op == "==" and not _slots.has(quality)):
			return true
	return false


func _byte_of(quality: StringName, value: Variant) -> int:
	if HllStoryContract.is_enum(quality):
		var index := (HllStoryContract.ENUMS[quality] as Array).find(StringName(str(value)))
		return ENUM_UNSET + 1 + index
	return FLAG_TRUE if value is bool and value else FLAG_FALSE


## What a choice writes, as [slot, byte] pairs; a shared clue it finds sets its flag.
func _writes(choice: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	for effect: Dictionary in choice.get("effects", []):
		var quality := StringName(effect.get("quality", ""))
		if String(effect.get("op", "")) == "set" and _slots.has(quality):
			out.append_array([_slots[quality], _byte_of(quality, effect.get("value"))])
	for entry: Dictionary in choice.get("journal", []):
		if String(entry.get("op", "")) != "discover":
			continue
		var clue_id := StringName(str(entry.get("id", "")))
		var clue := _registry.get_resource(HllContent.KIND_CLUE, clue_id) as HllClue
		if clue != null and clue.scope == HllClue.Scope.SHARED:
			var flag := HllStoryJournal.clue_flag(clue_id)
			if _slots.has(flag):
				out.append_array([_slots[flag], FLAG_TRUE])
	return out


## True when the choice sets the episode's done flag and ends its objective.
func _closes(choice: Dictionary, episode: Dictionary) -> bool:
	var sets_done := false
	var ends_objective := false
	for effect: Dictionary in choice.get("effects", []):
		if (
			String(effect.get("op", "")) == "set"
			and StringName(effect.get("quality", "")) == episode["done"]
			and effect.get("value") is bool
			and effect.get("value")
		):
			sets_done = true
	for entry: Dictionary in choice.get("journal", []):
		if (
			String(entry.get("op", "")) in ["complete", "fail"]
			and StringName(str(entry.get("id", ""))) == episode["objective"]
		):
			ends_objective = true
	return sets_done and ends_objective


# --- exploring --------------------------------------------------------------------


func _run() -> void:
	var externals: Array[int] = []
	for flag in HllStoryContract.EXTERNAL:
		if _slots.has(flag) and _read.has(_slots[flag]):
			externals.append(_slots[flag])
	var blank := _blank()
	var starts: Array[PackedByteArray] = []
	for mask in 1 << externals.size():
		var state := blank.duplicate()
		for i in externals.size():
			state[externals[i]] = FLAG_TRUE if (mask >> i) & 1 == 1 else FLAG_FALSE
		starts.append(state)
	var seen: Dictionary = {}
	var frontier: Dictionary = {}
	for state in starts:
		frontier[state.get_string_from_ascii()] = state
	while not frontier.is_empty():
		var next_day: Dictionary = {}
		for key: String in frontier:
			if seen.has(key):
				continue
			seen[key] = true
			if seen.size() > MAX_STATES:
				problems.append(
					"story exploration: more than %d day states; split the story flags" % MAX_STATES
				)
				return
			for end in _run_day(frontier[key] as PackedByteArray):
				for start in starts:
					var merged := end.duplicate()
					for slot in externals:
						merged[slot] = start[slot]
					next_day[merged.get_string_from_ascii()] = merged
		frontier = next_day


func _blank() -> PackedByteArray:
	var state := PackedByteArray()
	state.resize(_slots.size())
	for i in state.size():
		state[i] = FLAG_FALSE
	for quality: StringName in HllStoryContract.ENUMS:
		if _slots.has(quality):
			state[_slots[quality]] = ENUM_UNSET
	return state


## Every state a day can end in, from `start`.
func _run_day(start: PackedByteArray) -> Array[PackedByteArray]:
	var layer: Dictionary = {start.get_string_from_ascii(): start}
	layer = _play_phase(layer, Phase.Id.DAY, false)
	layer = _play_phase(layer, Phase.Id.SUNSET, false)
	var night_in: Dictionary = {}
	var skipped: Dictionary = {}
	for state: PackedByteArray in layer.values():
		var escaped := state.duplicate()
		escaped[_caught_slot] = FLAG_FALSE
		night_in[escaped.get_string_from_ascii()] = escaped
		var caught := state.duplicate()
		caught[_caught_slot] = FLAG_TRUE
		_check_state(caught, "being caught at bedtime")
		skipped[caught.get_string_from_ascii()] = caught
	var battled: Dictionary = skipped
	for state: PackedByteArray in _play_phase(night_in, Phase.Id.NIGHT, false).values():
		for won in [true, false]:
			var result := state.duplicate()
			result[_won_slot] = FLAG_TRUE if won else FLAG_FALSE
			result[_lost_slot] = FLAG_FALSE if won else FLAG_TRUE
			_check_state(result, "the night's result")
			battled[result.get_string_from_ascii()] = result
	var ends: Array[PackedByteArray] = []
	for state: PackedByteArray in _play_phase(battled, Phase.Id.DAWN, true).values():
		ends.append(state)
	return ends


## One phase for every state: each storylet the selector could pick, each visible choice,
## then the follow-up chain. Returns the states that can result.
func _play_phase(layer: Dictionary, phase: Phase.Id, closing: bool) -> Dictionary:
	var out: Dictionary = {}
	for key: String in layer:
		var state: PackedByteArray = layer[key]
		var candidates := _candidates(state, phase)
		if closing:
			_check_episodes(state, candidates, phase)
		if candidates.is_empty():
			out[key] = state
			continue
		for picked in candidates:
			var played := _stand_in(picked, state)
			if played == null:
				out[key] = state
				continue
			for result in _play_story(played, state, 0):
				out[result.get_string_from_ascii()] = result
	return out


## Every storylet the real selector could pick: the eligible ones that are not below the
## best storylet guaranteed to be eligible.
func _candidates(state: PackedByteArray, phase: Phase.Id) -> Array[StoryStep]:
	var possible: Array[StoryStep] = []
	var guaranteed_top := -2147483648
	for node: StoryStep in _phase_nodes[phase]:
		if not _holds(node.conds, state):
			continue
		possible.append(node)
		if not node.once and not node.counter_gated:
			guaranteed_top = maxi(guaranteed_top, node.priority)
	if guaranteed_top == -2147483648:
		var message := "%s can have nothing guaranteed to play" % Phase.label(phase)
		if not _reported.has(message):
			_reported[message] = true
			problems.append("story flow: %s (for example with %s)" % [message, _describe(state)])
	var out: Array[StoryStep] = []
	for node in possible:
		if node.priority >= guaranteed_top:
			out.append(node)
			_candidates_seen[node.id] = true
	return out


func _stand_in(node: StoryStep, state: PackedByteArray) -> StoryStep:
	var cursor := node
	for _step in MAX_FOLLOW_UP_DEPTH:
		var away := false
		for slot in cursor.away:
			if state[slot] == FLAG_TRUE:
				away = true
		if not away:
			return cursor
		if cursor.fallback == NONE:
			return null
		cursor = _nodes[cursor.fallback]
	return null


func _play_story(node: StoryStep, state: PackedByteArray, depth: int) -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	if depth > MAX_FOLLOW_UP_DEPTH:
		return out
	for i in node.branches.size():
		var branch := node.branches[i]
		if not _holds(branch.conds, state):
			continue
		var after := state.duplicate()
		for j in range(0, branch.writes.size(), 2):
			after[branch.writes[j]] = branch.writes[j + 1]
		if branch.follow != NONE:
			out.append_array(_play_story(_nodes[branch.follow], after, depth + 1))
		else:
			_check_state(after, "storylet '%s' choice %d" % [node.id, i])
			out.append(after)
	return out


static func _holds(conds: PackedInt32Array, state: PackedByteArray) -> bool:
	for i in range(0, conds.size(), 3):
		if (state[conds[i]] == conds[i + 1]) != (conds[i + 2] == 1):
			return false
	return true


## Reports rival flags that are true together in a reachable state.
func _check_state(state: PackedByteArray, context: String) -> void:
	for slots: Array in _groups:
		var held: Array[String] = []
		for slot: int in slots:
			if state[slot] == FLAG_TRUE:
				held.append(String(_name_of(slot)))
		if held.size() > 1:
			var message := "%s can leave %s true together" % [context, " and ".join(held)]
			if not _reported.has(message):
				_reported[message] = true
				problems.append("story flow: %s" % message)


## An episode that is running at its closing phase must end whichever storylet is picked.
func _check_episodes(state: PackedByteArray, candidates: Array[StoryStep], phase: Phase.Id) -> void:
	for e in _episodes.size():
		var episode := _episodes[e]
		if phase != episode["close_phase"]:
			continue
		var started: int = _slots[episode["started"]]
		var done: int = _slots[episode["done"]]
		if state[started] != FLAG_TRUE or state[done] == FLAG_TRUE:
			continue
		for node in candidates:
			var played := _stand_in(node, state)
			if played == null:
				_report_once(
					"story flow: episode '%s' could stall at '%s'" % [episode["started"], node.id]
				)
				continue
			for i in played.branches.size():
				var branch: Branch = played.branches[i]
				if _holds(branch.conds, state) and not branch.closes[e]:
					_report_once(
						(
							"story flow: episode '%s' can reach %s with '%s' choice %d, which leaves it open"
							% [episode["started"], Phase.label(phase), played.id, i]
						)
					)


## Explores the teen arcs on their own, over only their flags and beats. A storylet can play
## when its arc conditions hold and the main exploration found a state where it could be picked
## (its priority is not below a storylet that is sure to play). Every arc a story tells must
## be completable from every state it can reach: whichever choices were made, its flag can still
## be set (HllStoryContract.ARCS). The conditions on the stage and the day are counters, which
## count as met when asking what can happen.
func _check_arcs() -> void:
	var told: Array[Dictionary] = []
	for arc: Dictionary in HllStoryContract.ARCS:
		if _arc_told(arc):
			told.append(arc)
	if told.is_empty():
		return
	var fired := _once_slots()
	var blank := PackedByteArray()
	blank.resize(_arc_slots.size() + fired.size())
	for i in blank.size():
		blank[i] = FLAG_FALSE
	for arc: Dictionary in told:
		blank[_arc_slots[arc["beat"]]] = ENUM_UNSET
	var states: Dictionary = {blank.get_string_from_ascii(): blank}
	var edges: Dictionary = {}
	var frontier: Array[PackedByteArray] = [blank]
	while not frontier.is_empty():
		var state: PackedByteArray = frontier.pop_back()
		var next_keys: Array[String] = []
		for node in _nodes:
			if not _candidates_seen.has(node.id) or not _holds(node.arc_conds, state):
				continue
			var once_slot: int = fired.get(node.id, NONE)
			if once_slot != NONE and state[once_slot] == FLAG_TRUE:
				continue
			for branch in node.branches:
				if branch.arc_writes.is_empty() or not _holds(branch.arc_conds, state):
					continue
				var after := state.duplicate()
				if once_slot != NONE:
					after[once_slot] = FLAG_TRUE
				for j in range(0, branch.arc_writes.size(), 2):
					after[branch.arc_writes[j]] = branch.arc_writes[j + 1]
				var after_key := after.get_string_from_ascii()
				next_keys.append(after_key)
				if not states.has(after_key):
					states[after_key] = after
					frontier.append(after)
		edges[state.get_string_from_ascii()] = next_keys
	for arc: Dictionary in told:
		_check_arc_finishes(arc, states, edges)


## The state slot of each storylet that plays once and touches an arc: it is true once played.
func _once_slots() -> Dictionary:
	var out: Dictionary = {}
	for node in _nodes:
		var touches := not node.arc_conds.is_empty()
		for branch in node.branches:
			touches = touches or not branch.arc_writes.is_empty()
		if node.once and touches:
			out[node.id] = _arc_slots.size() + out.size()
	return out


## An arc finishes from every state: some path of plays from there sets its flag.
func _check_arc_finishes(arc: Dictionary, states: Dictionary, edges: Dictionary) -> void:
	var done: int = _arc_slots[arc["flag"]]
	var reaches: Dictionary = {}
	for key: String in states:
		if (states[key] as PackedByteArray)[done] == FLAG_TRUE:
			reaches[key] = true
	if reaches.is_empty():
		_report_once("story flow: arc '%s' can never be completed" % arc["flag"])
		return
	var grew := true
	while grew:
		grew = false
		for key: String in edges:
			if reaches.has(key):
				continue
			for next_key: String in edges[key]:
				if reaches.has(next_key):
					reaches[key] = true
					grew = true
					break
	var stalled: Array[String] = []
	for key: String in states:
		if not reaches.has(key):
			stalled.append(_describe_arc(states[key]))
	stalled.sort()
	if not stalled.is_empty():
		_report_once("story flow: arc '%s' can stall in the state %s" % [arc["flag"], stalled[0]])


## True when some storylet reads or writes the arc's flag or beat.
func _arc_told(arc: Dictionary) -> bool:
	var names: Array = [arc["flag"], arc["beat"]]
	for node in _nodes:
		for i in node.arc_conds.size() / 3:
			if names.has(_arc_name_of(node.arc_conds[i * 3])):
				return true
		for branch in node.branches:
			for i in branch.arc_writes.size() / 2:
				if names.has(_arc_name_of(branch.arc_writes[i * 2])):
					return true
	return false


func _arc_name_of(slot: int) -> StringName:
	for quality: StringName in _arc_slots:
		if _arc_slots[quality] == slot:
			return quality
	return &""


func _describe_arc(state: PackedByteArray) -> String:
	var held: Array[String] = []
	for quality: StringName in _arc_slots:
		var value := state[_arc_slots[quality]]
		if value != FLAG_FALSE and value != ENUM_UNSET:
			held.append(String(quality))
	held.sort()
	return "[%s]" % ", ".join(held)


func _report_once(message: String) -> void:
	if not _reported.has(message):
		_reported[message] = true
		problems.append(message)


func _name_of(slot: int) -> StringName:
	for quality: StringName in _slots:
		if _slots[quality] == slot:
			return quality
	return &""


func _describe(state: PackedByteArray) -> String:
	var held: Array[String] = []
	for quality: StringName in _slots:
		if state[_slots[quality]] == FLAG_TRUE:
			held.append(String(quality))
	held.sort()
	return "[%s]" % ", ".join(held)
