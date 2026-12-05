class_name HllGrowthDesk
extends RefCounted
## The game's growth chores, kept apart from HllGame: paying a night, handing each player
## their notice, the morning card's lines about growth, the workshop where the haul is spent
## and the generation change. The desk belongs to one HllGame and reads its state (the
## campaign, the phase, the party and the growth front); it has none of its own but the open
## workshop.

const SOLO_PLAYER_ID: int = 1

var game: HllGame
var workshop: HllWorkshop

var _buy_serial: int = 0


func _init(p_game: HllGame) -> void:
	game = p_game


# --- the night -------------------------------------------------------------------------


## Authority: the night is over. The battle's result becomes a memory, the mission is paid
## once under its reward id, and every player gets a notice for the part that is theirs
## (their stickers), which they put into their own file.
func pay_night() -> void:
	var growth := game.growth
	var enemy: StringName = StringName(game.campaign.get_q(&"night_enemy", HllGame.DEFAULT_ENEMY))
	if game.battle != null and game.battle.engine != null:
		growth.note_battle_end(game.battle.engine.result(), enemy, game.campaign)
	var label := game._night_label()
	var outcome: StringName = &"abandoned" if label == "none" else StringName(label)
	var paid := growth.report_night(game.campaign, outcome, _actors())
	if not paid.ok() or paid.notices.is_empty():
		return
	var notices: Array = []
	for notice in paid.notices:
		notices.append(notice)
	if game.coop:
		Net.broadcast_event(HllGrowthFront.NOTICE_KIND, {"notices": notices})
	else:
		on_reward_notices({"notices": notices})


## Every peer: the notices that are for this player's baby go into this machine's files.
func on_reward_notices(payload: Dictionary) -> void:
	for notice: Variant in payload.get("notices", []):
		game.growth.apply_notice(notice, _me())


## The morning card's lines about growth: what the night paid and who grew up.
func notes() -> Array[String]:
	var lines: Array[String] = []
	var growth := game.growth
	var paid := growth.last_payout
	growth.last_payout = null
	if paid != null:
		var parts := _haul_parts(paid.granted)
		if not paid.notices.is_empty():
			parts.append_array(_haul_parts((paid.notices[0] as Dictionary)["grants"]))
		if not parts.is_empty():
			lines.append(HllContent.ui_text("workshop.haul") % ", ".join(parts))
	for step in growth.advanced:
		var who := HllLoopRules.pretty(step["actor"])
		lines.append(HllContent.ui_text("workshop.grew") % [who, String(step["stage"])])
	return lines


## "3 toy parts" for each resource in `grants` (resource -> amount).
func _haul_parts(grants: Dictionary) -> Array[String]:
	var parts: Array[String] = []
	var ids: Array = grants.keys()
	ids.sort()
	for resource: Variant in ids:
		var amount := int(grants[resource])
		if amount > 0:
			var name := HllContent.ui_text("workshop.resource.%s" % resource)
			parts.append("%d %s" % [amount, name])
	return parts


# --- the workshop ----------------------------------------------------------------------


## The household's resources and upgrades as this peer knows them: the authority's own, or
## a client's copy of what the host replicates.
func progress_view() -> HllCampaignProgress:
	if game.is_authority():
		return game.growth.progress
	var shared := Net.replication.data(HllGrowthFront.DOMAIN)
	var raw: Variant = shared.get("progression")
	if raw is Dictionary and HllCampaignProgress.problem_with(raw as Dictionary).is_empty():
		return HllCampaignProgress.from_dict(raw as Dictionary)
	return HllCampaignProgress.new()


func open_workshop() -> void:
	if workshop != null or game.results == null:
		return
	workshop = HllWorkshop.new()
	game.results.get_parent().add_child(workshop)
	workshop.buy_requested.connect(buy_upgrade)
	workshop.closed.connect(close_workshop)
	workshop.show_shop(progress_view())


