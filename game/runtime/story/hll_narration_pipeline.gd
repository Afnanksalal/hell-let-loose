class_name HllNarrationPipeline
extends RefCounted
## Turns the campaign into narration cues: a subtitle, how long to show it, and the voice
## to play at what gain. It draws no UI and plays no sound; presentation listens to
## `cue_ready` or passes a `sink` Callable, and the player's settings (volume, mute,
## subtitles) are applied here so every listener sees the same answer.
##
## Narration is rare on purpose. A line speaks only at a discovery (`after_clue`) or at a
## consequence of a real earlier choice (`after_choice`), at most `MAX_CUES_PER_PHASE`
## times a phase, and each line once per campaign (the journal remembers which).
##
## Text comes from the localization catalogue by key (`narration.<id>.text`), falling back
## to the authored text, so a missing translation never silences a line. `{choice}` in a
## line becomes the label of the option the party actually took, in the same language.

signal cue_ready(cue: Cue)
signal settings_changed

const MAX_CUES_PER_PHASE: int = 2
const READ_CHARS_PER_SECOND: float = 14.0
const MIN_SECONDS: float = 2.0
const MAX_SECONDS: float = 12.0
const DEFAULT_VOLUME: float = 0.8

var registry: HllRegistry
var locale: HllLocale
## Linear 0..1 gain for the voice track.
var volume: float = DEFAULT_VOLUME
var muted: bool = false
var subtitles: bool = true
## Optional Callable(cue: Cue) called for each cue, for audio code that prefers a hook to
## a signal.
var sink: Callable = Callable()
## Optional variety engine. A line the pipeline tells is remembered there, so the grammar
## never builds the same sentence again.
var variety: HllVariety = null


## One line, ready to present.
class Cue:
	extends RefCounted
	var line_id: StringName = &""
	var key: String = ""
	var text: String = ""
	var voice_id: StringName = &""
	## 0 when muted or when the line has no voice.
	var voice_gain: float = 0.0
	var show_subtitle: bool = true
	var seconds: float = 0.0
	var phase: Phase.Id = Phase.Id.DAY


func _init(p_registry: HllRegistry, p_locale: HllLocale = null) -> void:
	registry = p_registry
	locale = p_locale


# --- settings ---------------------------------------------------------------------


func set_volume(value: float) -> void:
	var clamped := clampf(value, 0.0, 1.0) if is_finite(value) else volume
	if clamped == volume:
		return
	volume = clamped
	settings_changed.emit()


func set_muted(value: bool) -> void:
	if value == muted:
		return
	muted = value
	settings_changed.emit()


func set_subtitles(value: bool) -> void:
	if value == subtitles:
		return
	subtitles = value
	settings_changed.emit()


## The gain a voice plays at right now.
func voice_gain() -> float:
	return 0.0 if muted else volume


func settings_to_dict() -> Dictionary:
	return {"volume": volume, "muted": muted, "subtitles": subtitles}


## Takes settings from untrusted data; bad fields keep their current value.
func apply_settings(data: Variant) -> void:
	if not data is Dictionary:
		return
	var saved: Dictionary = data
	if saved.get("volume") is float or saved.get("volume") is int:
		set_volume(float(saved["volume"]))
	if saved.get("muted") is bool:
		set_muted(saved["muted"])
	if saved.get("subtitles") is bool:
		set_subtitles(saved["subtitles"])


# --- cues -------------------------------------------------------------------------


## The cues that would play now, in order. Changes nothing.
func plan(phase: Phase.Id, state: CampaignState, journal: HllStoryJournal) -> Array[Cue]:
	var lines: Array[HllNarrationLine] = []
	for id in registry.ids(HllContent.KIND_NARRATION):
		var line := registry.get_resource(HllContent.KIND_NARRATION, id) as HllNarrationLine
		if _speaks(line, phase, state, journal):
			lines.append(line)
	lines.sort_custom(
		func(a: HllNarrationLine, b: HllNarrationLine) -> bool:
			if a.priority != b.priority:
				return a.priority > b.priority
			return String(a.id) < String(b.id)
	)
	var out: Array[Cue] = []
	for line in lines:
		if out.size() >= MAX_CUES_PER_PHASE:
			break
		out.append(_cue(line, state))
	return out


## Plans, remembers the lines as told and delivers each cue to the listeners.
func play(phase: Phase.Id, state: CampaignState, journal: HllStoryJournal) -> Array[Cue]:
	var cues := plan(phase, state, journal)
	for cue in cues:
		journal.mark_narrated(cue.line_id)
		if variety != null:
			variety.remember(&"narrator", cue.text)
		cue_ready.emit(cue)
		if sink.is_valid():
			sink.call(cue)
	return cues


func _speaks(
	line: HllNarrationLine, phase: Phase.Id, state: CampaignState, journal: HllStoryJournal
) -> bool:
	if line.phase != phase or journal.was_narrated(line.id):
		return false
	for cond: Dictionary in line.conditions:
		if not HllStorylet.check_condition(cond, state):
			return false
	if line.after_clue != &"" and not _clue_known(journal, line.after_clue):
		return false
	if not line.after_choice.is_empty() and _choice_made(state, line.after_choice) < 0:
		return false
	return true


static func _clue_known(journal: HllStoryJournal, clue_id: StringName) -> bool:
	for entry in journal.clues:
		if entry["id"] == String(clue_id):
			return true
	return false


## The index the party last took at that storylet when it matches the line, else -1.
static func _choice_made(state: CampaignState, wanted: Dictionary) -> int:
	var storylet := StringName(wanted.get("storylet", ""))
	var index: Variant = wanted.get("index")
	for i in range(state.journal.size() - 1, -1, -1):
		var entry := state.journal[i]
		if entry.get("kind") == HllStorySelector.JOURNAL_CHOICE and entry.get("id") == storylet:
			var taken: Variant = (entry.get("data", {}) as Dictionary).get("index")
			return int(taken) if HllStorylet.same_value(taken, index) else -1
	return -1


func _cue(line: HllNarrationLine, state: CampaignState) -> Cue:
	var cue := Cue.new()
	cue.line_id = line.id
	cue.phase = line.phase
	cue.key = HllRegistry.loc_key(HllContent.KIND_NARRATION, line.id, "text")
	var template := _localized(cue.key, line.text)
	if not line.after_choice.is_empty():
		template = template.replace("{choice}", _choice_label(line.after_choice))
	cue.text = HllStorylet.render_template(template, state)
	cue.voice_id = line.voice_id
	cue.voice_gain = 0.0 if line.voice_id == &"" else voice_gain()
	cue.show_subtitle = subtitles
	cue.seconds = clampf(float(cue.text.length()) / READ_CHARS_PER_SECOND, MIN_SECONDS, MAX_SECONDS)
	return cue


func _choice_label(wanted: Dictionary) -> String:
	var storylet_id := StringName(wanted.get("storylet", ""))
	var index := int(wanted.get("index", -1))
	var storylet := registry.get_resource(HllContent.KIND_STORYLET, storylet_id) as HllStorylet
	if storylet == null or index < 0 or index >= storylet.choices.size():
		return ""
	var authored := String(storylet.choices[index].get("label", ""))
	var key := HllRegistry.loc_key(HllContent.KIND_STORYLET, storylet_id, "choice_%d_label" % index)
	return _localized(key, authored)


func _localized(key: String, fallback: String) -> String:
	if locale == null:
		return fallback
	return locale.text(key, fallback)
