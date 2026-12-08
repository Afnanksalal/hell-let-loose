class_name HllLocalHouse
extends RefCounted
## Joins the house scene of the player who runs the household (solo, or the host of a
## co-op game) to its HllHouseHost: a request, a position or a claim goes straight in, and
## the answer and the new view come straight back. A client's scene gets a link that goes
## over the network instead; see HllGame.
##
## Keep a reference to this object as long as its link is used. The link's callables point
## at it and do not keep it alive.

var host: HllHouseHost
var actor: StringName
var link: HllHouseLink
## Called as `on_change(verb: StringName, result: HllHouseholdResult)` after every request
## and every claim (verb &"seen"), so the game can mirror the household into the campaign.
var on_change: Callable


func _init(p_host: HllHouseHost, p_actor: StringName, p_on_change: Callable = Callable()) -> void:
	host = p_host
	actor = p_actor
	on_change = p_on_change
	link = HllHouseLink.new(_on_request, _on_position, _on_seen)


## A host and a link for a house scene that runs on its own (the scene opened alone in the
## editor): one baby, its own household, the real clock.
static func standalone() -> HllLocalHouse:
	var host_clock := func() -> int: return Time.get_ticks_msec()
	var host := HllHouseHost.new(host_clock)
	var problem := host.setup(1, [&"baby_1"])
	assert(problem.is_empty(), problem)
	var local := HllLocalHouse.new(host, &"baby_1")
	local.refresh()
	return local


## Sends the current view to the scene.
func refresh() -> void:
	link.receive_view(host.snapshot(actor))


## Moves the household on to the clock and shows the scene what happened.
func tick() -> HllHouseholdResult:
	var result := host.tick()
	link.receive_events(HllHouseHost.public_events(result))
	refresh()
	return result


func _on_request(payload: Dictionary) -> void:
	var result := host.act(actor, payload)
	if on_change.is_valid():
		on_change.call(StringName(payload.get("verb", "")), result)
	link.receive_answer(String(payload.get("id", "")), HllHouseHost.answer_of(result))
	refresh()


func _on_position(pos: Vector2) -> void:
	host.report_position(actor, pos)


func _on_seen(bedtime: bool, pos: Vector2) -> void:
	host.report_position(actor, pos)
	var info := host.claim_seen(actor, bedtime)
	var result: HllHouseholdResult = info.get("result")
	info.erase("result")
	if result != null and on_change.is_valid():
		on_change.call(&"seen", result)
	link.receive_caught(info)
	refresh()
