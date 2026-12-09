class_name HllLifeDesk
extends RefCounted
## The game's life chores, kept apart from HllGame (D226 to D228): the crafting table in the
## house, the sticker stand on the morning card, and a mentor's helping hand in a fight. Like
## HllGrowthDesk it does not know HllGame: it asks `seat` who this peer is.
##
## Requests: a client sends `life_item` (craft, discard, equip; see HllItemHost) and
## `life_social` (keepsake, token, mentor; see HllSocialHost) to the host, which answers with
## `life_result` {pid, text} to the player who asked and changes the replicated `growth`
## domain. The sticker stand needs no host: stickers live in the player's own file.

const ITEM_KIND: StringName = &"life_item"
const SOCIAL_KIND: StringName = &"life_social"
const RESULT_KIND: StringName = &"life_result"
const REQUEST_GAP_MSEC: int = 200
const SOLO_PLAYER_ID: int = 1
const MAX_INGREDIENTS: int = 4
const MAX_ROWS: int = 8
## The pixel effect a successful craft plays on the life table.
const CRAFT_FX: StringName = &"craft_success"

var growth: HllGrowthFront
var net: HllNet
var seat: Callable
## `func() -> HllBattle`: the battle scene running on this peer, or null.
var battle: Callable = Callable()
## The authority's story, re-offered after a paid reroll, and `func(offer: Dictionary)`,
## which shows an offer on this peer.
var story: HllStoryFront
var show_offer: Callable = Callable()
var table: HllLifePanel
var stand: HllLifePanel
## The memory box in the nursery: keepsakes and story tokens (D234).
var box: HllMemoryBox
## The scenes a "Make it Happen" token may pick on this peer (D242).
var picker: HllScenePicker

var _serial: int = 0
var _verb: int = 0
var _chosen: Array[String] = []
## The pixel effect the next shown answer plays on the table (a craft), or &"".
var _answer_fx: StringName = &""


func _init(p_growth: HllGrowthFront, p_net: HllNet, p_seat: Callable) -> void:
	growth = p_growth
	net = p_net
	seat = p_seat
	box = HllMemoryBox.new(_send_social, _social_view, _seat)
	picker = HllScenePicker.new(_campaign)
	box.scenes = picker.scenes


func _seat() -> HllGrowthSeat:
	return seat.call() as HllGrowthSeat


## A method, not a lambda: a lambda would hold this desk and the box would keep it alive.
func _social_view() -> Dictionary:
	return _view()["social"]


## Registers the two requests on this peer and keeps what the game lends: its story front,
## how it shows an offer and how to find its battle. Returns "" or the problem.
func register(p_story: HllStoryFront, p_show_offer: Callable, p_battle: Callable) -> String:
	story = p_story
	show_offer = p_show_offer
	battle = p_battle
	net.replica_changed.connect(on_replica_changed)
	var spec := HllActionSpec.plain()
	spec.require_running = true
	spec.min_interval_msec = REQUEST_GAP_MSEC
	var problem := net.register_action(ITEM_KIND, spec, on_item_request)
	if problem.is_empty():
		problem = net.register_action(SOCIAL_KIND, spec, on_social_request)
	return problem


# --- the views ---------------------------------------------------------------------------


## The life sections as this peer knows them: the authority's own, or a client's copy.
func _view() -> Dictionary:
	if _seat().authority:
		return growth.life.state()
	var shared := net.replication.data(HllGrowthFront.DOMAIN)
	var out := HllLifeFront.empty_state()
	out.merge(HllLifeFront.from_state(shared), true)
	return out


func _gear_view() -> HllItemSection:
	var raw: Dictionary = _view()["gear"]
	return HllItemSection.from_dict(raw, HllItemCatalog.shared().tables)


## The youngest stage of the party as this peer knows it.
func scene_stage() -> int:
	var here := _seat()
	if here.authority:
		return growth.life.scene_stage(growth.legacy, here.actors)
	var raw: Variant = net.replication.data(HllGrowthFront.DOMAIN).get("legacy")
	if not raw is Dictionary or not HllSchema.validate(raw, HllLegacy.schema()).is_empty():
		return 0
	return growth.life.scene_stage(HllLegacy.from_dict(raw as Dictionary), here.actors)


# --- the crafting table -------------------------------------------------------------------


## The house asked for a panel over `parent`, by day only: the crafting table ("craft") or the
## memory box ("box").
func on_panel(kind: String, parent: Node) -> void:
	if _seat().phase != Phase.Id.DAY:
		return
	if kind == "craft":
		open_table(parent)
	elif kind == "box":
		box.open(parent)


