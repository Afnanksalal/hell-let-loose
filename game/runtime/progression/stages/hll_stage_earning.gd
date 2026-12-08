class_name HllStageEarning
extends RefCounted
## What a character earns toward growing up from what they DO (D250, D251). The old measure
## was the net gain of things that fade (strong memories, mastery), so a day of play could
## lower it and a long stage stalled. Earning only counts what happened and is never taken
## back:
##
##   - a memory formed (any kind) earns "memories", plus "story" for a story choice and
##     "mastery" for a skill or habit that is learned;
##   - a memory used again on a new day earns half as much, in its own signal, and each stage
##     counts its practice afresh (a toddler's practice is new for a teen);
##   - a new `milestone_*` flag earns "milestones", and so does the first use of one of the
##     stage's own verbs (HllStageBook.note_verb).
##
## Doing the same thing again is worth less each time (HllStageBook.credit): grinding one
## memory is slow, many different things are fast. Fading does not matter: the book keeps
## what it last saw, and only a new memory, a new use or a new milestone is earned.
##
## `observe` runs once at dawn, after the day's memory step. It is deterministic from the
## book, the campaign and the memory book, and the book it fills is saved.

## Earned by a memory the first time it exists.
const FORMED: float = 1.0
## Earned by a memory that was used again on a later day, before the repeat discount.
const REUSED: float = 0.5
## Earned by a milestone the first time.
const MILESTONE: float = 1.0
const KIND_STORY: StringName = &"story"
const KIND_SKILL: StringName = &"skill"
const KIND_HABIT: StringName = &"habit"


## Looks at the campaign once and earns what happened since the last look. `stage` is the
## party's youngest stage, which scopes the discount for practice. A book that never
## looked (an old save) only records what is there: nothing is earned for the past.
static func observe(
	book: HllStageBook, state: CampaignState, chronicle: HllMemoryBook, stage: int
) -> void:
	var seen: Dictionary = book.observed["memories"]
	var milestones := HllAgeRules.count_milestones(state)
	var used: Dictionary = {}
	var ids: Array = [] if chronicle == null else chronicle.records.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	var earn := bool(book.observed["ready"])
	for id: StringName in ids:
		var record: Dictionary = chronicle.records[id]
		var table: HllMemory = (
			chronicle.habits if String(record["table"]) == "habits" else chronicle.memory
		)
		var day := int((table.entries.get(id, {}) as Dictionary).get("last_used_day", 0))
		used[String(id)] = day
		if not earn:
			continue
		var kind := StringName(String(record["kind"]))
		if not seen.has(String(id)):
			_form(book, id, kind)
		elif day > int(seen[String(id)]):
			_reuse(book, id, kind, stage)
	if earn:
		for i in range(int(book.observed["milestones"]), milestones):
			book.credit(&"milestones", "milestone:%d" % i, MILESTONE)
	book.observed = {
		"ready": true,
		"milestones": maxi(milestones, int(book.observed["milestones"])),
		"memories": used,
	}


static func _form(book: HllStageBook, id: StringName, kind: StringName) -> void:
	var key := "formed:%s" % id
	book.credit(&"memories", key, FORMED)
	if kind == KIND_STORY:
		book.credit(&"story", key, FORMED)
	elif kind == KIND_SKILL or kind == KIND_HABIT:
		book.credit(&"mastery", key, FORMED)


static func _reuse(book: HllStageBook, id: StringName, kind: StringName, stage: int) -> void:
	var key := "reused:s%d:%s" % [stage, id]
	if kind == KIND_STORY:
		book.credit(&"story", key, REUSED)
	elif kind == KIND_SKILL or kind == KIND_HABIT:
		book.credit(&"mastery", key, REUSED)
	else:
		book.credit(&"memories", key, REUSED)
