class_name HllNetItems
extends RefCounted
## Connects the item ledger to the network. The host owns the ledger. A client asks for
## an item action with the `item_act` request, and the host answers with what it
## measured itself: who the sender is (the player id the host assigned), the distance,
## and the session phase. The request carries only the verb, the item and a spot, as
## `HllItemLedger.apply_request` expects. Every client gets the result through the
## replicated `items` domain.
##
## Each player is a ledger actor named `p<player id>`. An actor stays while its player is
## away, so a reconnect finds the same items in hand. A player who loses its slot puts
## what it held down at `drop_spot`.
##
## A request id is handled once. A repeat (a client that resent after a reconnect) gets
## the first answer and `effects_ready` does not fire again, so a use cannot give its
## reward twice.

## An item action succeeded for a player. `effects` is in the storylet effect format.
signal effects_ready(pid: int, item: StringName, effects: Array[Dictionary])
## The host refused an item action. `code` is an HllItemLedger.Code.
signal refused(pid: int, code: int, reason: String)
## A client could not apply the replicated items to its own ledger.
signal mirror_failed(reason: String)

const DOMAIN: StringName = &"items"
const KIND: StringName = &"item_act"

var ledger: HllItemLedger
var net: HllNet
## Where an absent player's items are put down. Must be a spot of the ledger.
var drop_spot: StringName = &""
## `func(pid: int, item: StringName) -> float`: the host's own measure of how far the
## player is from the item. Without it the player counts as within reach.
var distance_of: Callable = Callable()


func _init(p_net: HllNet, p_ledger: HllItemLedger, p_drop_spot: StringName) -> void:
	net = p_net
	ledger = p_ledger
	drop_spot = p_drop_spot


static func actor_for(pid: int) -> StringName:
	return StringName("p%d" % pid)


static func items_spec() -> Dictionary:
	var fields: Dictionary = HllSaveCodec.campaign_schema()["fields"]["items"]["fields"]
	return fields["items"]


static func request_spec() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["id", "verb", "item"],
		"fields":
		{
			"id": {"type": "string", "min": 1, "max": HllItemLedger.MAX_REQUEST_ID_LENGTH},
			"verb": {"type": "string", "max": 16},
			"item": {"type": "string", "pattern": HllItemLedger.ID_PATTERN},
			"spot": {"type": "string", "max": 64},
			"to": {"type": "string", "max": 64},
		},
	}


## Registers the domain and the request on this peer. Call it on the host and on every
## client, since every peer must declare the same domains.
func attach() -> String:
	var problem := net.replication.declare(DOMAIN, _check_items, _items_domain)
	if not problem.is_empty():
		return problem
	var spec := HllActionSpec.with_schema(request_spec())
	spec.require_running = true
	problem = net.register_action(KIND, spec, _on_request)
	if not problem.is_empty():
		return problem
	net.peer_joined.connect(_on_peer_joined)
	net.player_forfeited.connect(_on_player_forfeited)
	net.replica_changed.connect(_on_replica_changed)
	return ""


## Host: make sure every connected player is an actor (used after hosting from a checkpoint).
func sync_actors() -> void:
	for id: int in net.peers:
		ledger.add_actor(actor_for(net.pid_of(id)))


## Client helper: ask the host for an item action. Returns false when it was not sent.
func request(
	verb: StringName,
	item: StringName,
	request_id: String,
	spot: StringName = &"",
	to: StringName = &""
) -> bool:
	var payload: Dictionary = {"id": request_id, "verb": String(verb), "item": String(item)}
	if spot != &"":
		payload["spot"] = String(spot)
	if to != &"":
		payload["to"] = String(to)
	return net.request_action(KIND, payload)


func _items_domain() -> Dictionary:
	return ledger.to_dict()["items"]


func _check_items(data: Dictionary) -> String:
	return HllSchema.validate(data, items_spec())


func _on_peer_joined(peer_id: int) -> void:
	if net.is_host():
		ledger.add_actor(actor_for(net.pid_of(peer_id)))


func _on_player_forfeited(pid: int) -> void:
	if net.is_host():
		ledger.remove_actor(actor_for(pid), drop_spot)


func _on_replica_changed(domain: StringName) -> void:
	if domain != DOMAIN or net.mode != HllNet.Mode.CLIENT:
		return
	var problem := ledger.restore({"items": net.replication.data(DOMAIN)})
	if not problem.is_empty():
		mirror_failed.emit(problem)


func _on_request(sender: int, payload: Dictionary) -> Variant:
	var pid := net.pid_of(sender)
	var item := StringName(payload["item"])
	var distance := 0.0
	if distance_of.is_valid():
		distance = float(distance_of.call(pid, item))
	var phase: int = net.current_phase()
	var result := ledger.apply_request(
		actor_for(pid), distance, maxi(phase, 0) as Phase.Id, payload
	)
	if not result.ok():
		refused.emit(pid, int(result.code), result.reason)
		return result.reason
	if not result.duplicate and not result.effects.is_empty():
		effects_ready.emit(pid, result.item, result.effects)
	payload["pid"] = pid
	net.replication.flush()
	return true
