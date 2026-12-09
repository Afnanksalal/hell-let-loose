class_name HllSequenceRunner
extends Node2D
## Plays one fight sequence for one local player: a short get-ready beat, the sequence
## itself driven by keyboard or controller, then the result. Await `play`; it returns what
## `HllFightSequence.finish` returns, whose `events` are the log the host replays.
##
## Time is the sum of frame deltas, which is all the sequence needs: it takes `t` from its
## events and never from a clock. Presentation lives in `HllSequenceView`.

signal event_sent(event: Dictionary, feedback: Dictionary)
signal finished(result: Dictionary)

const READY_SEC: float = 1.4
const RESULT_SEC: float = 0.9

var sequence: HllFightSequence = null
var slot: int = 0

var _view: HllSequenceView = null
var _pad: HllSequenceInput = HllSequenceInput.new()
var _t: float = 0.0
var _running: bool = false
var _done: bool = false
var _result: Dictionary = {}


func _ready() -> void:
	_view = get_node_or_null("View") as HllSequenceView
	if _view == null:
		_view = HllSequenceView.new()
		_view.name = "View"
		add_child(_view)


## Plays `new_sequence` (already set up) as player `new_slot`. A sequence that was never
## set up returns a zero result at once.
func play(new_sequence: HllFightSequence, new_slot: int = 0) -> Dictionary:
	if new_sequence == null or not new_sequence.is_set_up():
		return {"score": 0.0, "events": []}
	sequence = new_sequence
	slot = clampi(new_slot, 0, new_sequence.party_size - 1)
	_t = -READY_SEC
	_done = false
	_running = true
	_view.sequence = sequence
	_view.banner = ""
	_view.caption = HllSequenceTexts.text(sequence.name_key())
	while not _done:
		await get_tree().process_frame
	return _result


## The sequence time now, negative during the get-ready beat.
func now() -> float:
	return _t


## True while the sequence takes input.
func is_playing() -> bool:
	return _running and _t >= 0.0


## Offers an event as if the player had made it (the autoplay driver and tests use it).
func offer(event: Dictionary) -> Dictionary:
	if not is_playing():
		return {"accepted": false, "reason": "not playing"}
	var verdict := sequence.input(event)
	event_sent.emit(event, verdict)
	return verdict


## Ends the sequence now (for example when the round moved on without this player).
func stop() -> void:
	if _running:
		_finish()


func _process(delta: float) -> void:
	if not _running:
		return
	var was_ready := _t < 0.0
	_t += delta
	_view.time = maxf(_t, 0.0)
	if _t < 0.0:
		_view.banner = HllSequenceTexts.text("sequence.ready")
		_view.caption = HllSequenceTexts.text(sequence.hint_key())
		return
	if was_ready:
		_cue("start")
	_view.banner = ""
	_view.caption = HllSequenceTexts.text(sequence.prompt_key(_t))
	sequence.advance(_t)
	_send(sequence.poll(_t, slot))
	if _t >= sequence.duration_sec:
		_finish()


func _input(event: InputEvent) -> void:
	if not _running or _t < 0.0:
		return
	var control := _pad.translate(event)
	if control.is_empty():
		return
	var sent := sequence.control_event(int(control["control"]), bool(control["down"]), _t, slot)
	if sent.is_empty():
		return
	get_viewport().set_input_as_handled()
	_send([sent])


func _send(events: Array) -> void:
	for sent: Dictionary in events:
		var verdict := sequence.input(sent)
		if bool(verdict.get("accepted", false)):
			_cue("hit")
		event_sent.emit(sent, verdict)


## The fight type's sound: `fight_<kind>_start` as play begins, `fight_<kind>_hit` for each
## accepted input (round-robin takes, see HllAudio).
func _cue(what: String) -> void:
	var audio := get_node_or_null("/root/Audio") as HllAudio
	if audio == null or sequence == null:
		return
	var kind: Variant = sequence.get_script().get_script_constant_map().get("KIND")
	if kind != null:
		audio.play_sfx(StringName("fight_%s_%s" % [kind, what]), 0.03)


func _finish() -> void:
	_running = false
	_result = sequence.finish()
	_view.time = sequence.duration_sec
	_view.banner = HllSequenceTexts.text(HllSequenceTexts.result_key(float(_result["score"])))
	finished.emit(_result)
	await get_tree().create_timer(RESULT_SEC).timeout
	_view.banner = ""
	_done = true
