class_name HllMemoryEvents
extends RefCounted
## Builds the events HllMemoryBook.ingest takes from what the game already reports: a
## choice in the campaign journal (HllStorySelector.JOURNAL_CHOICE), a household verb that
## succeeded, a move the host accepted in a battle and a battle result
## (HllBattleEngine.result). Each event id names the generation, day and what happened, so
## the same happening reported twice is counted once.


## From a campaign journal entry of kind `choice`. Other entries give an empty event.
static func from_journal_entry(entry: Dictionary, generation: int) -> Dictionary:
	if entry.get("kind") != HllStorySelector.JOURNAL_CHOICE:
		return {}
	var data: Variant = entry.get("data", {})
	var index := int((data as Dictionary).get("index", 0)) if data is Dictionary else 0
	var storylet := String(entry.get("id", ""))
	return {
		"type": "story_choice",
		"event_id":
		"g%d_d%d_choice_%s_%d" % [generation, int(entry.get("day", 0)), storylet, index],
		"storylet": storylet,
		"index": index,
	}


## From an accepted household request. `serial` tells apart two uses of one verb in a day.
static func from_household_verb(
	verb: StringName, actor: StringName, day: int, generation: int, serial: int
) -> Dictionary:
	return {
		"type": "household_verb",
		"event_id": "g%d_d%d_verb_%s_%s_%d" % [generation, day, verb, actor, serial],
		"verb": String(verb),
		"actor": String(actor),
	}


## From a move the host accepted in a battle round.
static func from_battle_move(
	move: StringName, actor: StringName, day: int, generation: int, round_number: int
) -> Dictionary:
	return {
		"type": "battle_move",
		"event_id": "g%d_d%d_move_%s_%s_%d" % [generation, day, move, actor, round_number],
		"move": String(move),
		"actor": String(actor),
	}


## From `HllBattleEngine.result()` of a finished battle.
static func from_battle_result(
	result: Dictionary, enemy: StringName, day: int, generation: int
) -> Dictionary:
	return {
		"type": "battle_end",
		"event_id": "g%d_d%d_battle_%s" % [generation, day, enemy],
		"enemy": String(enemy),
		"outcome": String(result.get("outcome", "")),
	}


## From a relationship the story or household establishes with a character.
static func from_friendship(friend: StringName, day: int, generation: int) -> Dictionary:
	return {
		"type": "friendship",
		"event_id": "g%d_d%d_friend_%s" % [generation, day, friend],
		"friend": String(friend),
	}
