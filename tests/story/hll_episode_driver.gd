class_name HllEpisodeDriver
extends RefCounted
## Plays the first episode headlessly from a decisions of decisions, so a test can enumerate
## every branch. Each decision point takes the next number of the decisions; when the decisions
## runs out at a decision with several options, `need` says how many, and the caller extends
## the decisions with each of them.
##
## Decisions, in order: the suspicion the party starts with, whether the dog is away, the
## day choice, the sunset choice, whether the bedtime escape fails, the night choice and
## the battle result (both skipped when caught), the dawn choice, and the choice of the
## storylet the next day opens with. The driver checks the story's own rules after every
## step and collects what it finds in `errors`.

const SUSPICION_START: Array[int] = [10, 70]
const BATTLE_RESULTS: Array[String] = ["won", "lost", "skipped"]
const CHARACTER := &"ana"

var decisions: Array[int] = []
## 0 when the decisions was long enough; otherwise how many options the next decision has.
var need: int = 0
var errors: Array[String] = []
var played: Array[String] = []
var taken: Array[String] = []
var cue_ids: Array[String] = []
var state: CampaignState
var engine: HllStoryEngine
var pipeline: HllNarrationPipeline
var battle: String = ""

var _cursor: int = 0
var _registry: HllRegistry


func _init(p_script: Array[int], p_registry: HllRegistry) -> void:
	decisions = p_script
	_registry = p_registry


## Runs the episode. Returns true when it ran to the end.
func run() -> bool:
	state = CampaignState.new()
	state.rng_seed = 20260
	state.day_index = 1
	engine = HllStoryEngine.new(_registry, state)
	pipeline = HllNarrationPipeline.new(_registry)
	var finished := _play_day_one() and _phase(Phase.Id.DAWN)
	if finished:
		state.day_index += 1
		finished = _phase(Phase.Id.DAY)
	if finished:
		_check_end()
	return finished


## The setup, the day, the sunset, and the night unless the party was caught.
func _play_day_one() -> bool:
	var start := _decide(SUSPICION_START.size())
	var away := _decide(2) if start >= 0 else -1
	if start < 0 or away < 0:
		return false
	state.set_q(&"suspicion", float(SUSPICION_START[start]))
	state.set_q(&"away_dog", away == 1)
	if not _phase(Phase.Id.DAY) or not _phase(Phase.Id.SUNSET):
		return false
	var caught := _decide(2)
	if caught < 0:
		return false
	state.set_q(&"bedtime_caught", caught == 1)
	return caught == 1 or _play_night()


## The night and its battle, whose result the game (here, the decisions) writes.
func _play_night() -> bool:
	if not _phase(Phase.Id.NIGHT):
		return false
	var result := _decide(BATTLE_RESULTS.size())
	if result < 0:
		return false
	battle = BATTLE_RESULTS[result]
	if battle != "skipped":
		state.set_q(&"night_won", battle == "won")
		state.set_q(&"night_lost", battle == "lost")
	return true


## Plays one phase: narration, the offer, and the party's choice (with its follow-ups).
func _phase(phase: Phase.Id) -> bool:
	for cue in pipeline.play(phase, state, engine.journal):
		cue_ids.append(String(cue.line_id))
	var offer := engine.begin_phase(phase)
	if offer.status == HllStoryEngine.OfferStatus.NOTHING or not offer.has_story():
		errors.append("%s offered nothing, so the phase has nothing to play" % Phase.label(phase))
		return true
	while offer != null and offer.has_story():
		var storylet := offer.storylet
		played.append(String(storylet.id))
		if offer.choices.is_empty():
			errors.append("%s offered no choice (soft lock)" % storylet.id)
			return true
		var pick := _decide(offer.choices.size())
		if pick < 0:
			return false
		var index := offer.choices[pick]
		taken.append("%s:%d" % [storylet.id, index])
		var outcome := engine.choose(index, [CHARACTER], offer.serial)
		if not outcome.applied():
			errors.append(
				"%s choice %d refused with status %d" % [storylet.id, index, outcome.status]
			)
			return true
		_check_state("after %s choice %d" % [storylet.id, index])
		if outcome.follow_up == null:
			break
		offer = outcome.offer
	return true


func _decide(options: int) -> int:
	if _cursor >= decisions.size():
		need = options
		return -1
	var value := decisions[_cursor]
	_cursor += 1
	return value


func _check_state(context: String) -> void:
	for problem in HllStoryContract.state_problems(state):
		errors.append("%s: %s" % [context, problem])


func _check_end() -> void:
	_check_state("at the end")
	if engine.has_pending():
		errors.append("a storylet is still waiting")
	if not state.has_flag(&"ep1_done"):
		errors.append("the episode did not finish")
	var objective := engine.journal.objective_state(&"ep1_find_source")
	if objective != "done" and objective != "failed":
		errors.append("the objective ended as '%s'" % objective)
	if objective == "done" and not engine.journal.is_solvable(_registry, &"ep1_find_source"):
		errors.append("the objective is done without enough clues")
	for flag in [&"night_opened", &"night_won", &"night_lost"]:
		if state.has_flag(flag):
			errors.append("%s is still set after dawn" % flag)
	var seen: Dictionary = {}
	for id in cue_ids:
		if seen.has(id):
			errors.append("narration line %s was told twice" % id)
		seen[id] = true
	for objective_view in engine.view(CHARACTER):
		for clue: Dictionary in objective_view["clues"]:
			if not engine.journal.has_clue(clue["id"], CHARACTER):
				errors.append("the journal shows clue %s the character does not have" % clue["id"])


func outcome() -> String:
	return String(state.get_q(&"ep1_outcome", ""))
