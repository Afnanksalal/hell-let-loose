class_name HllWorldFront
extends RefCounted
## The game's side of the world layer (D210 to D219): the progressive world, the shared
## novelty history, the party's reputation and the ending. The game calls it at fixed points
## and the classes underneath stay what they were: HllWorld builds and remembers days,
## HllWorldHooks turns what the household and the nights did into discovery events,
## HllReputation counts deeds for the ending, HllEndingJudge and HllEndingComposer earn and
## tell it, and HllEndingHandoff starts the generation change.
##
## One HllNovelty serves the whole campaign: the one inside the game's HllVariety. The
## world's day generator (through HllNoveltyPort) and the epilogue composer (through
## HllEndingNovelty) forward to it, so a line, a day part and an epilogue beat are all
## fresh against the same history, and it is saved once, as the `variety` section.
##
## Authority (solo or the host of a co-op game): `begin`, then
## - `start_day` when a day starts: the day generator's plan drives the live day;
## - `note_verb`, `note_night`, `note_dawn`, `note_events` and `note_story` as the
##   household, the battle and the story report things;
## - `finale_ready` and `finish_generation` at the end of the final adult stage.
## `state` is the three saved sections as plain data, which the host replicates (`DOMAIN`).

const DOMAIN: StringName = &"world"
## The suspicion a day plan adds or takes away is its pressure times this, at most
## MAX_SHIFT either way. Pressure is `parent_alert` plus half of `noise` and half of `mess`.
const SUSPICION_PER_PRESSURE: float = 6.0
const MAX_SHIFT: float = 10.0
## A baby's rest at the start of the day moves by `baby_energy` times this (0..1 scale).
const REST_PER_ENERGY: float = 0.1
const PLAN_CAUSE: StringName = &"day_plan"
const PARENTS: Array[String] = ["Mom", "Dad"]
const DOG: String = "Waffles"
## Quality counters the ending reads as facts.
const Q_BOSSES: StringName = &"ending_bosses"
const Q_SECRETS: StringName = &"ending_secrets"
const Q_PEAK: StringName = &"ending_suspicion_peak"
## Days a character lives as an adult before the finale starts (the end of the final stage).
const ADULT_DAYS: int = 10
const FINALE_FLAG: StringName = &"finale_complete"
const MAX_FACT: int = 100000

var registry: HllRegistry
var catalogue: HllEndingCatalogue
var world: HllWorld
var hooks: HllWorldHooks
var reputation: HllReputation
var variety: HllVariety
var ending_novelty: HllEndingNovelty
## Secrets, neighbours, marks, body states, spared bosses, cheers and heirlooms (D233).
var deeds: HllWorldDeeds
## The neighbour who visits the house today, shown in the household (D243).
var visitor: HllVisitor = HllVisitor.new()
## What the neighbour does and says (D243).
var visits: HllVisitDesk
## The plan the live day follows, or empty before the first day.
var plan: Dictionary = {}
## The epilogue lines of the ending that was told, for the card.
var epilogue_title: String = ""
var epilogue_lines: Array[String] = []

var _applied_day: int = -1
var _journal_seen: int = 0
var _bound: Array[HllPhaseMachine] = []


## Starts the world layer on top of the game's `variety`. `saved` is the three sections of
## a loaded save ({variety, world, reputation}, plain data) or empty for a new game.
func begin(
	campaign: CampaignState,
	p_variety: HllVariety,
	saved: Dictionary = {},
	p_registry: HllRegistry = null
) -> void:
	registry = p_registry if p_registry != null else HllContent.shared()
	catalogue = HllEndingCatalogue.from_registry(registry)
	variety = p_variety
	if saved.has("variety"):
		variety.load_dict(saved["variety"])
	var section: Variant = saved.get("world")
	world = _world_from(section, campaign)
	reputation = HllReputation.from_dict(saved.get("reputation", {}), catalogue)
	if hooks == null:
		hooks = HllWorldHooks.new(world)
	hooks.world = world
	hooks.announcements.clear()
	plan = {}
	visitor.leave()
	_applied_day = -1
	_journal_seen = campaign.journal.size()
	epilogue_title = ""
	epilogue_lines = []
	deeds = HllWorldDeeds.new(world, reputation, variety.novelty, campaign.rng_seed)
	visits = HllVisitDesk.new(visitor, deeds, variety)
	if section is Dictionary and (section as Dictionary).has("visitor"):
		visits.resumed = (section as Dictionary)["visitor"]
	share_novelty()


