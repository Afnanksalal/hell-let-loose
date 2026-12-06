class_name HllStoryEngine
extends RefCounted
## The host's story director. It picks the storylet for a phase from the campaign state,
## offers it, applies the party's choice and records what happened, and it says plainly
## when something prevents that. It reads no clock and no global random source: the same
## seed, state and choices always give the same story.
##
## The campaign state, the journal and the phase machine stay separate. The engine
## changes the first two and only reports to the third.
##
## An objective `complete` effect only completes when the party holds enough clues
## (`HllObjective.clues_needed`); otherwise it ends as failed.
##
## Results, not silence:
##   - a phase with nothing eligible is `NOTHING`;
##   - a storylet whose participant is away plays its fallback (`FALLBACK`), or is
##     `UNAVAILABLE` when nobody can stand in, and is not marked as played, so it can
##     return when the participant does;
##   - an interrupted session answers `INTERRUPTED` and freezes its objectives; `resume`
##     reoffers the storylet that was waiting, never a new roll;
##   - a choice that would leave rival flags true together is `CONTRADICTION` and changes
##     nothing.

enum OfferStatus { OFFERED, FALLBACK, RESUMED, NOTHING, UNAVAILABLE, INTERRUPTED }
enum ChoiceStatus {
	APPLIED,
	NO_STORYLET,
	INTERRUPTED,
	NOT_AVAILABLE,
	STALE,
	CONTRADICTION,
	INVALID_CONTENT,
}

var registry: HllRegistry
var selector: HllStorySelector
var state: CampaignState
var journal: HllStoryJournal
var interrupted: bool = false
var interrupt_reason: String = ""
## The story tokens that steer the selection (D163, D227): a forced storylet plays next, a
## reroll draws a scene other than the one thrown away. Null means nobody steers.
var tokens: HllStoryTokens = null


## What a phase offers the party.
class Offer:
	extends RefCounted
	var status: HllStoryEngine.OfferStatus = HllStoryEngine.OfferStatus.NOTHING
	var storylet: HllStorylet
	## The storylet that was chosen first when a fallback plays instead.
	var replaced: StringName = &""
	## Who was away, when that decided the result.
	var away: Array[StringName] = []
	## Indexes of the choices the party may take.
	var choices: Array[int] = []
	## A serial that a choice must repeat, so a late request for an old offer is refused.
	var serial: int = 0

	func has_story() -> bool:
		return storylet != null


## What a choice did.
class Outcome:
	extends RefCounted
	var status: HllStoryEngine.ChoiceStatus = HllStoryEngine.ChoiceStatus.NO_STORYLET
	## The storylet that follows at once, or null.
	var follow_up: HllStorylet
	## The offer for `follow_up`, to show next; null when nothing follows.
	var offer: Offer
	var problems: Array[String] = []

	func applied() -> bool:
		return status == HllStoryEngine.ChoiceStatus.APPLIED


var _serial: int = 0


func _init(
	p_registry: HllRegistry, p_state: CampaignState, p_journal: HllStoryJournal = null
) -> void:
	registry = p_registry
	selector = HllStorySelector.from_registry(p_registry)
	state = p_state
	journal = p_journal if p_journal != null else HllStoryJournal.new()


## True when the engine is waiting for a choice.
func has_pending() -> bool:
	return not journal.pending.is_empty()


func pending_storylet() -> HllStorylet:
	if journal.pending.is_empty():
		return null
	return selector.find(StringName(journal.pending["storylet"]))


# --- offering ---------------------------------------------------------------------


## Picks and offers the storylet for `phase`. A storylet already waiting for a choice in
## this phase is offered again instead of a new one.
func begin_phase(phase: Phase.Id) -> Offer:
	var offer := Offer.new()
	if interrupted:
		offer.status = OfferStatus.INTERRUPTED
		return offer
	var waiting := pending_storylet()
	if waiting != null and waiting.phase == phase:
		return _offer(waiting, OfferStatus.RESUMED, &"")
	journal.pending = {}
	var picked := _steered_pick(phase)
	if picked == null:
		return offer
	var played := _stand_in(picked)
	if played == null:
		offer.status = OfferStatus.UNAVAILABLE
		offer.replaced = picked.id
		offer.away = picked.missing_participants(state)
		return offer
	selector.fire(state, played)
	var status := OfferStatus.OFFERED if played == picked else OfferStatus.FALLBACK
	var made := _offer(played, status, picked.id if played != picked else &"")
	if played != picked:
		made.away = picked.missing_participants(state)
	journal.pending = {"storylet": String(played.id), "phase": int(played.phase)}
	return made


