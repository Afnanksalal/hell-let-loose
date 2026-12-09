class_name HllLipSync
extends Node
## Moves a rig's mouth while the Voice autoload speaks as one of `speakers`.
##
## Add it as a child of whatever owns the rig. It listens to `Voice.line_started` while it
## is in the tree and hands the clip's viseme list to `HllRig.lip_sync`; the rig releases the
## mouth by itself after the last viseme, and `line_finished` closes it early.

var rig: HllRig
var speakers: Array[StringName] = []
## How many visemes lists this binder has handed to the rig (tests read it).
var started: int = 0

var _voice: Node = null


## Binds `p_rig` to the speaker ids `ids` (cast, pack or boss ids of the voice manifest).
static func attach(owner: Node, p_rig: HllRig, ids: Array[StringName]) -> HllLipSync:
	var binder := HllLipSync.new()
	binder.name = "LipSync"
	binder.rig = p_rig
	binder.speakers = ids
	owner.add_child(binder)
	return binder


func _enter_tree() -> void:
	_voice = HllVoice.get_voice()
	if _voice == null:
		return
	_voice.line_started.connect(_on_line_started)
	_voice.line_finished.connect(_on_line_finished)


func _exit_tree() -> void:
	if _voice != null and is_instance_valid(_voice):
		_voice.line_started.disconnect(_on_line_started)
		_voice.line_finished.disconnect(_on_line_finished)
	_voice = null


## Whether `speaker` is one this binder moves a mouth for.
func listens_to(speaker: StringName) -> bool:
	return speakers.has(speaker)


func _on_line_started(speaker: StringName, _clip: String, visemes: Array) -> void:
	if rig == null or not is_instance_valid(rig) or not listens_to(speaker):
		return
	if rig.lip_sync(visemes):
		started += 1


func _on_line_finished(speaker: StringName, _clip: String) -> void:
	if rig != null and is_instance_valid(rig) and listens_to(speaker):
		rig.stop_lip_sync()
