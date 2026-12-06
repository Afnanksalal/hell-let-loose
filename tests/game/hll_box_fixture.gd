class_name HllBoxFixture
extends RefCounted
## Test support: a solo life desk by day whose social section holds the keepsakes of
## HllSocialSamples.rich_world, a few story tokens and a mentor, so the memory box has rows.

const MENTOR: StringName = &"gran"
const TOKENS: int = 2

var growth: HllGrowthFront
var desk: HllLifeDesk
var actors: Array[StringName] = [&"ana", &"bo"]


static func make(progress_path: String, player_path: String) -> HllBoxFixture:
	var out := HllBoxFixture.new()
	out.growth = HllGrowthFront.new()
	out.growth.personal_path = progress_path
	out.growth.player_path = player_path
	var state := CampaignState.new()
	state.rng_seed = 7
	var memory := HllMemory.new()
	out.growth.begin(state, memory, HllMemory.new(HllLoopRules.habit_config()), out.actors)
	var data := HllSocialData.load_default()
	var rich := HllSocialSamples.rich_world()
	var life := out.growth.life
	life.social = HllSocialState.from_dict(
		HllSaveCodec.revive(HllSaveCodec.plain_data(rich.social.to_dict())),
		data,
		life.unlocks,
		life.novelty
	)
	life.social_host = HllSocialHost.new(life.social)
	life.social.tokens.balance = TOKENS
	life.social.mentors.adopt(MENTOR, 1, 80, 0, state.rng_seed, &"sneaky_aunt")
	var fixture_actors := out.actors
	var seat := func() -> HllGrowthSeat:
		var here := HllGrowthSeat.new()
		here.actors = fixture_actors
		here.me = &"ana"
		here.phase = Phase.Id.DAY
		return here
	out.desk = HllLifeDesk.new(out.growth, Net, seat)
	return out
