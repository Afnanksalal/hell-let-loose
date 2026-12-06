class_name HllStoryFront
extends RefCounted
## The game's side of the story: the authority's HllStoryEngine and HllNarrationPipeline,
## and the party's votes. The game asks it for an offer for each phase, passes the players'
## votes in and takes the outcome out. Everything it hands over is plain data, small enough
## for one network message, so a co-op client shows exactly what the host decided.
##
## An offer is {"id", "serial", "choices", "cues"}: the storylet (empty when nothing plays),
## the serial a vote must repeat, the choice indexes the party may take, and the narration
## lines to show. An outcome is {"serial", "index", "status", "next"}: the offer that was
## settled, the choice taken, whether it applied, and the offer that follows (empty when
## the chain ends).
##
## Votes: each present character votes once for a choice on offer. The choice settles when
## every voter has voted, or when `VOTE_SECONDS` have passed (the votes so far count; no
## vote at all takes the first choice, see HllStoryVote). A solo player is the only voter.

## How long a party waits for the last vote.
const VOTE_SECONDS: float = 45.0
const CUE_LIMIT: int = HllNarrationPipeline.MAX_CUES_PER_PHASE
## The phases a story vote is taken in.
const STORY_PHASES: Array[int] = [Phase.Id.DAY, Phase.Id.SUNSET, Phase.Id.NIGHT, Phase.Id.DAWN]

var engine: HllStoryEngine
var narration: HllNarrationPipeline
## The offer being voted on, or null.
var current: HllStoryEngine.Offer

var _campaign: CampaignState
var _votes: Dictionary = {}
var _voters: Array[StringName] = []
var _waited: float = 0.0


## Starts the story of `campaign`, with the journal of a loaded save (null for a new game).
func begin(p_campaign: CampaignState, journal: HllStoryJournal = null) -> void:
	_campaign = p_campaign
	var registry := HllContent.shared()
	engine = HllStoryEngine.new(registry, p_campaign, journal)
	narration = HllNarrationPipeline.new(registry, HllContent.locale())
	current = null
	_votes.clear()
	_voters.clear()
	_waited = 0.0


func journal() -> HllStoryJournal:
	return engine.journal


## The characters whose votes count now (the babies of the players who are here).
func set_voters(characters: Array[StringName]) -> void:
	_voters = characters.duplicate()


# --- offering --------------------------------------------------------------------------


## Offers the story of `phase` and plays its narration. Returns the offer as plain data.
func offer(phase: Phase.Id) -> Dictionary:
	var made := engine.begin_phase(phase)
	var cues := narration.play(phase, _campaign, engine.journal)
	return _open(made, cues)


## A reroll token was paid in phase: the waiting offer is thrown away and a new one drawn.
## Returns the new offer as plain data, or {} when nothing was waiting.
func reroll(phase: Phase.Id) -> Dictionary:
	var made := engine.reroll(phase)
	if made == null:
		return {}
	return _open(made)


func _open(made: HllStoryEngine.Offer, cues: Array = []) -> Dictionary:
	_votes.clear()
	_waited = 0.0
	current = made if made.has_story() else null
	return _plain(made, cues)


static func _plain(made: HllStoryEngine.Offer, cues: Array) -> Dictionary:
	var lines: Array[String] = []
	for cue: HllNarrationPipeline.Cue in cues:
		if cue.show_subtitle and lines.size() < CUE_LIMIT:
			lines.append(cue.text)
	var out: Dictionary = {"id": "", "serial": 0, "choices": [], "cues": lines}
	if made.has_story():
		out["id"] = String(made.storylet.id)
		out["serial"] = made.serial
		out["choices"] = made.choices.duplicate()
	return out


# --- voting ----------------------------------------------------------------------------


## One vote. Returns "" when it counts, or why it does not (a stale offer, a choice that is
## not on offer, a character that is not voting). A vote may be changed until the choice
## settles.
func vote(character: StringName, index: int, serial: int) -> String:
	if current == null:
		return "There is nothing to choose."
	if serial != current.serial:
		return "That choice is out of date."
	if not current.choices.has(index):
		return "That choice is not available."
	if not _voters.has(character):
		return "That character is not voting."
	_votes[character] = index
	return ""


## True when the choice can settle: everyone voting has voted.
func ready() -> bool:
	if current == null:
		return false
	for who in _voters:
		if not _votes.has(who):
			return false
	return true


## Counts the time the party has waited. Returns true when the wait is over.
func wait(seconds: float) -> bool:
	if current == null:
		return false
	_waited += seconds
	return _waited >= VOTE_SECONDS


## Settles the choice from the votes so far. Returns the outcome as plain data.
func settle() -> Dictionary:
	var before := current
	var out: Dictionary = {
		"serial": 0, "index": -1, "status": int(HllStoryEngine.ChoiceStatus.NO_STORYLET)
	}
	out["next"] = {}
	if before == null:
		return out
	var result := engine.choose_by_vote(_votes, before.serial)
	out["serial"] = before.serial
	out["status"] = int(result.status)
	out["index"] = _chosen_index()
	current = null
	_votes.clear()
	if result.applied() and result.offer != null:
		out["next"] = _open(result.offer)
	return out


## The index the settled vote picked: the one the engine wrote in the campaign journal.
func _chosen_index() -> int:
	for i in range(_campaign.journal.size() - 1, -1, -1):
		var entry := _campaign.journal[i]
		if entry.get("kind") == HllStorySelector.JOURNAL_CHOICE:
			return int((entry.get("data", {}) as Dictionary).get("index", -1))
	return -1


# --- people leaving and coming back -------------------------------------------------------


## A character left (or came back). Returns the offer to show again when it changed what
## the party is waiting on, or an empty dictionary.
func set_away(character: StringName, away: bool) -> Dictionary:
	var swapped := engine.set_away(character, away)
	if away:
		_votes.erase(character)
	if swapped == null:
		return {}
	return _open(swapped)


## What a story vote must look like, and when it may come.
static func choice_spec() -> HllActionSpec:
	var spec := (
		HllActionSpec
		. with_schema(
			{
				"type": "dict",
				"strict": true,
				"required": ["index", "serial"],
				"fields":
				{
					"index": {"type": "int", "min": 0, "max": HllStoryValidator.MAX_CHOICES - 1},
					"serial": {"type": "int", "min": 0, "max": 1 << 40},
				},
			}
		)
	)
	spec.require_running = true
	spec.phases = STORY_PHASES
	return spec


## Who the portrait in the bubble shows: the narrator bear, unless the story names someone.
static func speaker_for(storylet: HllStorylet) -> StringName:
	var id := String(storylet.id)
	for pair: Array in [
		["parent", &"parent"],
		["dog", &"dog"],
		["lost", &"baby_scared"],
		["won", &"baby_happy"],
		["breakout", &"baby_sneaky"],
		["heist", &"baby_sneaky"],
		["night_open", &"baby_determined"],
	]:
		if id.contains(pair[0]):
			return pair[1]
	return &"narrator"
