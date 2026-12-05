class_name HllBossMemory
extends RefCounted
## What the bosses remember about this campaign: which moves the party leans on, how
## each boss fight went, which lines and sequences were already seen, and the local
## unlock list used until the world's own list is connected. It is the campaign
## section `bosses`. The host owns the only writable copy.
##
## Saved data is untrusted: `from_dict` returns null for anything that does not fit
## SCHEMA, and `from_dict_or_default` falls back to a fresh memory.

const SAVE_VERSION: int = 1
const SECTION: StringName = &"bosses"
const MAX_ENTRIES: int = 512
const MAX_COUNT: int = 1000000
const MAX_KEY: int = 96
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const COUNT_SPEC: Dictionary = {"type": "int", "min": 0, "max": MAX_COUNT}
const COUNTS_SPEC: Dictionary = {
	"type": "dict", "max": MAX_ENTRIES, "key_max": MAX_KEY, "values": COUNT_SPEC
}
const SCHEMA: Dictionary = {
	"type": "dict",
	"strict": true,
	"required": ["version"],
	"fields":
	{
		"version": {"type": "int", "min": SAVE_VERSION, "max": SAVE_VERSION},
		"move_use": COUNTS_SPEC,
		"fights":
		{
			"type": "dict",
			"max": MAX_ENTRIES,
			"key_max": MAX_KEY,
			"values":
			{
				"type": "dict",
				"strict": true,
				"fields":
				{
					"seen": COUNT_SPEC,
					"won": COUNT_SPEC,
					"lost": COUNT_SPEC,
					"best_rounds": COUNT_SPEC,
				},
			},
		},
		"barks": COUNTS_SPEC,
		"novelty": COUNTS_SPEC,
		"sequences": COUNTS_SPEC,
		"unlocks":
		{
			"type": "dict",
			"max": MAX_ENTRIES,
			"key_max": MAX_KEY,
			"values": {"type": "string", "max": MAX_KEY},
		},
	},
}

## baby move id -> times a party member used it against a boss
var move_use: Dictionary = {}
## boss id -> {seen, won, lost, best_rounds}
var fights: Dictionary = {}
## bark key -> times said
var barks: Dictionary = {}
## "kind|key" -> times picked, the local novelty history
var novelty: Dictionary = {}
## sequence id -> times asked for
var sequences: Dictionary = {}
## unlock id -> cause, the local unlock list
var unlocks: Dictionary = {}


static func default() -> HllBossMemory:
	return HllBossMemory.new()


## The problem with `data` as a boss memory section, or an empty string.
static func problem_with(data: Variant) -> String:
	if not data is Dictionary:
		return "$: must be an object"
	var problem := HllSchema.validate(data, SCHEMA)
	if not problem.is_empty():
		return problem
	var pattern := RegEx.create_from_string(ID_PATTERN)
	var section: Dictionary = data
	for field: String in ["move_use", "sequences"]:
		for key: Variant in (section.get(field, {}) as Dictionary):
			if pattern.search(String(key)) == null:
				return "$.%s: '%s' is not an id" % [field, key]
	for key: Variant in (section.get("fights", {}) as Dictionary):
		if pattern.search(String(key)) == null:
			return "$.fights: '%s' is not an id" % key
	for key: Variant in (section.get("unlocks", {}) as Dictionary):
		if pattern.search(String(key)) == null:
			return "$.unlocks: '%s' is not an id" % key
	return ""


## A memory from saved data, or null when the data is not valid.
static func from_dict(data: Variant) -> HllBossMemory:
	if not problem_with(data).is_empty():
		return null
	var section: Dictionary = data
	var memory := HllBossMemory.new()
	memory.move_use = _counts(section.get("move_use", {}))
	memory.barks = _counts(section.get("barks", {}))
	memory.novelty = _counts(section.get("novelty", {}))
	memory.sequences = _counts(section.get("sequences", {}))
	for boss_id: Variant in (section.get("fights", {}) as Dictionary):
		var row: Dictionary = (section["fights"] as Dictionary)[boss_id]
		memory.fights[String(boss_id)] = {
			"seen": int(row.get("seen", 0)),
			"won": int(row.get("won", 0)),
			"lost": int(row.get("lost", 0)),
			"best_rounds": int(row.get("best_rounds", 0)),
		}
	for unlock_id: Variant in (section.get("unlocks", {}) as Dictionary):
		memory.unlocks[String(unlock_id)] = String((section["unlocks"] as Dictionary)[unlock_id])
	return memory


