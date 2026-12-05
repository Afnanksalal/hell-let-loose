extends GdUnitTestSuite
## Seeded property tests: whatever a mix of honest and hostile requests, phase changes and
## time does, the household stays consistent, a refused request changes nothing, and the same
## seed always gives the same household. A failure names the seed; replay it with
## HLL_FUZZ_SEED=<seed> (HLL_FUZZ_ITERATIONS for more).

const ROOMS: Array[StringName] = [&"nursery", &"hall", &"kitchen", &"bedroom"]
const VERBS: Array[String] = [
	"take",
	"drop",
	"eat",
	"feed_dog",
	"feed",
	"hug",
	"pet_dog",
	"nap",
	"break_vase",
	"climb",
	"assist",
	"hide",
	"unhide",
	"distract",
	"return_home",
]
const ITEMS: Array[String] = [
	"flashlight",
	"cookie_1",
	"cookie_2",
	"cookie_3",
	"bottle",
	"vase",
	"toy_1",
	"toy_2",
	"blanket_a",
	"blanket_b",
	"blanket_c",
	"nothing_here",
]
const SPOTS: Array[String] = [
	"nursery_floor",
	"nursery_shelf",
	"crib_a",
	"crib_b",
	"crib_c",
	"cookie_jar",
	"baby_stash",
	"nowhere",
]
const BABIES: Array[StringName] = [&"a", &"b", &"c"]
const STEPS: int = 220


func _items(rng: HllTestRng) -> String:
	return String(rng.pick(ITEMS))


## One random request: usually well formed, sometimes damaged.
func _payload(rng: HllTestRng, counter: int) -> Variant:
	if rng.chance(0.06):
		return HllFuzz.random_variant(rng)
	var payload: Dictionary = {"id": "q%d" % counter, "verb": String(rng.pick(VERBS))}
	if rng.chance(0.6):
		payload["item"] = _items(rng)
	if rng.chance(0.3):
		payload["spot"] = String(rng.pick(SPOTS))
	if rng.chance(0.3):
		payload["target"] = String(rng.pick(BABIES))
	if rng.chance(0.05):
		payload["id"] = "q%d" % maxi(counter - rng.int_in(0, 3), 0)
	if rng.chance(0.04):
		payload["surprise"] = HllFuzz.hostile_string(rng)
	return payload


## A request that makes sense for the baby right now, so sessions do more than get refused.
## Returns {room, payload}.
func _plausible(
	fx: HouseholdFixture, rng: HllTestRng, actor: StringName, counter: int
) -> Dictionary:
	var held := fx.engine.ledger.held_by(actor)
	var verb: String = String(rng.pick(VERBS))
	var room: StringName = &"nursery"
	var payload: Dictionary = {"id": "p%d" % counter, "verb": verb}
	match verb:
		"take":
			var item: String = String(
				rng.pick(
					[
						"cookie_1",
						"cookie_2",
						"cookie_3",
						"flashlight",
						"toy_1",
						"toy_2",
						"blanket_" + String(actor)
					]
				)
			)
			payload["item"] = item
			room = &"kitchen" if item.begins_with("cookie") else &"nursery"
		"eat", "feed_dog", "distract":
			if not held.is_empty():
				payload["item"] = String(rng.pick(held))
			room = (
				rng.pick(ROOMS)
				if verb == "distract"
				else (&"hall" if verb == "feed_dog" else &"kitchen")
			)
		"drop":
			if not held.is_empty():
				payload["item"] = String(rng.pick(held))
			payload["spot"] = String(rng.pick(["nursery_floor", "crib_" + String(actor)]))
		"feed":
			room = &"kitchen"
		"pet_dog", "break_vase":
			room = &"hall"
		"assist":
			payload["target"] = String(rng.pick(BABIES))
	return {"room": room, "payload": payload}


func _phase_step(fx: HouseholdFixture, rng: HllTestRng) -> void:
	var options: Array = HllPhaseMachine.EDGES[fx.engine.phase]
	var target: Phase.Id = rng.pick(options)
	if rng.chance(0.1):
		target = rng.int_in(0, 4) as Phase.Id
	var next_day: int = fx.engine.day + (1 if target == Phase.Id.DAY else 0)
	if rng.chance(0.05):
		next_day += rng.int_in(-2, 2)
	fx.engine.enter_phase(target, next_day, fx.clock.now_msec)


