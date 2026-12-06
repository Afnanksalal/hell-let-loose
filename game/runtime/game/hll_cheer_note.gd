class_name HllCheerNote
extends RefCounted
## The "CHEER! +N%" note a helper's perfect notes earn the fighters, and the rule behind it.


## The battle's cheer rule for a co-op host: helpers (players without a baby) lift a
## front-line accuracy a little. The returned `func(accuracy, perfect) -> float` takes
## `perfect`, each cheering helper's share of perfect notes this round (see HllNetBattle),
## and tells every peer about a bonus.
static func scorer(net: HllNet) -> Callable:
	return func(accuracy: float, perfect: Dictionary) -> float:
		var scores := {&"fighter": accuracy}
		var bonus := HllLoopRules.apply_cheer(scores, perfect, perfect.keys())
		if bonus > 0.0:
			net.broadcast_event(&"cheer", {"bonus": bonus})
		return scores[&"fighter"]
