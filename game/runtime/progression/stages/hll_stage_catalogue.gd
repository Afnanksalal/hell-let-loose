class_name HllStageCatalogue
extends RefCounted
## All life stages (baby, toddler, kid, teen, adult), read from game/data/aging/stages (D150).
## The stages are an ordered list. Stage `index` is the same number HllAgeRules and HllLegacy
## use, so a character at stage 2 is a kid here and at index 2 there. `problems` lists
## everything wrong with the files; a catalogue with problems must not be trusted.

const DIR: String = "res://game/data/aging/stages"
const MAX_FILES: int = 12

var problems: Array[String] = []

var _stages: Array[HllStageProfile] = []


static func load_default() -> HllStageCatalogue:
	var out := HllStageCatalogue.new()
	var dir := DirAccess.open(DIR)
	if dir == null:
		out.problems.append("%s cannot be opened" % DIR)
		return out
	var files: Array[String] = []
	for file in dir.get_files():
		if file.ends_with(".json"):
			files.append(file)
	files.sort()
	if files.size() > MAX_FILES:
		out.problems.append("too many stage files")
		return out
	var raws: Array[Dictionary] = []
	for file in files:
		var text := FileAccess.get_file_as_string("%s/%s" % [DIR, file])
		var json := JSON.new()
		if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
			out.problems.append("%s cannot be read as a JSON object" % file)
			continue
		raws.append(HllSaveCodec.revive(json.data) as Dictionary)
	out._build(raws)
	return out


static func from_dicts(raws: Array[Dictionary]) -> HllStageCatalogue:
	var out := HllStageCatalogue.new()
	out._build(raws)
	return out


func is_valid() -> bool:
	return problems.is_empty()


func count() -> int:
	return _stages.size()


func final_index() -> int:
	return _stages.size() - 1


## The profile at `index`, or null when there is none.
func at(index: int) -> HllStageProfile:
	return _stages[index] if index >= 0 and index < _stages.size() else null


func by_id(id: StringName) -> HllStageProfile:
	for stage in _stages:
		if stage.id == id:
			return stage
	return null


## Every text of every stage: localization key -> source text.
func texts() -> Dictionary:
	var out: Dictionary = {}
	for stage in _stages:
		out.merge(stage.texts())
	return out


## The label of a verb in the language of `locale`, from the first stage that has it; the id
## itself when no stage does.
func verb_label(verb_id: StringName, locale: HllLocale) -> String:
	for stage in _stages:
		if stage.has_verb(verb_id):
			var source: String = stage.verb(verb_id)["label"]
			return locale.text(
				HllStageProfile.key(stage.id, "verb", String(verb_id), "label"), source
			)
	return String(verb_id)


## Problems of the catalogue against the age rules: the stage count must match.
func problems_with(rules: HllAgeRules) -> Array[String]:
	var out: Array[String] = problems.duplicate()
	if rules.stage_count() != count():
		out.append(
			"the age rules list %d stages and the catalogue %d" % [rules.stage_count(), count()]
		)
	return out


func _build(raws: Array[Dictionary]) -> void:
	var by_index: Dictionary = {}
	for raw in raws:
		var profile := HllStageProfile.from_dict(raw, problems)
		if profile == null:
			continue
		if by_index.has(profile.index):
			problems.append("stage index %d is used twice" % profile.index)
			continue
		by_index[profile.index] = profile
	if not problems.is_empty():
		return
	if by_index.size() < 2:
		problems.append("there must be at least two stages")
		return
	var seen: Dictionary = {}
	for i in by_index.size():
		if not by_index.has(i):
			problems.append("stage indexes must run from 0 without gaps")
			return
		var profile: HllStageProfile = by_index[i]
		if seen.has(profile.id):
			problems.append("stage id %s is used twice" % profile.id)
			return
		seen[profile.id] = true
		_stages.append(profile)