## One novelty history for everything: the world and the endings forward to the variety's.
func share_novelty() -> void:
	world.novelty.backend = variety.novelty
	ending_novelty = HllEndingNovelty.bridge(variety.novelty)
	if deeds != null:
		deeds.novelty = variety.novelty


## Binds the hooks to a phase machine, once. A new day then starts in the world whenever the
## machine enters DAY.
func bind(machine: HllPhaseMachine) -> void:
	if _bound.has(machine):
		return
	_bound.append(machine)
	hooks.bind_phase_machine(machine)


# --- the day ------------------------------------------------------------------------


## A day starts on the authority. The world makes (or, asked twice, repeats) the day's plan
## and the plan drives the live day:
##   - the parent's watchfulness: suspicion moves by the plan's pressure (cause `day_plan`);
##   - the babies' rest: each baby starts the day with a little more or less (`baby_energy`);
##   - the story: the weather, visitors and the incident become campaign qualities that the
##     world storylets (`world_*`) tell, and the plan joins the journal;
##   - the card: `title` and `lines` for the day banner and the morning card.
## Returns "" or why there is no plan. A day that was already applied changes nothing.
func start_day(campaign: CampaignState, engine: HllHouseholdEngine) -> String:
	var day := campaign.day_index
	variety.novelty.set_day(day)
	share_novelty()
	var made := world.begin_day(day)
	if not made.ok():
		return made.error
	plan = made.plan
	if _applied_day == day:
		return ""
	_applied_day = day
	_tell(campaign)
	visits.invite(campaign, plan)
	if engine != null:
		_drive_household(engine, day)
	return ""


## The plan's short title for the day banner.
func title() -> String:
	return world.generator.title(plan) if not plan.is_empty() else ""


## The plan as lines of text.
func lines() -> Array[String]:
	return world.generator.describe(plan) if not plan.is_empty() else ([] as Array[String])


## The pressure a plan puts on the parent's watchfulness, in suspicion points.
static func suspicion_shift(effects: Dictionary) -> float:
	var pressure := (
		float(effects.get("parent_alert", 0.0))
		+ 0.5 * float(effects.get("noise", 0.0))
		+ 0.5 * float(effects.get("mess", 0.0))
	)
	return clampf(pressure * SUSPICION_PER_PRESSURE, -MAX_SHIFT, MAX_SHIFT)


func _drive_household(engine: HllHouseholdEngine, day: int) -> void:
	var effects: Dictionary = plan.get("effects", {})
	engine.suspicion.add_amount(PLAN_CAUSE, suspicion_shift(effects), day, Phase.Id.DAY)
	var energy := float(effects.get("baby_energy", 0.0)) * REST_PER_ENERGY
	for baby in engine.babies():
		var needs := engine.needs_of(baby)
		var rest := HllHouseholdTuning.NEED_REST
		needs.levels[rest] = HllHouseholdTuning.quantize(
			clampf(needs.level(rest) + energy, 0.0, 1.0)
		)


## The plan's story: qualities for the world storylets and one journal entry.
func _tell(campaign: CampaignState) -> void:
	var generator := world.generator
	var weather := String(plan["weather"])
	var visitors: Array = plan["visitors"]
	var incident: Dictionary = plan["incident"]
	campaign.set_q(&"plan_weather", 1)
	campaign.set_q(&"plan_weather_line", generator.describe({"weather": weather})[0])
	campaign.set_q(&"plan_has_visitor", 0 if visitors.is_empty() else 1)
	campaign.set_q(
		&"plan_visitor_line",
		" ".join(generator.describe({"visitors": visitors, "neighbour": plan["neighbour"]}))
	)
	campaign.set_q(&"plan_incident", 0 if incident.is_empty() else 1)
	campaign.set_q(
		&"plan_incident_line",
		generator.describe({"incident": incident})[0] if not incident.is_empty() else ""
	)
	campaign.log_event(&"world_day", &"plan", {"title": title(), "key": int(plan["key"])})