func _snapshot(fx: HouseholdFixture) -> String:
	var plain: Variant = HllSaveCodec.plain_data(
		{"state": fx.engine.to_dict(), "items": fx.engine.ledger.to_dict()}
	)
	return JSON.stringify(plain, "", true)


## Plays one seeded session and returns {digest, problems}.
func _play(seed_value: int) -> Dictionary:
	var rng := HllTestRng.new(seed_value)
	var fx := HouseholdFixture.new(seed_value, BABIES)
	var problems: Array[String] = []
	var counter := 0
	var accepted := 0
	for step in range(STEPS):
		var roll := rng.int_in(0, 99)
		if roll < 12:
			_phase_step(fx, rng)
		elif roll < 35:
			fx.clock.advance(rng.int_in(0, 4000))
			fx.engine.advance(fx.clock.now_msec)
		elif roll < 40:
			fx.engine.report_room(rng.pick(BABIES), rng.pick(ROOMS))
		elif roll < 43:
			fx.engine.report_seen(rng.pick(BABIES))
		else:
			counter += 1
			var before := _snapshot(fx)
			var distance: float = rng.pick([0.0, 10.0, 50.0, 79.0, 500.0, -1.0, NAN, INF])
			var actor: StringName = rng.pick(BABIES) if rng.chance(0.97) else &"stranger"
			var room: StringName = rng.pick(ROOMS)
			var payload: Variant = _payload(rng, counter)
			if rng.chance(0.6) and actor != &"stranger":
				var plausible := _plausible(fx, rng, actor, counter)
				room = plausible["room"]
				payload = plausible["payload"]
				distance = rng.pick([0.0, 10.0, 40.0])
			var answer := fx.engine.handle(actor, fx.clock.now_msec, room, distance, payload)
			accepted += 1 if answer.ok() else 0
			if not answer.ok() and not answer.of_type(&"phase").is_empty():
				problems.append("a refusal reported a phase change")
			# A refusal may only have moved the clock, never the household.
			if not answer.ok() and not answer.duplicate and answer.events.is_empty():
				if _snapshot(fx) != before:
					problems.append("step %d: a refused request changed the household" % step)
		for problem in fx.engine.check_invariants():
			problems.append("step %d: %s" % [step, problem])
		if fx.engine.suspicion.value < 0.0 or fx.engine.suspicion.value > 100.0:
			problems.append("step %d: suspicion left its range" % step)
	return {"digest": _snapshot(fx).hash(), "problems": problems, "fx": fx, "accepted": accepted}


func test_random_sessions_keep_the_household_consistent() -> void:
	var first := HllFuzz.env_seed(1000)
	var accepted := 0
	var sessions := HllFuzz.env_iterations(40)
	for offset in range(sessions):
		var seed_value := first + offset
		var played := _play(seed_value)
		var problems: Array[String] = played["problems"]
		accepted += int(played["accepted"])
		(
			assert_array(problems)
			. override_failure_message(
				"seed %d: %s" % [seed_value, "; ".join(problems.slice(0, 3))]
			)
			. is_empty()
		)
	# The sessions must really have done things, not only been refused.
	assert_int(accepted).is_greater(sessions * 3)


func test_the_same_seed_replays_to_the_same_household() -> void:
	var first := HllFuzz.env_seed(2000)
	for offset in range(HllFuzz.env_iterations(15)):
		var seed_value := first + offset
		(
			assert_int(_play(seed_value)["digest"])
			. override_failure_message("seed %d did not replay" % seed_value)
			. is_equal(_play(seed_value)["digest"])
		)


