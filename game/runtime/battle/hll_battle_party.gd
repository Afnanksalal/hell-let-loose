class_name HllBattleParty
extends RefCounted
## Turns the game's party entries ({id, name, max_hp, moves: [move ids]}) into
## engine seats. Moves a baby has forgotten are filtered out here, so the engine
## only ever sees moves the baby can use.

## A baby that has forgotten everything can still wail.
const FALLBACK_MOVE: StringName = &"tantrum_wail"


## The engine seat for one party entry.
static func participant(
	member: Dictionary, campaign: CampaignState, memory: HllMemory
) -> HllBattleParticipant:
	var known := move_ids(member)
	var usable := HllBattleRules.usable_move_ids(known, campaign, memory)
	if usable.is_empty():
		usable.append(FALLBACK_MOVE)
	return HllBattleParticipant.make(
		StringName(member["id"]),
		String(member.get("name", member["id"])),
		int(member.get("max_hp", 60)),
		usable
	)


static func participants(
	party: Array, campaign: CampaignState, memory: HllMemory
) -> Array[HllBattleParticipant]:
	var seats: Array[HllBattleParticipant] = []
	for member: Dictionary in party:
		seats.append(participant(member, campaign, memory))
	return seats


## Every move a party entry lists, in order, forgotten ones included.
static func move_ids(member: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Variant in member.get("moves", []):
		out.append(StringName(entry))
	return out


## The cards a baby's menu shows: every listed move, then the fallback when it
## had to take the place of forgotten ones.
static func card_ids(member: Dictionary, seat: HllBattleParticipant) -> Array[StringName]:
	var out := move_ids(member)
	for id in seat.move_ids:
		if not out.has(id):
			out.append(id)
	return out
