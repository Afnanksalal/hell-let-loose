extends GdUnitTestSuite
## What the party really did reaches the world's memory and the reputation deeds that had no
## source before (D233): secrets, neighbours' waves and pranks, house marks, body states, spared
## bosses, cheers and heirlooms.

const BABY: StringName = &"ana"
const SEED: int = 4242

var campaign: CampaignState
var front: HllWorldFront


func before_test() -> void:
	campaign = CampaignState.new()
	campaign.rng_seed = SEED
	front = HllWorldFront.new()
	front.begin(campaign, HllVariety.new())
	assert_str(front.start_day(campaign, null)).is_empty()


func _done(action: StringName, actor: StringName = BABY) -> int:
	if not front.reputation.actors_data.has(actor):
		return 0
	return int(front.reputation.actors_data[actor]["done"].get(action, 0))


## Moves to the first day from `from` on whose plan a known neighbour visits. Returns its id.
func _day_with_visitor(from: int = 0) -> StringName:
	for day in range(from, from + 40):
		campaign.day_index = day
		assert_str(front.start_day(campaign, null)).is_empty()
		var visitor := front.deeds._visiting()
		if visitor != &"":
			return visitor
	return &""


func test_a_discovery_is_a_secret_found_once_per_baby() -> void:
	var found: Array[Dictionary] = [{"id": &"room_attic"}, {"id": &"area_park"}]
	var babies: Array[StringName] = [BABY, &"bo"]
	assert_int(front.deeds.secrets(found, babies, 0)).is_equal(4)
	assert_int(front.deeds.secrets(found, babies, 0)).is_equal(0)
	assert_int(_done(&"secret_found")).is_equal(2)
	assert_int(int(front.facts(campaign, 2)[&"secrets_found"])).is_equal(4)


func test_a_friendly_verb_on_a_visiting_day_is_a_wave_and_a_fond_memory() -> void:
	var neighbour := _day_with_visitor()
	assert_str(String(neighbour)).is_not_empty()
	front.note_verb(&"hug", &"", BABY, campaign, &"nursery")
	assert_int(_done(&"neighbour_waved")).is_equal(1)
	var memory := front.world.memory.strongest_memory(neighbour)
	assert_bool(memory.is_empty()).is_false()
	assert_int(int(memory["weight"])).is_greater(0)
	# The second friendly verb of the day is not another wave.
	front.note_verb(&"pet_dog", &"", BABY, campaign, &"hall")
	assert_int(_done(&"neighbour_waved")).is_equal(1)


func test_a_mischievous_verb_on_a_visiting_day_is_a_prank_and_a_grudge() -> void:
	var neighbour := _day_with_visitor()
	front.note_verb(&"distract", &"", BABY, campaign, &"hall")
	assert_int(_done(&"neighbour_pranked")).is_equal(1)
	var memory := front.world.memory.strongest_memory(neighbour)
	assert_int(int(memory["weight"])).is_less(0)


func test_a_day_without_a_visitor_makes_no_neighbour_deed() -> void:
	front.world.plan = {}
	front.note_verb(&"hug", &"", BABY, campaign, &"nursery")
	assert_int(_done(&"neighbour_waved")).is_equal(0)


func test_mischief_in_a_room_leaves_one_mark_a_day_of_that_room() -> void:
	front.note_verb(&"drop", &"toy", BABY, campaign, &"kitchen")
	front.note_verb(&"break_vase", &"", BABY, campaign, &"kitchen")
	var marks := front.world.memory.house.marks
	assert_int(marks.size()).is_equal(1)
	assert_str(String(marks[0]["room"])).is_equal("kitchen")
	campaign.day_index = 1
	front.world.day = 1
	front.note_verb(&"climb", &"", BABY, campaign, &"nursery")
	assert_int(marks.size()).is_equal(2)
	assert_str(String(marks[1]["room"])).is_equal("nursery")
	# A friendly verb leaves no mark.
	campaign.day_index = 2
	front.world.day = 2
	front.note_verb(&"hug", &"", BABY, campaign, &"hall")
	assert_int(marks.size()).is_equal(2)


func test_a_room_with_no_marks_of_its_own_is_left_alone() -> void:
	front.note_verb(&"drop", &"toy", BABY, campaign, &"closet")
	assert_int(front.world.memory.house.marks.size()).is_equal(0)


