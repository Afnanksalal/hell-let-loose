class_name HllFuzzNetTarget
extends RefCounted
## What the network fuzz suite attacks. Retarget it by editing this file only: the suite
## sends garbage to every endpoint listed here and then checks `problem_with`.
##
## An endpoint is {"side": "net" or "session", "name": rpc method, "arity": argument count}.
## "net" is the HllNet node and "session" the HllSession node of each rig side.

## RPCs a client sends and the host parses. These are the trust boundary.
const HOST_BOUND: Array[Dictionary] = [
	{"side": "net", "name": "_srv_hello", "arity": 4},
	{"side": "net", "name": "_srv_ready", "arity": 1},
	{"side": "net", "name": "_srv_look", "arity": 1},
	{"side": "net", "name": "_srv_request", "arity": 3},
	{"side": "net", "name": "_srv_repl", "arity": 1},
]

## RPCs the host sends and clients parse.
const CLIENT_BOUND: Array[Dictionary] = [
	{"side": "net", "name": "_cl_welcome", "arity": 1},
	{"side": "net", "name": "_cl_peers", "arity": 1},
	{"side": "net", "name": "_cl_repl", "arity": 1},
	{"side": "net", "name": "_cl_event", "arity": 2},
	{"side": "net", "name": "_cl_ack", "arity": 1},
	{"side": "session", "name": "_cl_phase", "arity": 2},
]

## Action kind the harness registers on the host to prove requests still get through.
const PROBE_KIND: StringName = &"fuzz_probe"


## Register the probe handler on the host. `hits[0]` counts accepted probe requests.
static func prepare(rig: HllTestRig, hits: Array[int]) -> void:
	# The suite attacks the parsers, so the host's rate limit is opened wide here. The limit
	# and the kick have their own tests in tests/net.
	rig.host_net.rate = HllRateLimiter.new(1.0e9, 1.0e9)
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
	if rng.chance(0.5):
		var shaped: Array = _shaped(rng, str(endpoint["name"]))
		if not shaped.is_empty():
			args = shaped
	return args


## Near-valid arguments for a message, with some fields damaged, so a parser gets past its
## first type check. An empty array means no shape is known for that message.
static func _shaped(rng: HllTestRng, message_name: String) -> Array:
	match message_name:
		"_srv_request":
			return [
				rng.pick([PROBE_KIND, HllNetBattle.KIND, &"story_choice", "unknown_kind", &""]),
				HllFuzz.mutate_variant(rng, {"id": 1, "choice": 0, "t": 0.5}, 0.4),
				HllFuzz.mutate_variant(rng, rng.int_in(1, 50), 0.5),
			]
		"_srv_hello":
			return [
				HllFuzz.mutate_variant(rng, "Baby", 0.5),
				HllFuzz.mutate_variant(rng, rng.pick([_sample_look(), {"onesie": 1, "skin": 2}]), 0.5),
				HllFuzz.mutate_variant(rng, "0123456789abcdef0123456789abcdef", 0.5),
				HllFuzz.mutate_variant(rng, HllNet.PROTOCOL_VERSION, 0.5),
			]
		"_srv_look":
			return [HllFuzz.mutate_variant(rng, rng.pick([_sample_look(), {"onesie": 1, "skin": 2}]), 0.4)]
		"_srv_repl":
			return [HllFuzz.mutate_variant(rng, {"k": "resync", "e": 1, "domains": ["flags"]}, 0.4)]
		"_cl_repl":
			return [HllFuzz.mutate_variant(rng, _replica_sample(rng), 0.4)]
		"_cl_peers":
			var peer := {"name": "Kid", "color": 1, "ready": false, "pid": 2, "look": _sample_look()}
			return [HllFuzz.mutate_variant(rng, {"1": peer, "2": peer}, 0.4)]
		"_cl_welcome":
			var welcome := {"ok": true, "reason": "", "pid": 2, "epoch": 5, "resumed": false}
			welcome["token"] = "0123456789abcdef0123456789abcdef"
			welcome["version"] = HllNet.PROTOCOL_VERSION
			return [HllFuzz.mutate_variant(rng, welcome, 0.4)]
		"_cl_ack":
			return [
				HllFuzz.mutate_variant(
					rng, {"id": 1, "ok": false, "kind": "x", "reason": "no"}, 0.4
				)
			]
	return []


static func _sample_look() -> Dictionary:
	return HllLook.default_look().with_part(&"hair", &"hair_tuft_1").to_wire()


static func _replica_sample(rng: HllTestRng) -> Dictionary:
	var flags := {"cookies": 2, "lamp": true}
	var samples: Array[Dictionary] = [
		{
			"k": "full",
			"e": 9,
			"all": true,
			"domains": {"flags": {"rev": 3, "data": flags, "dg": "x"}}
		},
		{
			"k": "delta",
			"e": 9,
			"d": "flags",
			"base": 3,
			"rev": 4,
			"set": {"a": 1},
			"del": ["b"],
			"dg": "x"
		},
		{"k": "beat", "e": 9, "revs": {"flags": 4}, "dgs": {"flags": "x"}},
	]
	return rng.pick(samples)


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
