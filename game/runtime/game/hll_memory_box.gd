class_name HllMemoryBox
extends RefCounted
## The memory box in the nursery (D234): the screen that uses a keepsake and spends story
## tokens. The host already validates both requests (HllSocialHost); the box only lists what
## this player can ask for now and sends the request through the life desk.
##
## Rows, from the social section as this peer knows it (a client reads the replicated copy), at
## most MAX_ROWS, the token spends first:
## - each keepsake and each use it allows now: bring its memory back, open a callback scene it
##   fits, or share it with another baby of the party (a trust boost for the two of them);
## - each story token spend: "Make it Happen" for each scene the party may pick (HllScenePicker),
##   "Try Again" on the scene offered now, and "Phone a Grown-Up" with each mentor (a quest).
##   A spend that costs more tokens than the party holds is shown and says why it cannot be
##   bought.
## The panel is keyboard and controller reachable like every HllLifePanel; the host's answer
## is shown under the rows.

const MAX_ROWS: int = 16
const SPEND_REROLL: String = "reroll"
const SPEND_CALL: String = "call_mentor"
const SPEND_FORCE: String = "force_storylet"
## Most scenes a box lists for "Make it Happen".
const MAX_SCENES: int = 5
const CALL_MODE: String = "quest"
## Row icons: a keepsake shows the picture of its kind, a token spend the icon of the spend.
const KEEPSAKE_ICON: String = "res://assets/ui/items/keepsakes/%s.png"
const SPEND_ICON: String = "res://assets/ui/icons/%s.png"
const TEXTS: Dictionary = {
	"life.box.title": "THE MEMORY BOX",
	"life.box.tokens": "Story tokens: %d",
	"life.box.empty": "The box is empty. Make some memories first. Messy ones count double.",
	"life.box.restore": "%s: remember it again",
	"life.box.callback": "%s: replay %s",
	"life.box.bond": "%s: share it with %s",
	"life.box.spend": "%s (%d tokens): %s",
	"life.box.call": "call %s",
	"life.box.reroll": "a different scene",
	"life.box.force": "play next: %s",
	"life.box.short": "That needs %d story tokens. Do something legendary.",
}

var panel: HllLifePanel
## `func(body: Dictionary) -> String`: sends a social request; the answer on the authority.
var send: Callable
## `func() -> Dictionary`: the social section as this peer knows it.
var social_view: Callable
## `func() -> HllGrowthSeat`: who this peer is.
var seat: Callable
## `func() -> String`: the id of the scene offered now on this peer, or "".
var offered: Callable = Callable()
## `func(limit: int) -> Array[Dictionary]`: the scenes the party may pick, [{id, text}] (D242).
var scenes: Callable = Callable()

var _requests: Dictionary = {}
var _data: HllSocialData = HllSocialData.load_default()


func _init(p_send: Callable, p_social_view: Callable, p_seat: Callable) -> void:
	send = p_send
	social_view = p_social_view
	seat = p_seat


## Opens the box over `parent`.
func open(parent: Node) -> void:
	if panel != null or parent == null:
		return
	panel = HllLifePanel.new()
	panel.set_title(HllContent.ui_text("life.box.title"))
	panel.set_actions([{"id": "done", "text": HllContent.ui_text("life.done")}])
	panel.row_pressed.connect(_on_row)
	panel.action_pressed.connect(func(_id: String) -> void: close())
	panel.closed.connect(close)
	parent.add_child(panel)
	refresh()
	panel.focus_first.call_deferred()


func close() -> void:
	if panel == null:
		return
	if is_instance_valid(panel):
		panel.queue_free()
	panel = null


## Rebuilds the rows from what this peer knows now.
func refresh() -> void:
	if panel == null:
		return
	var state := _state()
	var balance := state.tokens.balance if state != null else 0
	panel.set_status(HllContent.ui_text("life.box.tokens") % balance)
	var rows := rows_now()
	if rows.is_empty():
		panel.say(HllContent.ui_text("life.box.empty"))
	panel.set_rows(rows)


## Shows the host's answer.
func say(text: String) -> void:
	if panel != null:
		refresh()
		panel.say(text)


## The rows of the box now, and the request each row sends.
func rows_now() -> Array[Dictionary]:
	_requests.clear()
	var rows: Array[Dictionary] = []
	var state := _state()
	if state == null:
		return rows
	var here := seat.call() as HllGrowthSeat
	_token_rows(state, rows)
	_keepsake_rows(state, here, rows)
	return rows


