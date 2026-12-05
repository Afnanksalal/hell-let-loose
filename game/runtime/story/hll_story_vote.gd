class_name HllStoryVote
extends RefCounted
## Settles one story choice for a party. Each present character may vote once for a
## choice that is on offer; the most votes win. A tie goes to the option a seeded roll
## picks, so the same votes and seed always give the same result, and no player's seat
## order decides it. No valid vote at all (everyone idle or away) takes the first
## offered choice, so the story always moves on.

enum Status { VOTED, TIE_BROKEN, NO_VOTES }


class Result:
	extends RefCounted
	var status: HllStoryVote.Status = HllStoryVote.Status.NO_VOTES
	## The winning choice index.
	var index: int = -1
	## The characters who voted for it.
	var supporters: Array[StringName] = []
	## Votes that were ignored (not an offered choice, or not a whole number).
	var ignored: int = 0


## `votes` maps a character id to a choice index. `offered` lists the choices on offer.
static func tally(votes: Dictionary, offered: Array[int], seed_value: int) -> Result:
	var out := Result.new()
	if offered.is_empty():
		return out
	var counts: Dictionary = {}
	for voter: Variant in votes:
		var pick: Variant = votes[voter]
		if not pick is int or not offered.has(pick) or not (voter is String or voter is StringName):
			out.ignored += 1
			continue
		counts[pick] = int(counts.get(pick, 0)) + 1
	if counts.is_empty():
		out.index = offered[0]
		return out
	var best := 0
	for pick: int in counts:
		best = maxi(best, int(counts[pick]))
	var leaders: Array[int] = []
	for pick: int in offered:
		if int(counts.get(pick, 0)) == best:
			leaders.append(pick)
	out.status = Status.VOTED
	out.index = leaders[0]
	if leaders.size() > 1:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		out.index = leaders[rng.randi() % leaders.size()]
		out.status = Status.TIE_BROKEN
	var names: Array[String] = []
	for voter: Variant in votes:
		if (
			votes[voter] is int
			and votes[voter] == out.index
			and (voter is String or voter is StringName)
		):
			names.append(String(voter))
	names.sort()
	for name in names:
		out.supporters.append(StringName(name))
	return out
