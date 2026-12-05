extends GdUnitTestSuite
## Seeded property test: whatever order, repeats and failures a run of rewards goes through,
## no reward id pays twice and nothing is lost except by a bought upgrade.

const SEED := 4242
const MISSIONS: Array[StringName] = [&"night_battle", &"story_episode"]


func _outcomes_of(mission: StringName) -> Array[StringName]:
	return [&"won", &"lost", &"abandoned"] if mission == &"night_battle" else [&"done"]


func test_no_reward_pays_twice_and_nothing_is_lost_except_by_buying() -> void:
	var data := HllProgressData.load_default()
	for round_index in HllFuzz.env_iterations(40):
		var rng := HllTestRng.new(HllFuzz.env_seed(SEED) + round_index)
		var progress := HllCampaignProgress.new(data)
		var personal := HllPersonalProgress.new(data)
		var first_outcome: Dictionary = {}
		var expected: Dictionary = {&"toy_parts": 0, &"nightmare_essence": 0}
		var expected_stickers := 0
		var spent: Dictionary = {&"toy_parts": 0, &"nightmare_essence": 0}
		var bought: Array[StringName] = []
		var sent: Array[Dictionary] = []
		for step in rng.int_in(20, 120):
			var action := rng.int_in(0, 9)
			if action < 6:
				var mission: StringName = rng.pick(MISSIONS)
				var outcome: StringName = rng.pick(_outcomes_of(mission))
				var id := HllProgressData.make_reward_id(
					1, rng.int_in(1, 12), mission, rng.int_in(1, 3)
				)
				var before := progress.to_dict()
				var result := progress.award(id, mission, outcome, [&"ana"] as Array[StringName])
				if first_outcome.has(id):
					assert_int(result.status).is_equal(HllProgressResult.Status.DUPLICATE)
					assert_dict(progress.to_dict()).is_equal(before)
				else:
					assert_bool(result.ok()).is_true()
					first_outcome[id] = [mission, outcome]
					var grants := data.grants_for(mission, outcome)
					for resource: StringName in grants:
						if expected.has(resource):
							expected[resource] = mini(
								int(expected[resource]) + int(grants[resource]),
								data.cap_of(resource)
							)
						else:
							expected_stickers += int(grants[resource])
					sent.append_array(result.notices)
			elif action < 8:
				var upgrade_id: StringName = rng.pick(data.upgrade_ids())
				var cost := data.upgrade(upgrade_id)["cost"] as Dictionary
				var result := progress.buy_upgrade(upgrade_id)
				if result.ok():
					bought.append(upgrade_id)
					for resource: StringName in cost:
						spent[resource] = int(spent[resource]) + int(cost[resource])
						expected[resource] = int(expected[resource]) - int(cost[resource])
			elif not sent.is_empty():
				var notice: Dictionary = rng.pick(sent)
				personal.apply_notice(notice.duplicate(true))
			for resource: StringName in expected:
				assert_int(progress.balance(resource)).is_equal(int(expected[resource]))
				assert_int(progress.balance(resource)).is_greater_equal(0)
			assert_int(progress.claimed.size()).is_equal(first_outcome.size())
		for notice in sent:
			personal.apply_notice(notice.duplicate(true))
			personal.apply_notice(notice.duplicate(true))
		assert_int(personal.balance(&"stickers")).is_equal(mini(expected_stickers, 99))
		assert_array(progress.upgrades).is_equal(bought)
		assert_int(progress.upgrades.size()).is_equal(_distinct_count(bought))


func _distinct_count(items: Array[StringName]) -> int:
	var seen: Dictionary = {}
	for item in items:
		seen[item] = true
	return seen.size()
