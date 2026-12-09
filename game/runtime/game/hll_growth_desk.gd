class_name HllGrowthDesk
extends RefCounted
## The game's growth chores, kept apart from HllGame: paying a night, handing each player
## their notice, the morning card's lines about growth, the workshop where the haul is spent
## and the generation change.
##
## The desk does not know HllGame. It asks `seat` (a `func() -> HllGrowthSeat`) who this
## peer is whenever it needs to, and calls `save` (a `func() -> void` that writes the
## authority's save) after a purchase in the morning. Its only state is the open workshop.

const SOLO_PLAYER_ID: int = 1

var growth: HllGrowthFront
var net: HllNet
var seat: Callable
var save: Callable
var workshop: HllWorkshop

var _buy_serial: int = 0


func _init(p_growth: HllGrowthFront, p_net: HllNet, p_seat: Callable, p_save: Callable) -> void:
	growth = p_growth
	net = p_net
	seat = p_seat
	save = p_save


func _seat() -> HllGrowthSeat:
	return seat.call() as HllGrowthSeat


# --- the night -------------------------------------------------------------------------


## Authority: the night is over. The battle's result (`engine`, null when no battle was
## fought) becomes a memory, the mission is paid once under its reward id, and every player
## gets a notice for the part that is theirs (their stickers), which they put into their own
## file. `night` is "won", "lost" or "none".
func pay_night(
	campaign: CampaignState, engine: HllBattleEngine, enemy: StringName, night: String
) -> void:
	if engine != null:
		growth.note_battle_end(engine.result(), enemy, campaign)
	var outcome: StringName = &"abandoned" if night == "none" else StringName(night)
	var here := _seat()
	var paid := growth.report_night(campaign, outcome, here.actors)
	if not paid.ok() or paid.notices.is_empty():
		return
	var notices: Array = []
	for notice in paid.notices:
		notices.append(notice)
	if here.coop:
		net.broadcast_event(HllGrowthFront.NOTICE_KIND, {"notices": notices})
	else:
		on_reward_notices({"notices": notices})


## Every peer: the notices that are for this player's baby go into this machine's files.
func on_reward_notices(payload: Dictionary) -> void:
	var me := _seat().me
	for notice: Variant in payload.get("notices", []):
		growth.apply_notice(notice, me)


## The morning card's lines about growth: what the night paid and who grew up.
func notes() -> Array[String]:
	var lines: Array[String] = []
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
	lines.append_array(growth.life.morning)
	growth.life.morning.clear()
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
	if _seat().authority:
		return growth.progress
	var shared := net.replication.data(HllGrowthFront.DOMAIN)
	var raw: Variant = shared.get("progression")
	if raw is Dictionary and HllCampaignProgress.problem_with(raw as Dictionary).is_empty():
		return HllCampaignProgress.from_dict(raw as Dictionary)
	return HllCampaignProgress.new()


## Opens the workshop over the morning card `card`.
func open_workshop(card: HllResultsCard) -> void:
	if workshop != null or card == null:
		return
	workshop = HllWorkshop.new()
	card.get_parent().add_child(workshop)
	workshop.buy_requested.connect(buy_upgrade)
	workshop.closed.connect(close_workshop.bind(card))
	workshop.show_shop(progress_view())


## Closes the workshop and gives the focus back to the card's workshop button.
func close_workshop(card: HllResultsCard) -> void:
	if workshop == null:
		return
	workshop.queue_free()
	workshop = null
	if is_instance_valid(card) and card.workshop_button != null:
		card.workshop_button.grab_focus()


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
	var here := _seat()
	if not here.authority:
		net.request_action(HllGrowthFront.BUY_KIND, request)
		return
	var player_id := net.local_pid if here.coop else SOLO_PLAYER_ID
	var answered := growth.buy(
		player_id, here.me, request, here.phase, Time.get_ticks_msec(), here.actors
	)
	_after_buy(answered, here)


## Host: a client's request to buy. The sender's baby is the buyer; a helper has none.
func on_buy_request(sender: int, payload: Dictionary) -> Variant:
	var here := _seat()
	var buyer := here.baby_of(sender)
	if buyer == &"":
		return "Helpers cheer, the babies shop."
	var answered := growth.buy(
		net.pid_of(sender), buyer, payload, here.phase, Time.get_ticks_msec(), here.actors
	)
	_after_buy(answered, here)
	return true if answered.ok() else answered.message


## The authority bought (or refused): keep what was bought, and show the answer.
func _after_buy(answered: HllProgressResult, here: HllGrowthSeat) -> void:
	# The morning's save has been written already, and the next one is a day away. A purchase
	# in another phase is in the dawn save.
	if answered.ok() and here.phase == Phase.Id.RESULT:
		save.call()
	if workshop != null:
		workshop.refresh(progress_view())
		workshop.say(HllContent.ui_text("workshop.bought") if answered.ok() else answered.message)
		var audio := workshop.get_node_or_null("/root/Audio") as HllAudio
		if audio != null:
			audio.play_sfx(&"craft_success" if answered.ok() else &"craft_fail")


func on_replica_changed(domain: StringName) -> void:
	if domain == HllGrowthFront.DOMAIN and workshop != null and not _seat().authority:
		workshop.refresh(progress_view())


func on_action_rejected(kind: StringName, reason: String) -> void:
	if kind == HllGrowthFront.BUY_KIND and workshop != null:
		workshop.say(reason)
