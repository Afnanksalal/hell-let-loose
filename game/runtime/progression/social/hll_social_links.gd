class_name HllSocialLinks
extends RefCounted
## The small adapter between the social systems and the parts of the game that other
## workstreams own. The host wires the callables it has; the defaults keep the systems working
## on their own, so tests and a build without those parts still run.
##
##   storylet_ok(id: StringName) -> bool         may this storylet be forced to play next?
##                                               Default: the storylet exists in the content.
##   grant(id: StringName, cause: String)        open an unlock (HllUnlocks.grant when it
##                                               exists). Default: kept in `granted`.
##   is_unlocked(id: StringName) -> bool         Default: looks in `granted`.
##
## An unlock is granted once; asking again changes nothing.

const MAX_GRANTED: int = 512

var storylet_ok: Callable = Callable()
var grant_unlock: Callable = Callable()
var unlocked_check: Callable = Callable()
## Unlocks granted through the default path, in order.
var granted: Array[StringName] = []


## True when the storylet may be forced. Without a wired check, it must exist in the content.
func can_force(storylet: StringName) -> bool:
	if storylet_ok.is_valid():
		return bool(storylet_ok.call(storylet))
	return HllContent.shared().has(HllContent.KIND_STORYLET, storylet)


func is_unlocked(id: StringName) -> bool:
	if unlocked_check.is_valid():
		return bool(unlocked_check.call(id))
	return granted.has(id)


## Grants an unlock once. Returns true when it was new.
func grant(id: StringName, cause: String) -> bool:
	if is_unlocked(id):
		return false
	if grant_unlock.is_valid():
		grant_unlock.call(id, cause)
		return true
	if granted.size() >= MAX_GRANTED:
		return false
	granted.append(id)
	return true