## The storylet for phase: the one a story token forces, a fresh draw after a reroll, or the
## selector's own pick. A directive is taken only when it was used for this phase.
func _steered_pick(phase: Phase.Id) -> HllStorylet:
	var directive := tokens.peek_directive() if tokens != null else {}
	match String(directive.get("directive", "")):
		HllStoryTokens.DIRECTIVE_FORCE:
			var forced := selector.find(StringName(String(directive["storylet"])))
			if forced != null and forced.phase == phase and forced.conditions_met(state):
				tokens.take_directive()
				return forced
		HllStoryTokens.DIRECTIVE_REROLL:
			var avoid: Array[StringName] = [StringName(String(directive["avoid"]))]
			var fresh := selector.pick(state, phase, avoid, int(directive["nonce"]))
			if fresh != null:
				tokens.take_directive()
				return fresh
	return selector.pick(state, phase)


## Throws away the storylet waiting in phase after a reroll was paid: the waiting offer is
## dropped and a new one is drawn. Returns the new offer, or null when nothing was waiting.
func reroll(phase: Phase.Id) -> Offer:
	var waiting := pending_storylet()
	if waiting == null or waiting.phase != phase:
		return null
	journal.pending = {}
	return begin_phase(phase)


## Marks a participant present or away. When the waiting storylet needed them, it is
## swapped for its fallback (or dropped when there is none) and the new offer is returned.
## Returns null when nothing waiting was affected.
func set_away(who: StringName, away: bool) -> Offer:
	state.set_q(StringName(HllStorylet.AWAY_PREFIX + String(who)), away)
	var waiting := pending_storylet()
	if waiting == null or not away or not waiting.participants.has(who):
		return null
	var played := _stand_in(waiting)
	var offer := Offer.new()
	if played == null:
		journal.pending = {}
		offer.status = OfferStatus.UNAVAILABLE
		offer.replaced = waiting.id
		offer.away = waiting.missing_participants(state)
		return offer
	selector.fire(state, played)
	journal.pending = {"storylet": String(played.id), "phase": int(played.phase)}
	var made := _offer(played, OfferStatus.FALLBACK, waiting.id)
	made.away = waiting.missing_participants(state)
	return made


## The storylet to play for `picked`: itself, or the first fallback whose participants are
## all present. Null when nobody can stand in.
func _stand_in(picked: HllStorylet) -> HllStorylet:
	var cursor := picked
	for _step in 8:
		if cursor.missing_participants(state).is_empty():
			return cursor
		cursor = selector.find(cursor.fallback_id)
		if cursor == null:
			return null
	return null


func _offer(storylet: HllStorylet, status: OfferStatus, replaced: StringName) -> Offer:
	var offer := Offer.new()
	offer.status = status
	offer.storylet = storylet
	offer.replaced = replaced
	offer.choices = selector.visible_choices(state, storylet)
	_serial += 1
	offer.serial = _serial
	return offer


# --- choosing ---------------------------------------------------------------------


## Applies choice `index` of the waiting storylet for the characters who took it. A
## personal clue is found by each of them; a shared clue by the party. `serial` is the
## offer's serial; pass -1 to skip the check (single-player code that cannot be late).
func choose(index: int, characters: Array[StringName], serial: int = -1) -> Outcome:
	var out := Outcome.new()
	var storylet := pending_storylet()
	out.status = _refusal(storylet, index, serial)
	if out.status != ChoiceStatus.APPLIED:
		return out
	var choice: Dictionary = storylet.choices[index]
	var problem := _content_problem(choice)
	if not problem.is_empty():
		out.status = ChoiceStatus.INVALID_CONTENT
		out.problems.append(problem)
		return out
	var before := HllStoryContract.state_problems(state)
	var trial_state := CampaignState.from_dict(state.to_dict())
	trial_state.qualities = _name_keys(trial_state.qualities)
	var trial_journal := HllStoryJournal.from_dict(journal.to_dict())
	_apply(HllStorySelector.new(), storylet, index, trial_state, trial_journal, characters)
	for found in HllStoryContract.state_problems(trial_state):
		if not before.has(found):
			out.problems.append(found)
	if not out.problems.is_empty():
		out.status = ChoiceStatus.CONTRADICTION
		return out
	var follow_id := _apply(selector, storylet, index, state, journal, characters)
	journal.pending = {}
	var follow := selector.find(follow_id) if follow_id != &"" else null
	if follow != null:
		selector.fire(state, follow)
		journal.pending = {"storylet": String(follow.id), "phase": int(follow.phase)}
		out.follow_up = follow
		out.offer = _offer(follow, OfferStatus.OFFERED, &"")
	return out


