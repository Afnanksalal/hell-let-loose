class_name HllCampaignUnlocks
extends RefCounted
## The unlock list the item and social systems share, kept in the campaign itself (D227).
## Both code against `is_unlocked(id)` and `grant(id, cause)` (the interface of the world
## workstream's HllUnlocks, which another group merges); until then the answer comes from the
## campaign's qualities, which are saved with it: an id is unlocked when `unlock_<id>` is set,
## and the rooms of the house plan are open from the first day. Granting an id writes the flag
## and logs one `unlock` journal entry with its cause.

const FLAG_PREFIX: String = "unlock_"
const JOURNAL_KIND: StringName = &"unlock"
const START_OPEN: Array[StringName] = [&"room_nursery", &"room_hall", &"room_kitchen"]
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"

var _state: CampaignState


func _init(state: CampaignState) -> void:
	_state = state


func is_unlocked(id: StringName) -> bool:
	if id == &"" or START_OPEN.has(id):
		return true
	return _state.has_flag(StringName(FLAG_PREFIX + String(id)))


## Grants an id once. Returns true when it was new.
func grant(id: StringName, cause: String) -> bool:
	if RegEx.create_from_string(ID_PATTERN).search(String(id)) == null or is_unlocked(id):
		return false
	_state.set_q(StringName(FLAG_PREFIX + String(id)), true)
	_state.log_event(JOURNAL_KIND, id, {"cause": cause.substr(0, 48)})
	return true
