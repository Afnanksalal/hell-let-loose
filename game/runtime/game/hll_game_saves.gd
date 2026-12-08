class_name HllGameSaves
extends RefCounted
## How the running game writes its campaign: the payload with every section (the memories,
## the items, the household, the story, the growth, the life, world and battle sections) and
## the solo and co-op save files. HllGame calls it; the steps live here so the game file stays
## small.


## The campaign `state` with everything that is saved with it.
static func payload(game: HllGame, state: CampaignState) -> Dictionary:
	return build(
		state,
		game.memory,
		game.habits,
		game.items,
		game.home.host.engine,
		game.story.journal(),
		game.growth,
		game.world_front,
		game.fights
	)


## The payload of a campaign from its layers. The running game and the headless campaign driver
## (tests/support) both save through it, so they write the same sections.
static func build(
	state: CampaignState,
	memory: HllMemory,
	habits: HllMemory,
	items: HllItemLedger,
	household: HllHouseholdEngine,
	journal: HllStoryJournal,
	growth: HllGrowthFront,
	world_front: HllWorldFront,
	fights: HllBattleFront
) -> Dictionary:
	var sections := growth.save_sections()
	sections.merge(world_front.state(), true)
	return fights.put_in(
		HllSave.payload_of(
			state, memory, habits, items, household, journal, null, null, null, sections
		)
	)


## A solo save that fails (a save from a newer version is never replaced) is reported and
## the game carries on.
static func solo(game: HllGame) -> Error:
	var err := HllSave.write_payload(payload(game, game.campaign), HllSave.PATH)
	if err != OK:
		push_warning("HllGame: solo save failed: %s" % error_string(err))
	return err


## The host keeps the co-op campaign. The day counter only rises when the next DAY starts,
## so the file is written from a copy that already points at that day.
static func coop(game: HllGame) -> Error:
	var copy := CampaignState.from_dict(game.campaign.to_dict())
	copy.day_index = game.campaign.day_index + 1
	var err := HllSave.write_payload(payload(game, copy), game.coop_save_path)
	if err != OK:
		push_warning("HllGame: co-op save failed: %s" % error_string(err))
	return err
