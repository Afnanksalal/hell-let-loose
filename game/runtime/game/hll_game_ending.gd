class_name HllGameEnding
extends RefCounted
## The end of a generation inside the running game (D211): the host earns the ending, every
## peer shows the epilogue, and the next generation starts from the save the handoff wrote.
## HllGame keeps the entry points (`finish_generation` and the epilogue event); the steps
## live here so the game file stays small.

const EPILOGUE_KIND: StringName = &"epilogue"
## How long the handoff theme is kept before the day music of the new generation may replace it.
const HANDOFF_PIN_SEC := 14.0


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
	_play_ending_music(game)


## The ending theme plays while the card opens; once it has played through, the quieter
## epilogue theme takes over for as long as the player reads.
static func _play_ending_music(game: HllGame) -> void:
	var audio := game.get_node_or_null("/root/Audio") as HllAudio
	if audio == null:
		return
	audio.play_cue(&"ending", 1.5)
	var length := float(HllMusicLibrary.entry(&"ending_theme").get("length_sec", 45.0))
	var card := game.epilogue
	game.get_tree().create_timer(length).timeout.connect(
		func() -> void:
			if is_instance_valid(game) and is_instance_valid(card) and game.epilogue == card:
				audio.play_cue(&"epilogue", 2.5)
	)


## The next generation begins from the save the handoff wrote: a solo game reloads at once,
## a co-op host returns to the lobby to resume it.
static func next_generation(game: HllGame) -> void:
	var audio := game.get_node_or_null("/root/Audio") as HllAudio
	if audio != null:
		# The handoff theme plays through the change, before the first day theme takes over.
		audio.play_cue(&"handoff", 1.0)
		audio.pin_music(HANDOFF_PIN_SEC)
	if game.epilogue != null:
		game.epilogue.queue_free()
		game.epilogue = null
	if game.coop:
		Net.leave()
		game.open_lobby("The next generation begins.")
	else:
		game.start_solo(true)