func test_save_and_restore_mid_session_continues_identically() -> void:
	var first := HllFuzz.env_seed(3000)
	for offset in range(HllFuzz.env_iterations(12)):
		var seed_value := first + offset
		var played := _play(seed_value)
		var fx: HouseholdFixture = played["fx"]
		var saved: Variant = HllSaveCodec.plain_data(fx.engine.to_dict())
		var items: Variant = HllSaveCodec.plain_data(fx.engine.ledger.to_dict())
		var through_json: Variant = JSON.parse_string(JSON.stringify(saved))
		var items_json: Variant = JSON.parse_string(JSON.stringify(items))
		var twin := HouseholdFixture.new(seed_value + 1, BABIES)
		var problem := twin.engine.restore(
			HllSaveCodec.revive(through_json), HllSaveCodec.revive(items_json)
		)
		(
			assert_str(problem)
			. override_failure_message("seed %d: %s" % [seed_value, problem])
			. is_empty()
		)
		twin.clock.now_msec = fx.clock.now_msec
		twin.engine.rebase_clock(fx.clock.now_msec)
		(
			assert_str(_snapshot(twin))
			. override_failure_message("seed %d differs after load" % seed_value)
			. is_equal(_snapshot(fx))
		)
		for step in range(30):
			fx.clock.advance(1000)
			twin.clock.advance(1000)
			var one := fx.engine.advance(fx.clock.now_msec)
			var two := twin.engine.advance(twin.clock.now_msec)
			(
				assert_int(two.events.size())
				. override_failure_message("seed %d step %d" % [seed_value, step])
				. is_equal(one.events.size())
			)
		assert_str(_snapshot(twin)).is_equal(_snapshot(fx))


func test_every_unattended_day_costs_a_bounded_number_of_cries() -> void:
	var first := HllFuzz.env_seed(4000)
	for offset in range(HllFuzz.env_iterations(40)):
		var seed_value := first + offset
		var fx := HouseholdFixture.new(seed_value, BABIES)
		var cries: Dictionary = {}
		for second in range(fx.tuning.day_seconds):
			for event in fx.wait(1).of_type(&"cry"):
				cries[event["actor"]] = int(cries.get(event["actor"], 0)) + 1
		for baby: StringName in cries:
			assert_int(cries[baby]).override_failure_message("seed %d" % seed_value).is_less_equal(
				fx.tuning.cries_per_day_max
			)


func test_one_care_action_per_need_prevents_every_cry_for_every_seed() -> void:
	var first := HllFuzz.env_seed(5000)
	for offset in range(HllFuzz.env_iterations(40)):
		var seed_value := first + offset
		var fx := HouseholdFixture.new(seed_value, [&"a"])
		fx.wait(15)
		var fed := fx.engine.handle(&"a", fx.clock.now_msec, &"kitchen", 10.0, fx.req("feed"))
		var napped := fx.engine.handle(&"a", fx.clock.now_msec, &"nursery", 10.0, fx.req("nap"))
		fx.wait(fx.tuning.nap_seconds)
		var took := fx.engine.handle(
			&"a", fx.clock.now_msec, &"nursery", 10.0, fx.req("take", "blanket_a")
		)
		var hugged := fx.engine.handle(&"a", fx.clock.now_msec, &"nursery", 10.0, fx.req("hug"))
		assert_bool(fed.ok() and napped.ok() and took.ok() and hugged.ok()).is_true()
		var cries := 0
		for second in range(fx.tuning.day_seconds - 15 - fx.tuning.nap_seconds):
			cries += fx.wait(1).of_type(&"cry").size()
		assert_int(cries).override_failure_message("seed %d" % seed_value).is_equal(0)


func test_every_change_in_suspicion_has_a_reason_and_a_known_cause() -> void:
	var first := HllFuzz.env_seed(6000)
	for offset in range(HllFuzz.env_iterations(25)):
		var seed_value := first + offset
		var fx: HouseholdFixture = _play(seed_value)["fx"]
		for entry in fx.engine.suspicion.log:
			(
				assert_bool(HllSuspicion.CAUSES.has(entry["cause"]))
				. override_failure_message("seed %d: %s" % [seed_value, entry["cause"]])
				. is_true()
			)
			assert_str(entry["reason"]).is_not_empty()
			assert_bool(is_finite(float(entry["delta"]))).is_true()