func test_a_body_state_gained_at_sunset_is_a_deed() -> void:
	var events: Array[Dictionary] = [
		{"type": &"effect_gained", "actor": BABY, "state": &"diarrhea"},
		{"type": &"effect_used", "actor": BABY, "state": &"diarrhea"},
		{"type": &"effect_gained", "actor": BABY, "state": &"no_such_state"},
	]
	assert_int(front.deeds.on_household(events, campaign.day_index)).is_equal(1)
	assert_int(_done(&"diaper_bombard")).is_equal(1)
	# The same report again counts once.
	assert_int(front.deeds.on_household(events, campaign.day_index)).is_equal(0)


func test_a_night_won_after_asking_nicely_spares_the_boss() -> void:
	var babies: Array[StringName] = [BABY]
	front.note_night(&"won", babies, campaign)
	assert_int(_done(&"boss_befriended")).is_equal(0)
	campaign.log_event(HllStorySelector.JOURNAL_CHOICE, &"night_open_sock_monster", {"index": 1})
	assert_bool(HllWorldDeeds.asked_nicely(campaign)).is_true()
	front.note_night(&"won", babies, campaign)
	assert_int(_done(&"boss_befriended")).is_equal(1)
	assert_int(_done(&"boss_defeated")).is_greater(0)
	front.note_night(&"lost", babies, campaign)
	assert_int(_done(&"boss_befriended")).is_equal(1)


func test_another_choice_or_another_day_does_not_spare() -> void:
	campaign.log_event(HllStorySelector.JOURNAL_CHOICE, &"night_open_sock_monster", {"index": 0})
	assert_bool(HllWorldDeeds.asked_nicely(campaign)).is_false()
	campaign.log_event(HllStorySelector.JOURNAL_CHOICE, &"night_open_sock_monster", {"index": 1})
	campaign.day_index = 1
	assert_bool(HllWorldDeeds.asked_nicely(campaign)).is_false()


func test_a_helpers_cheer_is_the_fighters_deed() -> void:
	var babies: Array[StringName] = [BABY, &"bo"]
	var hook := front.deeds.cheer_hook(campaign, babies)
	hook.call(0.04)
	assert_int(_done(&"cheer_given")).is_equal(1)
	assert_int(_done(&"cheer_given", &"bo")).is_equal(1)
	var heard: Array[float] = []
	var net := HllNet.new()
	var scorer := HllCheerNote.scorer(net, func(bonus: float) -> void: heard.append(bonus))
	var lifted: float = scorer.call(0.5, {7: 1.0})
	assert_float(lifted).is_greater(0.5)
	assert_int(heard.size()).is_equal(1)
	scorer.call(0.5, {})
	assert_int(heard.size()).is_equal(1)
	net.free()


func test_each_generation_hands_down_a_new_heirloom_until_none_is_left() -> void:
	var handed: Dictionary = {}
	var total := front.world.generator.parts_in(&"heirloom").size()
	for generation in range(1, total + 1):
		var id := front.deeds.hand_down(generation, generation)
		assert_str(String(id)).is_not_empty()
		assert_bool(handed.has(id)).is_false()
		handed[id] = true
	assert_str(String(front.deeds.hand_down(total + 1, total + 1))).is_empty()
	assert_int(front.world.memory.house.heirlooms.size()).is_equal(total)


func test_the_same_campaign_remembers_the_same() -> void:
	var other := HllWorldFront.new()
	var twin := CampaignState.new()
	twin.rng_seed = SEED
	other.begin(twin, HllVariety.new())
	assert_str(other.start_day(twin, null)).is_empty()
	for verb: StringName in [&"drop", &"hug", &"distract", &"climb"]:
		front.note_verb(verb, &"", BABY, campaign, &"hall")
		other.note_verb(verb, &"", BABY, twin, &"hall")
	assert_dict(HllSaveCodec.plain_data(front.world.to_dict())).is_equal(
		HllSaveCodec.plain_data(other.world.to_dict())
	)
	assert_str(String(front.deeds.hand_down(1, 0))).is_equal(String(other.deeds.hand_down(1, 0)))
