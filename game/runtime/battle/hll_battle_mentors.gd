class_name HllBattleMentors
extends RefCounted
## The grown-ups a fighter may call in a night's battle (D226), as the battle scene sees them:
## free cards in the move menu and the request that asks one for help. The social host decides
## whether the help comes; the scene only shows the cards and the answer.

## `func() -> Array[Dictionary]`: the mentors a fighter may call now, as cards
## {mentor, label, flavor, info}.
var cards: Callable = Callable()
## `func(mentor: String, battle_id: String) -> String`: asks a mentor for help; the answer.
var caller: Callable = Callable()


## The mentors of a battle's options: `mentor_cards` and `call_mentor` (both optional).
static func from_options(options: Dictionary) -> HllBattleMentors:
	var out := HllBattleMentors.new()
	out.cards = options.get("mentor_cards", Callable())
	out.caller = options.get("call_mentor", Callable())
	return out


## The menu entries of the mentors that can be called now, each aimed at `target` (the foe).
func entries(target: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not cards.is_valid():
		return out
	for card: Dictionary in cards.call():
		(
			out
			. append(
				{
					"item": &"mentor",
					"mentor": String(card["mentor"]),
					"target": target,
					"label": String(card["label"]),
					"flavor": String(card["flavor"]),
					"info": String(card["info"]),
					"usable": true,
				}
			)
		)
	return out


## Asks `mentor` for help in the battle `battle_id`. Returns the answer, or "" when nobody
## can be asked.
func ask(mentor: String, battle_id: String) -> String:
	return String(caller.call(mentor, battle_id)) if caller.is_valid() else ""