# --- reports from the game ----------------------------------------------------------


## A household request the host accepted in `room`: a discovery event, a reputation deed, and
## what the neighbours and the house remember of it (HllWorldDeeds). Returns the discoveries
## it caused.
func note_verb(
	verb: StringName,
	kind: StringName,
	actor: StringName,
	campaign: CampaignState,
	room: StringName = &""
) -> Array[Dictionary]:
	var found := hooks.on_verb(verb, kind)
	var doer: Array[StringName] = [actor]
	deeds.secrets(found, doer, campaign.day_index)
	deeds.on_verb(verb, actor, room, campaign.day_index)
	var triggers: Array[StringName] = []
	if kind != &"":
		triggers.append(StringName("household.%s.%s" % [verb, kind]))
	triggers.append(StringName("household.%s" % verb))
	reputation.observe_any(triggers, actor, campaign.day_index)
	return found


## A night ended: `outcome` is &"won", &"lost" or &"abandoned"; `result` is the battle's
## result (HllBattleEngine.result, empty when nobody fought), `events` its event log.
func note_night(
	outcome: StringName,
	actors: Array[StringName],
	campaign: CampaignState,
	events: Array[Dictionary] = []
) -> Array[Dictionary]:
	var found := hooks.on_night_outcome(outcome)
	var day := campaign.day_index
	deeds.secrets(found, actors, day)
	for actor in actors:
		if outcome == &"won" or outcome == &"lost":
			reputation.observe(StringName("battle.night.%s" % outcome), actor, day)
	if outcome == &"won":
		campaign.set_q(Q_BOSSES, mini(int(campaign.get_q(Q_BOSSES, 0)) + 1, MAX_FACT))
		for actor in actors:
			reputation.observe(&"battle.boss.defeated", actor, day)
		deeds.on_night_won(campaign, actors)
	for event in events:
		var type := StringName(event.get("type", ""))
		var who := StringName(event.get("actor", ""))
		if type == &"combo":
			for actor: StringName in [who, StringName(event.get("target", ""))]:
				reputation.observe(&"battle.combo.landed", actor, day)
		elif type == &"revived":
			reputation.observe(&"battle.downed.rescue", who, day)
	return found


## The night's battle ended: `night` is "won", "lost" or "none" (nobody fought), `fought`
## the battle engine or null.
func note_battle_end(
	night: String, fought: HllBattleEngine, actors: Array[StringName], campaign: CampaignState
) -> Array[Dictionary]:
	var outcome: StringName = &"abandoned" if night == "none" else StringName(night)
	var log: Array[Dictionary] = fought.event_log if fought != null else []
	return note_night(outcome, actors, campaign, log)


## The morning, after the dawn: the dawn's results, the day's story choices, and the lines
## the morning card shows about the world.
func morning(
	campaign: CampaignState, engine: HllHouseholdEngine, actors: Array[StringName]
) -> Array[String]:
	note_dawn(campaign, engine)
	note_story(campaign, actors)
	return notes()


## A battle move the engine accepted.
func note_move(move: StringName, actor: StringName, campaign: CampaignState) -> void:
	reputation.observe(StringName("battle.move.%s" % move), actor, campaign.day_index)