## Why a choice cannot be taken now, or APPLIED when nothing stands in the way.
func _refusal(storylet: HllStorylet, index: int, serial: int) -> ChoiceStatus:
	if interrupted:
		return ChoiceStatus.INTERRUPTED
	if storylet == null:
		return ChoiceStatus.NO_STORYLET
	if serial != -1 and serial != _serial:
		return ChoiceStatus.STALE
	if not selector.choice_available(state, storylet, index):
		return ChoiceStatus.NOT_AVAILABLE
	return ChoiceStatus.APPLIED


## Settles the choice by votes (see HllStoryVote) and applies it. `votes` maps a
## character id to a choice index.
func choose_by_vote(votes: Dictionary, serial: int = -1) -> Outcome:
	var storylet := pending_storylet()
	if storylet == null:
		return Outcome.new()
	var seed_value := (
		state.rng_seed + state.day_index * 31 + int(storylet.phase) * 7 + String(storylet.id).hash()
	)
	var result := HllStoryVote.tally(votes, selector.visible_choices(state, storylet), seed_value)
	return choose(result.index, result.supporters, serial)


func _apply(
	picker: HllStorySelector,
	storylet: HllStorylet,
	index: int,
	into_state: CampaignState,
	into_journal: HllStoryJournal,
	characters: Array[StringName]
) -> StringName:
	var follow_id := picker.apply_choice(into_state, storylet, index)
	for entry: Dictionary in storylet.choices[index].get("journal", []):
		var op := String(entry.get("op", ""))
		var target := StringName(str(entry.get("id", "")))
		match op:
			"open":
				into_journal.open_objective(target, into_state.day_index)
			"complete":
				# A case only closes as solved when enough clues were found; otherwise it
				# ends as failed, so the journal never claims what the party did not learn.
				if into_journal.is_solvable(registry, target):
					into_journal.complete_objective(target)
				else:
					into_journal.fail_objective(target)
			"fail":
				into_journal.fail_objective(target)
			"discover":
				_discover(target, into_state, into_journal, characters)
	return follow_id


func _discover(
	clue_id: StringName,
	into_state: CampaignState,
	into_journal: HllStoryJournal,
	characters: Array[StringName]
) -> void:
	var clue := registry.get_resource(HllContent.KIND_CLUE, clue_id) as HllClue
	if clue == null:
		return
	if clue.scope == HllClue.Scope.SHARED:
		var finder: StringName = characters[0] if not characters.is_empty() else &""
		into_journal.discover(clue_id, clue.scope, finder, into_state.day_index)
		into_state.set_q(HllStoryJournal.clue_flag(clue_id), true)
		return
	for who in characters:
		into_journal.discover(clue_id, clue.scope, who, into_state.day_index)


## A problem with a choice's journal effects that the content check should have caught.
func _content_problem(choice: Dictionary) -> String:
	for entry: Dictionary in choice.get("journal", []):
		var op := String(entry.get("op", ""))
		var target := StringName(str(entry.get("id", "")))
		if op == "discover" and not registry.has(HllContent.KIND_CLUE, target):
			return "unknown clue '%s'" % target
		if (
			op in ["open", "complete", "fail"]
			and not registry.has(HllContent.KIND_OBJECTIVE, target)
		):
			return "unknown objective '%s'" % target
	return ""


static func _name_keys(qualities: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in qualities:
		out[StringName(key)] = qualities[key]
	return out


# --- interruption -----------------------------------------------------------------


## Freezes the story: active objectives become `interrupted` and no phase is offered and
## no choice accepted until `resume`. The waiting storylet is kept.
func interrupt(reason: String) -> int:
	interrupted = true
	interrupt_reason = reason
	return journal.interrupt_objectives()


## Ends an interruption. Returns the offer to show again: the storylet that was waiting,
## or a `NOTHING` offer when none was.
func resume() -> Offer:
	interrupted = false
	interrupt_reason = ""
	journal.resume_objectives()
	var waiting := pending_storylet()
	if waiting == null:
		return Offer.new()
	return _offer(waiting, OfferStatus.RESUMED, &"")


# --- reading ----------------------------------------------------------------------


## What `character` can see of the journal.
func view(character: StringName) -> Array[Dictionary]:
	return journal.view(registry, character)


## Every problem the campaign has against the story contract.
func state_problems() -> Array[String]:
	return HllStoryContract.state_problems(state)
