class_name HllGameEnding
extends RefCounted
## The end of a generation inside the running game (D211): the host earns the ending, every
## peer shows the epilogue, and the next generation starts from the save the handoff wrote.
## HllGame keeps the entry points (`finish_generation` and the epilogue event); the steps
## live here so the game file stays small.

const EPILOGUE_KIND: StringName = &"epilogue"


## Authority: ends this generation with the ending the party earned, at dawn of the day the
## final adult stage ends (HllWorldFront.finale_ready). A refused handoff changes nothing.
static func finish(game: HllGame) -> HllEndingHandoff.Result:
	if not game.is_authority() or not game.in_game:
		var refused := HllEndingHandoff.Result.new()
		refused.message = "only the host of a running game can end a generation"
		return refused
	var path := game.coop_save_path if game.coop else HllSave.PATH
	game.campaign.set_q(HllWorldFront.FINALE_FLAG, true)
	var done := game.world_front.finish_generation(
		path,
		game.payload_now(),
		game.party,
		game.campaign,
		game.growth.legacy.generation,
		game.growth.ending_transition()
	)
	if not done.ok():
		game.campaign.set_q(HllWorldFront.FINALE_FLAG, false)
		push_warning("HllGame: the ending did not start: %s" % done.message)
		return done
	var told := {"title": game.world_front.epilogue_title, "lines": game.world_front.epilogue_lines}
	if game.coop:
		Net.broadcast_event(EPILOGUE_KIND, told)
	show(game, told)
	return done


## Every peer shows the ending the host told: {title, lines}.
static func show(game: HllGame, told: Dictionary) -> void:
	game.epilogue = HllEpilogueCard.from_told(game.ui_root(), told)
	game.epilogue.continue_pressed.connect(next_generation.bind(game))


## The next generation begins from the save the handoff wrote: a solo game reloads at once,
## a co-op host returns to the lobby to resume it.
static func next_generation(game: HllGame) -> void:
	if game.epilogue != null:
		game.epilogue.queue_free()
		game.epilogue = null
	if game.coop:
		Net.leave()
		game.open_lobby("The next generation begins.")
	else:
		game.start_solo(true)