## The request a row sends, or {} for a row that is not there.
func request_of(row_id: String) -> Dictionary:
	return (_requests.get(row_id, {}) as Dictionary).duplicate()


func _state() -> HllSocialState:
	var raw: Variant = social_view.call()
	if not raw is Dictionary or not HllSocialState.problem_with(raw, _data).is_empty():
		return null
	return HllSocialState.from_dict(raw as Dictionary, _data)


func _keepsake_rows(state: HllSocialState, here: HllGrowthSeat, rows: Array[Dictionary]) -> void:
	var ids: Array = state.keepsakes.items.keys()
	ids.sort()
	for id: Variant in ids:
		var keepsake := StringName(String(id))
		var item: Dictionary = state.keepsakes.items[id]
		var name := state.keepsakes.display_name(keepsake)
		var icon := HllItemIcons.texture_at(KEEPSAKE_ICON % String(item.get("kind", "")))
		for use in state.keepsakes.uses_of(keepsake):
			match use:
				HllSocialData.USE_RESTORE:
					var text := HllContent.ui_text("life.box.restore") % name
					_add(rows, text, _keepsake(keepsake, use, String(item["memory"])), icon)
				HllSocialData.USE_CALLBACK:
					for scene in state.keepsakes.callbacks_for(keepsake):
						var label := _data.text("social.callback.%s.name" % scene)
						var text := HllContent.ui_text("life.box.callback") % [name, label]
						_add(rows, text, _keepsake(keepsake, use, String(scene)), icon)
				HllSocialData.USE_BOND:
					for other in here.actors:
						if other == here.me:
							continue
						var text := (
							HllContent.ui_text("life.box.bond") % [name, HllLoopRules.pretty(other)]
						)
						var pair := "%s|%s" % [here.me, other]
						_add(rows, text, _keepsake(keepsake, use, pair), icon)


func _token_rows(state: HllSocialState, rows: Array[Dictionary]) -> void:
	var spends: Dictionary = _data.tokens["spend"]
	var scene := String(offered.call()) if offered.is_valid() else ""
	if spends.has(SPEND_REROLL) and not scene.is_empty():
		_spend_row(state, rows, SPEND_REROLL, HllContent.ui_text("life.box.reroll"), scene)
	if spends.has(SPEND_FORCE) and scenes.is_valid():
		for pick: Dictionary in scenes.call(MAX_SCENES):
			var what := HllContent.ui_text("life.box.force") % pick["text"]
			_spend_row(state, rows, SPEND_FORCE, what, String(pick["id"]))
	if spends.has(SPEND_CALL):
		var mentors: Array = state.mentors.mentors.keys()
		mentors.sort()
		for mentor: Variant in mentors:
			var who := HllLoopRules.pretty(StringName(String(mentor)))
			_spend_row(
				state,
				rows,
				SPEND_CALL,
				HllContent.ui_text("life.box.call") % who,
				"%s|%s" % [mentor, CALL_MODE]
			)


func _spend_row(
	state: HllSocialState, rows: Array[Dictionary], spend: String, what: String, arg: String
) -> void:
	var entry: Dictionary = _data.tokens["spend"][spend]
	var cost := int(entry["cost"])
	var name := _data.text("social.token.%s.name" % spend)
	var text := HllContent.ui_text("life.box.spend") % [name, cost, what]
	var body := {"kind": HllSocialHost.KIND_SPEND_TOKEN, "id": spend, "use": "", "arg": arg}
	var row := _add(rows, text, body, HllItemIcons.texture_at(SPEND_ICON % spend))
	if not row.is_empty() and state.tokens.balance < cost:
		row["ready"] = false
		row["why"] = HllContent.ui_text("life.box.short") % cost


func _keepsake(keepsake: StringName, use: StringName, arg: String) -> Dictionary:
	return {
		"kind": HllSocialHost.KIND_USE_KEEPSAKE,
		"id": String(keepsake),
		"use": String(use),
		"arg": arg,
	}


func _add(
	rows: Array[Dictionary], text: String, body: Dictionary, icon: Texture2D = null
) -> Dictionary:
	if rows.size() >= MAX_ROWS:
		return {}
	var id := "r%d" % rows.size()
	_requests[id] = body
	var row := {"id": id, "text": text, "ready": true, "why": "", "icon": icon}
	rows.append(row)
	return row


func _on_row(id: String) -> void:
	var body := request_of(id)
	if body.is_empty():
		return
	var answer := String(send.call(body))
	if not answer.is_empty():
		say(answer)
