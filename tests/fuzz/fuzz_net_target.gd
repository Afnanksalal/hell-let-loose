class_name HllFuzzNetTarget
extends RefCounted
## What the network fuzz suite attacks. Retarget it by editing this file only: the suite
## sends garbage to every endpoint listed here and then checks `problem_with`.
##
## An endpoint is {"side": "net" or "session", "name": rpc method, "arity": argument count}.
## "net" is the HllNet node and "session" the HllSession node of each rig side.

## RPCs a client sends and the host parses. These are the trust boundary.
const HOST_BOUND: Array[Dictionary] = [
	{"side": "net", "name": "_srv_hello", "arity": 1},
	{"side": "net", "name": "_srv_ready", "arity": 1},
	{"side": "net", "name": "_srv_request", "arity": 2},
	{"side": "session", "name": "_srv_score", "arity": 3},
]

## RPCs the host sends and clients parse.
const CLIENT_BOUND: Array[Dictionary] = [
	{"side": "net", "name": "_cl_peers", "arity": 1},
	{"side": "net", "name": "_cl_snapshot", "arity": 1},
	{"side": "net", "name": "_cl_quality", "arity": 2},
	{"side": "net", "name": "_cl_event", "arity": 2},
	{"side": "net", "name": "_cl_rejected", "arity": 2},
	{"side": "session", "name": "_cl_phase", "arity": 2},
	{"side": "session", "name": "_cl_turn_resolved", "arity": 2},
	{"side": "session", "name": "_cl_score_rejected", "arity": 2},
]

## Action kind the harness registers on the host to prove requests still get through.
const PROBE_KIND: StringName = &"fuzz_probe"


## Register the probe handler on the host. `hits[0]` counts accepted probe requests.
static func prepare(rig: HllTestRig, hits: Array[int]) -> void:
	rig.host_net.register_handler(
		PROBE_KIND,
		func(_sender: int, _payload: Dictionary) -> bool:
			hits[0] += 1
			return true
	)


static func node_for(side: String, owner_side: Node) -> Node:
	return owner_side.get_node("Net") if side == "net" else owner_side.get_node("Session")


## Arguments for one message. Mostly random Variants; sometimes shaped like a real message
## with damaged contents, so the parser gets past its first type check.
static func arguments_for(rng: HllTestRng, endpoint: Dictionary) -> Array:
	var args: Array = []
	for i in int(endpoint["arity"]):
		args.append(HllFuzz.random_variant(rng, 3))
	if str(endpoint["name"]) == "_srv_request" and rng.chance(0.5):
		args[0] = rng.pick([PROBE_KIND, &"battle_move", &"story_choice", "unknown_kind", &""])
		args[1] = HllFuzz.mutate_variant(rng, {"id": 1, "choice": 0, "t": 0.5}, 0.4)
	return args


## "" when the session is still healthy after the garbage.
static func problem_with(rig: HllTestRig, expected_peer_ids: Array) -> String:
	if rig.host_net.mode != HllNet.Mode.HOST:
		return "host left HOST mode"
	var ids: Array = rig.host_net.peers.keys()
	ids.sort()
	if ids != expected_peer_ids:
		return "host peer list changed: %s instead of %s" % [ids, expected_peer_ids]
	for net in rig.client_nets:
		if net.mode != HllNet.Mode.CLIENT:
			return "a client left CLIENT mode"
	return ""