static func from_dict_or_default(data: Variant) -> HllBossMemory:
	var memory := from_dict(data)
	return memory if memory != null else HllBossMemory.new()


func to_dict() -> Dictionary:
	var out_fights: Dictionary = {}
	for boss_id: Variant in fights:
		out_fights[boss_id] = (fights[boss_id] as Dictionary).duplicate()
	return {
		"version": SAVE_VERSION,
		"move_use": move_use.duplicate(),
		"fights": out_fights,
		"barks": barks.duplicate(),
		"novelty": novelty.duplicate(),
		"sequences": sequences.duplicate(),
		"unlocks": unlocks.duplicate(),
	}


## Total fights recorded against any boss.
func total_fights() -> int:
	var total := 0
	for boss_id: Variant in fights:
		total += int((fights[boss_id] as Dictionary).get("seen", 0))
	return total


func fights_against(boss_id: StringName) -> int:
	return int((fights.get(String(boss_id), {}) as Dictionary).get("seen", 0))


func defeated(boss_id: StringName) -> bool:
	return int((fights.get(String(boss_id), {}) as Dictionary).get("won", 0)) > 0


## The party's favourite baby moves, most used first. Ties go to the lower id.
func favourite_moves(limit: int = 3) -> Array[StringName]:
	var ids: Array[StringName] = []
	for move_id: Variant in move_use:
		if int(move_use[move_id]) > 0:
			ids.append(StringName(move_id))
	ids.sort_custom(
		func(a: StringName, b: StringName) -> bool:
			var left := int(move_use[String(a)])
			var right := int(move_use[String(b)])
			return left > right if left != right else String(a) < String(b)
	)
	return ids.slice(0, maxi(limit, 0))


func record_move_use(move_id: StringName, times: int = 1) -> void:
	_bump(move_use, String(move_id), times)


func record_bark(key: String) -> void:
	_bump(barks, key, 1)


func record_sequence(sequence_id: StringName) -> void:
	_bump(sequences, String(sequence_id), 1)


func record_novelty(kind: StringName, key: StringName) -> void:
	_bump(novelty, novelty_key(kind, key), 1)


func novelty_count(kind: StringName, key: StringName) -> int:
	return int(novelty.get(novelty_key(kind, key).left(MAX_KEY), 0))


static func novelty_key(kind: StringName, key: StringName) -> String:
	return "%s|%s" % [kind, key]


## Records the end of one fight. Keeps the fastest win.
func record_fight(boss_id: StringName, won: bool, rounds: int) -> void:
	var key := String(boss_id)
	if not fights.has(key) and fights.size() >= MAX_ENTRIES:
		return
	var row: Dictionary = fights.get(key, {"seen": 0, "won": 0, "lost": 0, "best_rounds": 0})
	row["seen"] = mini(int(row["seen"]) + 1, MAX_COUNT)
	if won:
		row["won"] = mini(int(row["won"]) + 1, MAX_COUNT)
		var best := int(row["best_rounds"])
		row["best_rounds"] = rounds if best == 0 else mini(best, rounds)
	else:
		row["lost"] = mini(int(row["lost"]) + 1, MAX_COUNT)
	fights[key] = row


static func _bump(table: Dictionary, raw_key: String, times: int) -> void:
	var key := raw_key.left(MAX_KEY)
	if times <= 0 or (not table.has(key) and table.size() >= MAX_ENTRIES):
		return
	table[key] = mini(int(table.get(key, 0)) + times, MAX_COUNT)


static func _counts(source: Variant) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in (source as Dictionary):
		out[String(key)] = int((source as Dictionary)[key])
	return out