## The dawn's results from the household: each baby that came home unseen is "clean", one
## that was found or came back late is "detected". Also keeps the day's suspicion peak.
func note_dawn(campaign: CampaignState, engine: HllHouseholdEngine) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for entry in engine.escape.dawn_results:
		var actor := StringName(entry["actor"])
		var result := StringName(entry["result"])
		if result == &"clean":
			var opened := hooks.on_night_outcome(&"clean")
			var who: Array[StringName] = [actor]
			deeds.secrets(opened, who, campaign.day_index)
			found.append_array(opened)
			reputation.observe(&"household.dawn.clean", actor, campaign.day_index)
		elif result == &"detected" or result == &"late":
			reputation.observe(&"household.dawn.detected", actor, campaign.day_index)
	var peak := int(ceilf(engine.suspicion.value))
	campaign.set_q(Q_PEAK, maxi(int(campaign.get_q(Q_PEAK, 0)), peak))
	return found


## The day's story choices since the last call, as reputation deeds for every actor.
## Journal entries of other kinds are skipped.
func note_story(campaign: CampaignState, actors: Array[StringName]) -> int:
	var taken := 0
	while _journal_seen < campaign.journal.size():
		var entry := campaign.journal[_journal_seen]
		_journal_seen += 1
		if entry.get("kind") != HllStorySelector.JOURNAL_CHOICE:
			continue
		var data: Variant = entry.get("data", {})
		var index := int((data as Dictionary).get("index", 0)) if data is Dictionary else 0
		var trigger := StringName("story.%s.%d" % [entry.get("id", ""), index])
		for actor in actors:
			if reputation.observe(trigger, actor, campaign.day_index).ok():
				taken += 1
	return taken


## What the world announced since the last call (the discoveries).
func take_announcements() -> Array[Dictionary]:
	return hooks.take_announcements()


## The morning card's lines about the world: what was discovered.
func notes() -> Array[String]:
	var out: Array[String] = []
	for found in take_announcements():
		out.append(String(found["message"]))
	return out


# --- saving -------------------------------------------------------------------------


## The three sections as plain data, as a save, a checkpoint and the replicated copy hold
## them. A world layer that has not begun gives the defaults.
func state() -> Dictionary:
	if world == null:
		return HllWorldSections.defaults()
	var world_data: Dictionary = HllSaveCodec.plain_data(world.to_dict())
	if not String(visitor.id).is_empty():
		world_data["visitor"] = HllSaveCodec.plain_data(visitor.to_dict())
	elif visits != null and not visits.resumed.is_empty():
		# A loaded visitor the day has not brought in yet stays in the save.
		world_data["visitor"] = HllSaveCodec.plain_data(visits.resumed)
	return {
		"variety": HllSaveCodec.plain_data(variety.to_dict()),
		"world": world_data,
		"reputation": HllSaveCodec.plain_data(reputation.to_dict()),
	}


## Declares the replicated domain on this peer (see HllCheckpoint.declare_world).
static func declare(net: HllNet, provider: Callable = Callable()) -> String:
	return HllCheckpoint.declare_world(net, provider)


# --- the ending ---------------------------------------------------------------------


## True when the final adult stage is over for some character of `actors`: they reached the
## last aging stage at least ADULT_DAYS days ago. The ending then starts at dawn.
func finale_ready(
	campaign: CampaignState, legacy: HllLegacy, final_index: int, actors: Array[StringName]
) -> bool:
	if not reputation.final.is_empty():
		return false
	for actor in actors:
		if (
			legacy.stage_of(actor) >= final_index
			and campaign.day_index - legacy.since_day_of(actor) >= ADULT_DAYS
		):
			return true
	return false


## The facts the judge reads, from the campaign and the world.
func facts(campaign: CampaignState, babies: int) -> Dictionary:
	return {
		&"bosses_defeated": mini(int(campaign.get_q(Q_BOSSES, 0)), MAX_FACT),
		&"secrets_found": mini(_times(&"household.secret.found"), MAX_FACT),
		&"days_played": mini(campaign.day_index + 1, MAX_FACT),
		&"neighbours_met": mini(world.memory.neighbours.size(), MAX_FACT),
		&"suspicion_peak": mini(int(campaign.get_q(Q_PEAK, 0)), MAX_FACT),
		&"babies": clampi(babies, 1, HllEndingCast.MAX_BABIES),
	}


