class_name HllLookGate
extends RefCounted
## The host's check of a look a player presents. A client sends part ids and colour
## indices only. The gate checks the shape, then asks the composer whether the host's own
## registry has every id and the parts fit together. Anything else is refused with a reason
## the player can read, and the host keeps the look it had.
##
## An older client sends `{"onesie": int, "skin": int}` and nothing else. That is read as
## the default parts in those colours (see HllLook.from_legacy), so it still joins.

var composer: HllComposer


## What `admit` decided.
class Admission:
	extends RefCounted
	## The look to keep, or null when refused.
	var look: HllLook = null
	## Why it was refused, or empty.
	var reason: String = ""
	## True when the payload was the old onesie and skin form.
	var legacy: bool = false

	func ok() -> bool:
		return look != null


func _init(p_composer: HllComposer = null) -> void:
	composer = p_composer if p_composer != null else HllComposer.new()


func admit(raw: Variant) -> Admission:
	var out := Admission.new()
	if not raw is Dictionary:
		out.reason = "Your character did not arrive."
		return out
	var data: Dictionary = raw
	var look: HllLook
	if HllLook.is_legacy(data):
		out.legacy = true
		look = HllLook.from_legacy(data.get("onesie"), data.get("skin"))
	else:
		var parsed := HllLook.parse(data)
		if not parsed.ok():
			out.reason = "Your character was refused: %s" % parsed.error
			return out
		look = parsed.look
	var checked := composer.check(look)
	if not checked.ok():
		out.legacy = false
		out.reason = "Your character was refused: %s" % checked.first_message()
		return out
	out.look = look
	return out
