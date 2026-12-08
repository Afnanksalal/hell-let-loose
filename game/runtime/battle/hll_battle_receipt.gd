class_name HllBattleReceipt
extends RefCounted
## The host's answer to a submitted action. `reason` is one of the
## HllBattleEngine.REJECT_* codes when `accepted` is false, else empty.

var accepted: bool = false
var reason: StringName = &""


static func ok() -> HllBattleReceipt:
	var receipt := HllBattleReceipt.new()
	receipt.accepted = true
	return receipt


static func reject(code: StringName) -> HllBattleReceipt:
	var receipt := HllBattleReceipt.new()
	receipt.reason = code
	return receipt