func close_workshop() -> void:
	if workshop == null:
		return
	workshop.queue_free()
	workshop = null
	if game.results != null and game.results.workshop_button != null:
		game.results.workshop_button.grab_focus()


## The game is leaving this scene: the workshop goes with it.
func drop_workshop() -> void:
	if is_instance_valid(workshop):
		workshop.queue_free()
	workshop = null


## This player asks to buy an upgrade. The authority decides on the spot; a client sends the
## request and learns the answer from the replicated state or a refusal.
func buy_upgrade(upgrade_id: StringName) -> void:
	_buy_serial += 1
	var request := HllGrowthFront.buy_request(_buy_serial, upgrade_id)
	if not game.is_authority():
		Net.request_action(HllGrowthFront.BUY_KIND, request)
		return
	var player_id := Net.local_pid if game.coop else SOLO_PLAYER_ID
	var answered := game.growth.buy(
		player_id, _me(), request, game.phase, Time.get_ticks_msec(), _actors()
	)
	_after_buy(answered)


## Host: a client's request to buy. The sender's baby is the buyer; a helper has none.
func on_buy_request(sender: int, payload: Dictionary) -> Variant:
	var buyer: StringName = game._baby_of(sender)
	if buyer == &"":
		return "Helpers cheer, the babies shop."
	var answered := game.growth.buy(
		Net.pid_of(sender), buyer, payload, game.phase, Time.get_ticks_msec(), _actors()
	)
	_after_buy(answered)
	return true if answered.ok() else answered.message


## The authority bought (or refused): keep what was bought, and show the answer.
func _after_buy(answered: HllProgressResult) -> void:
	# The morning's save has been written already, and the next one is a day away. A purchase
	# in another phase is in the dawn save.
	if answered.ok() and game.phase == Phase.Id.RESULT:
		if game.coop:
			game._save_coop()
		else:
			game._save_solo()
	if workshop != null:
		workshop.refresh(progress_view())
		workshop.say(HllContent.ui_text("workshop.bought") if answered.ok() else answered.message)


func on_replica_changed(domain: StringName) -> void:
	if domain == HllGrowthFront.DOMAIN and workshop != null and not game.is_authority():
		workshop.refresh(progress_view())


func on_action_rejected(kind: StringName, reason: String) -> void:
	if kind == HllGrowthFront.BUY_KIND and workshop != null:
		workshop.say(reason)


# --- the generation change -------------------------------------------------------------


## Authority: ends this generation (see HllGenerationTransition). The finale must be done
## and the character an adult. There is no finale content yet, so no scene calls this: it is
## the host API a finale will use. The finished game is archived, the next generation is
## written over the save and the game goes on from it: a solo game reloads at once, a co-op
## host returns to the lobby to resume it.
func finish_generation(ending: StringName) -> HllGenerationTransition.Result:
	if not game.is_authority() or not game.in_game:
		var refused := HllGenerationTransition.Result.new()
		refused.message = "only the host of a running game can end a generation"
		return refused
	var growth := game.growth
	var path := game.coop_save_path if game.coop else HllSave.PATH
	var payload := HllSave.payload_of(
		game.campaign,
		game.memory,
		game.habits,
		game.items,
		game.home.host.engine,
		game.story.journal(),
		growth.progress,
		growth.legacy,
		growth.book
	)
	var done := growth.finish_generation(path, payload, ending)
	if done.ok():
		if game.coop:
			Net.leave()
			game.open_lobby("The next generation begins.")
		else:
			game.start_solo(true)
	return done


# --- who ---------------------------------------------------------------------------------


## The characters that play: the one solo baby, or every baby of a co-op party.
func _actors() -> Array[StringName]:
	if game.coop:
		return game._party_ids()
	return [HllGame.SOLO_ACTOR]


## The baby this player plays.
func _me() -> StringName:
	return game._baby_of(Net.local_id()) if game.coop else HllGame.SOLO_ACTOR