## Who the epilogue is about. `party` holds {id, name}; `fights` is the battle record
## (the `bosses` section), whose won fights name the bosses the party beat or spared (D240).
func cast(party: Array, generation: int, fights: HllBossMemory = null) -> HllEndingCast:
	var babies: Array[Dictionary] = []
	for member: Variant in party:
		if babies.size() >= HllEndingCast.MAX_BABIES:
			break
		var id := StringName(String((member as Dictionary).get("id", "")))
		var name := String((member as Dictionary).get("name", ""))
		if not HllEndingCast.name_problem(name).is_empty():
			name = HllLoopRules.pretty(id)
		babies.append({"id": id, "name": name})
	var neighbours: Array[String] = []
	for id in world.memory.active_ids():
		if neighbours.size() >= HllEndingCast.MAX_NEIGHBOURS:
			break
		var neighbour_name := String(world.memory.neighbour(id).get("name", ""))
		if HllEndingCast.name_problem(neighbour_name).is_empty():
			neighbours.append(neighbour_name)
	var bosses := HllEndingBosses.of(fights, registry)
	return HllEndingCast.make(babies, PARENTS.duplicate(), DOG, neighbours, bosses, generation)


## Earns the ending, tells it and starts the generation change through
## `HllEndingTransition.bridge(HllGenerationTransition)`. `payload` is the finished game's
## save (see HllGame._payload). On success the epilogue is in `epilogue_title` and
## `epilogue_lines`, and `result.payload` is the next generation's save.
func finish_generation(
	path: String,
	payload: Dictionary,
	party: Array,
	campaign: CampaignState,
	generation: int,
	transition: HllEndingTransition = null
) -> HllEndingHandoff.Result:
	var failed := HllEndingHandoff.Result.new()
	var babies := party.size()
	var fights := HllBossMemory.from_dict_or_default(payload.get(String(HllBattleSections.BOSSES)))
	var verdict := HllEndingJudge.judge_party(catalogue, reputation, facts(campaign, babies))
	if not verdict.ok():
		failed.message = verdict.problem
		return failed
	var seed_value := hash("%d/%d/ending" % [campaign.rng_seed, generation])
	var told := HllEndingComposer.compose(
		catalogue,
		verdict,
		reputation,
		cast(party, generation, fights),
		facts(campaign, babies),
		seed_value,
		ending_novelty
	)
	if not told.ok():
		failed.message = told.problem
		return failed
	var bridge := (
		transition
		if transition != null
		else HllEndingTransition.bridge(HllGenerationTransition.new())
	)
	# The house keeps an heirloom of this generation; a refused handoff takes it back.
	var heirloom := deeds.hand_down(generation, campaign.day_index)
	# The sections are written as they are now, with the novelty the epilogue just marked.
	var sent := payload.duplicate(true)
	sent["variety"] = HllSaveCodec.plain_data(variety.to_dict())
	sent["world"] = HllSaveCodec.plain_data(world.to_dict())
	var done := HllEndingHandoff.finish(path, sent, reputation, verdict, told, generation, bridge)
	if not done.ok() and heirloom != &"":
		world.memory.house.heirlooms.pop_back()
	if done.ok():
		epilogue_title = told.title
		epilogue_lines = told.plain_lines()
	return done


func _world_from(section: Variant, campaign: CampaignState) -> HllWorld:
	var fresh := (
		not section is Dictionary
		or (
			int((section as Dictionary).get("seed", 0)) == 0
			and int((section as Dictionary).get("day", 0)) == 0
		)
	)
	if fresh:
		return HllWorld.new(registry, campaign.rng_seed & HllWorld.SEED_MASK)
	return HllWorld.from_dict(registry, section)


## How many times the party did the deed that `trigger` reports.
func _times(trigger: StringName) -> int:
	var action: StringName = catalogue.by_trigger.get(trigger, &"")
	var total := 0
	for actor in reputation.actors():
		total += int(reputation.actors_data[actor]["done"].get(action, 0))
	return total
