class_name HllAutoplayLife
extends RefCounted
## The life part of the autoplay driver (`--life`, D229): it sets the scene up the way a later
## generation finds it, then plays the life systems through the real game and prints what
## happened as `COOP ` lines for the two-process test.
##
## Set-up: the host starts the campaign on its eleventh day (`LATER_DAY`), and on that first day
## it records every baby as a baby since day 0, so the firsts of this day are what it still
## needs to grow up; it also welcomes a mentor from an
## earlier generation, and puts the ingredients of two starter recipes on the table; every peer
## gets ten stickers in its own file. Then:
## - by day each peer walks to the crafting table and makes its recipe through the panel
##   (the host a piece of gear, a client a cosmetic);
## - at night a client plays the mentor card once;
## - each morning each peer buys one cosmetic at the sticker stand;
## - when the last day begins the host ends the generation and prints what carried.

const MENTOR: StringName = &"gran"
const MENTOR_KIND: StringName = &"sneaky_aunt"
const STICKERS: int = 10
## The day the host moves the campaign to, so the babies have been babies for that long.
const LATER_DAY: int = 10
## The longest the host waits by day for the client's craft.
const HOST_WAIT_CAP_SEC: float = 40.0

var game: HllGame
var is_host: bool = false

var _seeded: bool = false
var _crafted: bool = false
var _craft_step: int = 0
var _mentor_called: bool = false
var _stand_day: int = -1


func _init(p_game: HllGame, p_is_host: bool) -> void:
	game = p_game
	is_host = p_is_host


## The first day: the set-up described above. Runs once.
func prepare() -> void:
	if _seeded:
		return
	_seeded = true
	game.growth.personal.balances[&"stickers"] = STICKERS
	if not is_host:
		return
	var life := game.growth.life
	for actor: Variant in game.growth.legacy.stages.keys():
		game.growth.legacy.stages[actor] = {"stage": 0, "since_day": 0}
	life.social.mentors.adopt(MENTOR, 1, 80, 0, game.campaign.rng_seed, MENTOR_KIND)
	for kind: StringName in [&"gear", &"cosmetic"]:
		for input: String in HllLifeFront.starter_recipe(kind).inputs:
			life.gear.add_ingredient(StringName(input), 1)
	Net.replication.flush()
	print("COOP life seeded")


func _recipe() -> HllRecipe:
	return HllLifeFront.starter_recipe(&"gear" if is_host else &"cosmetic")


## By day: walk to the crafting table, open it and make the recipe. Returns true when done.
## `walk` is `func(target: Vector2) -> bool`, true once the baby is there.
func drive_day(walk: Callable) -> bool:
	if _crafted:
		return true
	var house := game.household
	var desk := game.life_desk
	if desk.table == null:
		if walk.call(house.position_of(&"craft_table")):
			house.interact_with(&"craft_table")
		return false
	var table := desk.table
	var recipe := _recipe()
	var verb_name := String(HllItemCatalog.shared().tables.verb(recipe.verb)["name"])
	match _craft_step:
		0:
			for input: String in recipe.inputs:
				var row := table.row_button("i:%s" % input)
				if row == null:
					return false
			for input: String in recipe.inputs:
				table.row_button("i:%s" % input).pressed.emit()
			_craft_step = 1
		1:
			if _status_has(table, verb_name):
				table.say("")
				table.action_button("make").pressed.emit()
				_craft_step = 2
			elif not _status_has(table, verb_name):
				table.action_button("verb").pressed.emit()
		2:
			# The answer to the request, not the note a replicated empty table shows meanwhile.
			var note := table.message()
			if not note.is_empty() and note != HllContent.ui_text("life.table.empty"):
				print("COOP craft text=%s" % table.message())
				table.closed.emit()
				_crafted = true
	return _crafted


## Whether the day may end for this peer: a client once it crafted, the host once the
## household also holds the client's cosmetic (or `waited` passed the cap, so a slow client
## cannot hold the day forever).
func day_may_end(waited: float) -> bool:
	if not _crafted:
		return false
	if not is_host or waited >= HOST_WAIT_CAP_SEC:
		return true
	return not game.growth.life.gear.items_of_kind(&"cosmetic").is_empty()


func _status_has(table: HllLifePanel, verb_name: String) -> bool:
	return table.status().begins_with("Verb: %s." % verb_name)


## At night a client plays the mentor card once, when its menu offers it.
func drive_night(menu: HllMoveMenu) -> bool:
	if is_host or _mentor_called or not menu.is_open:
		return false
	for entry: Dictionary in menu.entries:
		if entry.has("mentor"):
			_mentor_called = true
			print("COOP mentor called=%s" % entry["mentor"])
			menu.close()
			menu.picked.emit(entry)
			return true
	return false


## A battle ended on the host: how many times a mentor helped.
func report_battle(engine: HllBattleEngine) -> void:
	if engine == null:
		return
	var helps := 0
	for event: Dictionary in engine.event_log:
		if event["type"] == &"mentor_help":
			helps += 1
	print("COOP mentor helps=%d" % helps)


## Each morning: the facts about growing up, then one cosmetic from the sticker stand.
func drive_morning(summary: Dictionary) -> void:
	for fact: Variant in summary.get("facts", []):
		if String(fact).contains("grew up"):
			print("COOP grew %s" % fact)
	var day := int(summary.get("day", 0))
	if _stand_day == day or game.results == null:
		return
	_stand_day = day
	var desk := game.life_desk
	desk.open_stand(game.results)
	for id in desk.stand_offers():
		var row := desk.stand.row_button(String(id))
		if row != null:
			row.pressed.emit()
			print("COOP sticker id=%s text=%s" % [id, desk.stand.message()])
			break
	desk.stand.closed.emit()


## The last day began: the host ends the generation and prints what the next one holds.
func finish() -> void:
	if not is_host:
		return
	var final_stage := game.growth.life.catalogue.final_index()
	for actor: Variant in game.growth.legacy.stages.keys():
		game.growth.legacy.stages[actor] = {"stage": final_stage, "since_day": 0}
	var before: Array[String] = []
	for entry in game.growth.life.gear.items:
		before.append(String(entry.kind))
	var done := game.finish_generation()
	if not done.ok():
		print("COOP generation refused: %s" % done.message)
	var kinds: Array[String] = []
	var heirlooms := 0
	if done.ok():
		for entry: Dictionary in done.payload["gear"]["items"]:
			kinds.append(String(entry["kind"]))
			if int(entry["heirloom"]) > 0:
				heirlooms += 1
	print(
		(
			"COOP generation ok=%s gen=%d before=%s after=%s heirlooms=%d mentors=%d"
			% [
				done.ok(),
				int(done.payload.get("legacy", {}).get("generation", 0)),
				",".join(before),
				",".join(kinds),
				heirlooms,
				(
					(
						done.payload.get("social", {}).get("mentors", {}).get("mentors", {})
						as Dictionary
					)
					. size()
				),
			]
		)
	)