## Opens the crafting table over `parent` (the house's interface layer).
func open_table(parent: Node) -> void:
	if table != null or parent == null:
		return
	table = HllLifePanel.new()
	table.set_title(HllContent.ui_text("life.table.title"))
	(
		table
		. set_actions(
			[
				{"id": "verb", "text": HllContent.ui_text("life.table.verb")},
				{"id": "make", "text": HllContent.ui_text("life.table.make")},
				{"id": "done", "text": HllContent.ui_text("life.done")},
			]
		)
	)
	table.row_pressed.connect(_on_table_row)
	table.action_pressed.connect(_on_table_action)
	table.closed.connect(_close_table)
	parent.add_child(table)
	_chosen.clear()
	_refresh_table()
	table.focus_first.call_deferred()


func _close_table() -> void:
	if table == null:
		return
	table.queue_free()
	table = null


## Rebuilds the table's rows from the household's ingredients and skills.
func _refresh_table() -> void:
	if table == null:
		return
	var gear := _gear_view()
	var verbs := _verbs()
	_verb = posmod(_verb, maxi(verbs.size(), 1))
	var verb_name := String(gear.tables.verb(verbs[_verb])["name"]) if not verbs.is_empty() else ""
	table.set_status(HllContent.ui_text("life.table.status") % [verb_name, _chosen.size()])
	var rows: Array[Dictionary] = []
	var ids: Array = gear.ingredients.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	for id: Variant in ids:
		if rows.size() >= MAX_ROWS:
			break
		var part := HllItemCatalog.shared().part(HllItemContent.KIND_INGREDIENT, StringName(id))
		var name := part.display_name if part != null else String(id)
		var count := _chosen.count(String(id))
		var full := _chosen.size() >= MAX_INGREDIENTS
		(
			rows
			. append(
				{
					"id": "i:%s" % id,
					"icon": HllItemIcons.texture_for(part),
					"text":
					HllContent.ui_text("life.table.ingredient") % [name, gear.ingredient_count(id)],
					"on": count > 0,
					"ready": count > 0 or not full,
					"why": HllContent.ui_text("life.table.full"),
				}
			)
		)
	for skill in gear.items_of_kind(&"skill"):
		if rows.size() >= MAX_ROWS + HllItemSection.SKILL_SLOTS:
			break
		var on := gear.equipped.has(skill.uid)
		var free := gear.equipped.size() < HllItemSection.SKILL_SLOTS
		(
			rows
			. append(
				{
					"id": "s:%s" % skill.uid,
					"icon": HllItemIcons.texture_for_item(skill),
					"text": HllContent.ui_text("life.table.skill") % skill.display_name,
					"on": on,
					"ready": on or free,
					"why": HllContent.ui_text("life.table.slots") % HllItemSection.SKILL_SLOTS,
				}
			)
		)
	var bare := HllContent.ui_text("life.table.empty")
	# An empty table says so, unless it is still telling what was just made.
	if rows.is_empty() and table.message().is_empty():
		table.say(bare)
	elif table.message() == bare:
		table.say("")
	table.set_rows(rows)


func _verbs() -> Array[StringName]:
	var out: Array[StringName] = []
	var tables := HllItemCatalog.shared().tables
	var stage := scene_stage()
	for id in tables.verb_ids():
		if int(tables.verb(id)["min_stage"]) <= stage:
			out.append(id)
	return out


func _on_table_row(id: String) -> void:
	if id.begins_with("i:"):
		var ingredient := id.trim_prefix("i:")
		if _chosen.has(ingredient):
			_chosen.erase(ingredient)
		elif _chosen.size() < MAX_INGREDIENTS:
			_chosen.append(ingredient)
		_refresh_table()
		return
	var uid := id.trim_prefix("s:")
	var on := _gear_view().equipped.has(uid)
	send_item({"kind": HllItemHost.KIND_UNEQUIP if on else HllItemHost.KIND_EQUIP, "uid": uid})


func _on_table_action(id: String) -> void:
	if id == "verb":
		_verb += 1
		_refresh_table()
		return
	var verbs := _verbs()
	if verbs.is_empty() or _chosen.size() < 2:
		table.say(HllContent.ui_text("life.table.more"))
		return
	send_item(
		{
			"kind": HllItemHost.KIND_CRAFT,
			"verb": String(verbs[_verb]),
			"ingredients": _chosen.duplicate(),
		}
	)
	_chosen.clear()


## Sends an item request (without its request id) for this player: the authority decides at
## once, a client asks the host.
func send_item(body: Dictionary) -> void:
	_serial += 1
	var request := body.duplicate()
	request["request_id"] = _serial
	var here := _seat()
	if not here.authority:
		net.request_action(ITEM_KIND, request)
		return
	var player_id := net.local_pid if here.coop else SOLO_PLAYER_ID
	_show(_item_answer(player_id, request), player_id)


