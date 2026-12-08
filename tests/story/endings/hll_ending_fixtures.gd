class_name HllEndingFixtures
extends RefCounted
## Builders for the ending tests: a cast, a reputation played from actions, and a random
## campaign driven by a seeded generator.

const BABY_NAMES: Array[String] = [
	"Pip", "Nova", "Bo", "Tilly", "Moss", "Juno", "Rex", "Wren", "Ziggy", "Lumi", "Otto", "Fern"
]
const PARENT_NAMES: Array[String] = ["Mom", "Dad", "Mama Jo", "Papa Lee", "Auntie Ro"]
const DOG_NAMES: Array[String] = ["Biscuit", "Pickle", "Waffles", "Noodle", "Captain Fluff"]
const NEIGHBOUR_NAMES: Array[String] = ["Mr. Hedges", "Old Mrs. Plum", "Kevin from Number 9"]
const BOSS_NAMES: Array[String] = ["the Sock Monster", "the Haunted Mobile", "the Vacuum King"]


static func cast(babies: int = 2, bosses: int = 1) -> HllEndingCast:
	var baby_list: Array[Dictionary] = []
	for i in babies:
		baby_list.append({"id": StringName("baby_%d" % i), "name": BABY_NAMES[i]})
	var boss_list: Array[Dictionary] = []
	for i in bosses:
		boss_list.append({"id": StringName("boss_%d" % i), "name": BOSS_NAMES[i % 3]})
	var parents: Array[String] = ["Mom", "Dad"]
	var neighbours: Array[String] = ["Mr. Hedges"]
	return HllEndingCast.make(baby_list, parents, "Biscuit", neighbours, boss_list, 1)


## Plays `action` for `actor` `times` times, one per day from `start_day`.
static func play(
	reputation: HllReputation, action: StringName, actor: StringName, times: int, start_day: int
) -> int:
	var day := start_day
	for i in times:
		var result := reputation.record(action, actor, day)
		if not result.ok():
			return day
		day += 1
	return day


## A campaign of `days` days where every baby of `cast` does random actions, from `rng`.
static func random_campaign(
	rng: HllTestRng, catalogue: HllEndingCatalogue, cast: HllEndingCast, days: int
) -> HllReputation:
	var reputation := HllReputation.new(catalogue)
	var actions := catalogue.action_ids()
	var favourite: Dictionary = {}
	for id in cast.baby_ids():
		favourite[id] = rng.pick(actions)
	for day in days:
		for id in cast.baby_ids():
			for i in rng.int_in(0, 6):
				var pick: StringName = favourite[id] if rng.chance(0.5) else rng.pick(actions)
				reputation.record(pick, id, day)
	return reputation


## A random cast with 1..6 babies, distinct names and 0..3 bosses.
static func random_cast(rng: HllTestRng, generation: int = 1) -> HllEndingCast:
	var names: Array = rng.shuffled(BABY_NAMES)
	var baby_list: Array[Dictionary] = []
	for i in rng.int_in(1, 6):
		baby_list.append({"id": StringName("baby_%d" % i), "name": names[i]})
	var boss_list: Array[Dictionary] = []
	for i in rng.int_in(0, 3):
		boss_list.append({"id": StringName("boss_%d" % i), "name": BOSS_NAMES[i]})
	var parents: Array[String] = []
	for name: String in rng.shuffled(PARENT_NAMES).slice(0, rng.int_in(1, 2)):
		parents.append(name)
	var neighbours: Array[String] = []
	for name: String in rng.shuffled(NEIGHBOUR_NAMES).slice(0, rng.int_in(0, 3)):
		neighbours.append(name)
	return HllEndingCast.make(
		baby_list, parents, String(rng.pick(DOG_NAMES)), neighbours, boss_list, generation
	)


static func facts(cast: HllEndingCast, days: int) -> Dictionary:
	return {
		"bosses_defeated": cast.bosses.size(),
		"days_played": days,
		"babies": cast.babies.size(),
	}
