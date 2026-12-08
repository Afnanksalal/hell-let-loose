class_name HllBattleCards
extends RefCounted
## The cards of a baby's move menu, from plain values: the moves it knows (forgotten ones greyed
## out, lent skills of its body states included) and its warm bottle on each downed friend.

const ITEM_LABEL := "Warm bottle"


## Every card of `member` (a party entry). `seat` is its engine seat, or null on a client, which
## then knows the moves only from `usable`, the moves the engine lets the baby use now.
## `bottles` are the item cards of `bottle_cards`; `names` maps a party id to its name.
static func entries(
	member: Dictionary,
	seat: HllBattleParticipant,
	usable: Array,
	bottles: Array[Dictionary],
	names: Dictionary
) -> Array[Dictionary]:
	if seat == null:
		var legal: Array[StringName] = []
		for move_id: Variant in usable:
			legal.append(StringName(move_id))
		var id := StringName(member["id"])
		seat = HllBattleParticipant.make(id, String(names.get(id, id)), 1, legal)
	var out: Array[Dictionary] = []
	for move_id in HllBattleParty.card_ids(member, seat):
		out.append({"move": HllBattleData.move(move_id), "usable": usable.has(move_id)})
	for card in bottles:
		var target := StringName(card["target"])
		out.append(item_entry(StringName(card["item"]), target, String(names.get(target, target))))
	return out


static func item_entry(item: StringName, target: StringName, who: String) -> Dictionary:
	return {
		"item": item,
		"target": target,
		"label": ITEM_LABEL,
		"flavor": "A warm bottle wakes %s. It costs no turn." % who,
		"info": "WAKE %s" % who.to_upper(),
		"usable": true,
	}


## Item cards the baby `id` may play now in the view `state`: its bottle on each downed friend.
static func bottle_cards(
	state: Dictionary, id: StringName, bottle: StringName
) -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	if bottle == &"" or state["actors"][id]["downed"]:
		return cards
	for other: StringName in state["order"]:
		var member: Dictionary = state["actors"][other]
		if member["side"] == &"party" and member["downed"]:
			cards.append({"item": bottle, "target": other})
	return cards