## Host: a client's item request.
func on_item_request(sender: int, payload: Dictionary) -> Variant:
	var here := _seat()
	if here.baby_of(sender) == &"":
		return HllContent.ui_text("life.helper")
	var player_id := net.pid_of(sender)
	var text := _item_answer(player_id, payload)
	net.broadcast_event(RESULT_KIND, {"pid": player_id, "text": text, "fx": String(_answer_fx)})
	_answer_fx = &""
	return true


func _item_answer(player_id: int, request: Dictionary) -> String:
	var here := _seat()
	var result := growth.life.handle_item(
		player_id, request, here.phase, Time.get_ticks_msec(), scene_stage()
	)
	_answer_fx = &""
	if not result.ok():
		return result.message
	match result.outcome:
		HllItemResult.Outcome.CRAFTED:
			_answer_fx = CRAFT_FX
			return HllContent.ui_text("life.table.made") % result.items[0].display_name
		HllItemResult.Outcome.EQUIPPED:
			return HllContent.ui_text("life.table.equipped") % result.items[0].display_name
		HllItemResult.Outcome.UNEQUIPPED:
			return HllContent.ui_text("life.table.unequipped") % result.items[0].display_name
		HllItemResult.Outcome.DISCARDED:
			return HllContent.ui_text("life.table.discarded") % result.items[0].display_name
	return result.text


# --- the sticker stand --------------------------------------------------------------------


## Opens today's sticker stand over the morning card.
func open_stand(card: HllResultsCard) -> void:
	if stand != null or card == null:
		return
	stand = HllLifePanel.new()
	stand.set_title(HllContent.ui_text("life.stand.title"))
	stand.set_actions([{"id": "done", "text": HllContent.ui_text("life.done")}])
	stand.row_pressed.connect(_on_stand_row)
	stand.closed.connect(close_stand.bind(card))
	card.get_parent().add_child(stand)
	_refresh_stand()
	stand.focus_first.call_deferred()


func close_stand(card: HllResultsCard = null) -> void:
	if stand == null:
		return
	stand.queue_free()
	stand = null
	if is_instance_valid(card) and card.stand_button != null:
		card.stand_button.grab_focus()


## The cosmetics on offer today on this peer.
func stand_offers() -> Array[StringName]:
	var campaign := _campaign()
	var personal := growth.personal
	return HllStickerOffers.today(
		campaign.rng_seed,
		campaign.day_index,
		scene_stage(),
		unlocks(),
		func(id: StringName) -> bool: return personal.owns_cosmetic(id)
	)


func _refresh_stand() -> void:
	if stand == null:
		return
	var stickers := growth.personal.balance(&"stickers")
	stand.set_status(HllContent.ui_text("life.stand.balance") % stickers)
	var rows: Array[Dictionary] = []
	for id in stand_offers():
		var part := HllItemCatalog.shared().part(HllItemContent.KIND_COSMETIC, id)
		var price := HllStickerOffers.price_of(id)
		(
			rows
			. append(
				{
					"id": String(id),
					"icon": HllItemIcons.texture_for(part),
					"text": HllContent.ui_text("life.stand.row") % [part.display_name, price],
					"ready": stickers >= price,
					"why": HllContent.ui_text("life.stand.short") % price,
				}
			)
		)
	if rows.is_empty():
		stand.say(HllContent.ui_text("life.stand.empty"))
	stand.set_rows(rows)


func _on_stand_row(id: String) -> void:
	var bought := buy_sticker(StringName(id))
	if stand != null:
		_refresh_stand()
		stand.say(bought.text if bought.ok() else bought.message)


## Buys a cosmetic of today's stand with this player's stickers.
func buy_sticker(id: StringName) -> HllItemResult:
	if not stand_offers().has(id):
		return HllItemResult.refuse(
			HllItemResult.Status.UNKNOWN_COSMETIC, HllContent.ui_text("life.stand.gone")
		)
	return growth.buy_cosmetic(id, scene_stage(), unlocks())


## The campaign's unlock list: the authority's own, or on a client the replicated world's.
func unlocks() -> HllUnlocks:
	if growth.campaign_state != null:
		return growth.life.unlocks
	return HllWorldSections.unlocks_of(net.replication.data(HllCheckpoint.WORLD_DOMAIN))


func _campaign() -> CampaignState:
	return growth.campaign_state if growth.campaign_state != null else net.state


# --- mentors and the social systems -------------------------------------------------------


## The mentor cards a fighter may play now: [{mentor, label, info, flavor}].
func mentor_cards() -> Array[Dictionary]:
	var cards: Array[Dictionary] = []
	var raw: Dictionary = _view()["social"]
	var data := HllSocialData.load_default()
	if not HllSocialState.problem_with(raw, data).is_empty():
		return cards
	var social := HllSocialState.from_dict(raw, data)
	var ids: Array = social.mentors.mentors.keys()
	ids.sort()
	for id: Variant in ids:
		if not social.mentors.can_be_called(StringName(id)):
			continue
		(
			cards
			. append(
				{
					"mentor": String(id),
					"label": HllContent.ui_text("life.mentor.card"),
					"info": HllLoopRules.pretty(StringName(id)).to_upper(),
					"flavor":
					HllContent.ui_text("life.mentor.flavor") % HllLoopRules.pretty(StringName(id)),
				}
			)
		)
	return cards


## This player asks a mentor for help in the fight `battle_id`. The authority applies it at
## once (and returns the answer); a client asks the host and returns "".
func call_mentor(mentor: String, battle_id: String) -> String:
	return _send_social(
		{"kind": HllSocialHost.KIND_ASK_MENTOR, "id": mentor, "use": "assist", "arg": battle_id}
	)


## Sends a social request (without its request id). Returns the answer on the authority.
func _send_social(body: Dictionary) -> String:
	_serial += 1
	var request := body.duplicate()
	request["request_id"] = _serial
	var here := _seat()
	if not here.authority:
		net.request_action(SOCIAL_KIND, request)
		return ""
	var player_id := net.local_pid if here.coop else SOLO_PLAYER_ID
	return _social_answer(player_id, here.me, request)


## Host: a client's social request.
func on_social_request(sender: int, payload: Dictionary) -> Variant:
	var here := _seat()
	var actor := here.baby_of(sender)
	if actor == &"":
		return HllContent.ui_text("life.helper")
	var player_id := net.pid_of(sender)
	var text := _social_answer(player_id, actor, payload)
	net.broadcast_event(RESULT_KIND, {"pid": player_id, "text": text})
	return true


func _social_answer(player_id: int, actor: StringName, request: Dictionary) -> String:
	var here := _seat()
	var scene := _battle()
	var engine: HllBattleEngine = scene.engine if scene != null and here.authority else null
	var result: HllSocialResult
	if engine != null and here.phase == Phase.Id.NIGHT and request.get("use", "") == "assist":
		result = growth.life.assist_battle(
			engine, player_id, actor, request, Time.get_ticks_msec(), here.actors, growth.book
		)
		if result.ok():
			scene.publish()
	else:
		result = growth.life.handle_social(
			player_id, actor, request, here.phase, Time.get_ticks_msec(), here.actors, growth.book
		)
	if not result.ok():
		return result.reason
	_after_social(result)
	return result.line


func _battle() -> HllBattle:
	var scene: Variant = battle.call() if battle.is_valid() else null
	return scene as HllBattle if is_instance_valid(scene) else null


## Authority: a paid reroll throws away the story on offer and shows a new one everywhere.
func _after_social(result: HllSocialResult) -> void:
	if String(result.data.get("spend", "")) != "reroll" or story == null or story.current == null:
		return
	var offer := story.reroll(_seat().phase)
	if offer.is_empty():
		return
	if _seat().coop:
		net.broadcast_event(HllGame.STORY_SHOW_KIND, offer)
	elif show_offer.is_valid():
		show_offer.call(offer)


## Every peer: an answer of the host for one player.
func on_result(payload: Dictionary) -> void:
	if int(payload.get("pid", -1)) != net.local_pid:
		return
	_answer_fx = StringName(String(payload.get("fx", "")))
	_show(String(payload.get("text", "")), net.local_pid)


func _show(text: String, _player_id: int) -> void:
	box.say(text)
	# The host's answer is also read by the narrator: recorded sentences play, anything else
	# is a narrator bark with the text as its subtitle.
	var voice := HllVoice.get_voice()
	if voice != null and text.strip_edges() != "":
		voice.speak_text(text, &"narrator", "dry", &"", false)
	if table != null:
		_refresh_table()
		table.say(text)
		if _answer_fx != &"" and table.is_inside_tree():
			HllFx.play(table, _answer_fx, table.size * 0.5, 1.5)
	_answer_fx = &""


func on_replica_changed(domain: StringName) -> void:
	if domain != HllGrowthFront.DOMAIN or _seat().authority:
		return
	box.refresh()
	if table != null:
		_refresh_table()


## The game is leaving this scene: the panels go with it.
func drop_panels() -> void:
	if is_instance_valid(table):
		table.queue_free()
	table = null
	if is_instance_valid(stand):
		stand.queue_free()
	stand = null
	box.close()
