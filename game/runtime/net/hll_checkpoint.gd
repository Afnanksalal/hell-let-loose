class_name HllCheckpoint
extends RefCounted
## The progress every peer agrees on, written to disk so a game can go on after the host
## is lost. A client holds a replica of the campaign flags, the journal, the phase and the
## items, so when the host goes away it can save them at once (`HllNet.checkpoint_path`),
## and any player can later host a new game from the file.
##
## A checkpoint holds the campaign state, the phase machine's state, the item ledger, the
## babies' memory and habit tables and the player names of the game. It holds no personal
## data (see HllPlayerData). The memory tables reach the clients as the replicated
## `memory` domain (`declare_memory`), so a client can write them when the host is lost.
## The same goes for the growth: the progression (what the nights paid and the upgrades),
## the legacy (generation and aging stages) and the chronicle, replicated as the `growth`
## domain (`HllGrowthFront.declare`). A checkpoint written before the tables were part of
## it has none; it still loads, and `memories_of` and `growth_of` give empty ones for it.
## The sections of the battle wiring (fight sequences played, boss history, body states) travel
## the same way, as the `arena` domain (`HllBattleSections.declare`), and `arena_of` gives the
## defaults for a checkpoint that has none.
## The file uses the save codec: a version marker, a size cap, schema validation, an atomic
## write with a backup, and an explicit status when the file is damaged or from a newer
## version.

const PATH: String = "user://checkpoint_v1.json"
const KIND: StringName = &"checkpoint"
const MAX_PLAYERS: int = 16
## The replicated domain that carries the memory and habit tables.
const MEMORY_DOMAIN: StringName = &"memory"
## The replicated domain that carries the world layer's sections (variety, world, reputation).
const WORLD_DOMAIN: StringName = &"world"

static var _store: HllSaveStore = null


static func schema() -> Dictionary:
	var campaign_fields: Dictionary = HllSaveCodec.campaign_schema()["fields"]
	return {
		"type": "dict",
		"strict": true,
		"required": ["campaign", "phase", "items", "players"],
		"fields":
		{
			"campaign": campaign_fields["campaign"],
			"phase": HllSession.phase_domain_spec(),
			"items": campaign_fields["items"],
			"memory": memory_spec(),
			"growth": HllGrowthFront.state_spec(),
			"world": HllWorldSections.state_spec(),
			"arena": HllBattleSections.state_spec(),
			"players":
			{
				"type": "array",
				"max": MAX_PLAYERS,
				"items": {"type": "string", "max": HllNet.MAX_NAME_LENGTH},
			},
		},
	}


## The shape of the memory tables: {"memory", "habits"}, each an HllMemory's saved form.
static func memory_spec() -> Dictionary:
	var table: Dictionary = HllSaveCodec.campaign_schema()["fields"]["memory"]
	return {
		"type": "dict",
		"strict": true,
		"required": ["memory", "habits"],
		"fields": {"memory": table, "habits": table},
	}


## The growth sections of a checkpoint that passed its schema: {progression, legacy,
## chronicle} as plain data. A checkpoint from before they were saved gives a first generation.
static func growth_of(data: Dictionary) -> Dictionary:
	return data.get("growth", HllGrowthFront.empty_state())


## The world layer's sections of a checkpoint that passed its schema: {variety, world,
## reputation} as plain data. A checkpoint from before them gives a campaign that has not played.
static func world_of(data: Dictionary) -> Dictionary:
	return data.get("world", HllWorldSections.defaults())


## Declares the world domain on this peer. The host passes `provider` (a
## `func() -> Dictionary`, `HllWorldFront.state`); a client passes none and only accepts
## what fits.
static func declare_world(net: HllNet, provider: Callable = Callable()) -> String:
	return net.replication.declare(WORLD_DOMAIN, _check_world, provider)


static func _check_world(data: Dictionary) -> String:
	return HllSchema.validate(data, HllWorldSections.state_spec())


## The battle sections of a checkpoint that passed its schema, as plain data: {sequences, bosses,
## effects}. A checkpoint from before they were saved gives the defaults.
static func arena_of(data: Dictionary) -> Dictionary:
	return data.get("arena", HllBattleSections.empty_state())


## Declares the memory domain on this peer. The host passes `provider`, a
## `func() -> Dictionary` giving the tables in the shape of `memory_spec`; a client passes
## none and only accepts what fits that shape. Returns "" or the problem.
static func declare_memory(net: HllNet, provider: Callable = Callable()) -> String:
	return net.replication.declare(MEMORY_DOMAIN, _check_memory, provider)


static func _check_memory(data: Dictionary) -> String:
	return HllSchema.validate(data, memory_spec())


## The tables of a game that has not learned anything yet.
static func empty_tables() -> Dictionary:
	return {
		"memory": HllSaveCodec.plain_data(HllMemory.new().to_dict()),
		"habits": HllSaveCodec.plain_data(HllMemory.new(HllLoopRules.habit_config()).to_dict()),
	}


## The memories of a checkpoint that passed its schema: {"memory": HllMemory, "habits":
## HllMemory}. A checkpoint from before the tables were saved gives empty ones.
static func memories_of(data: Dictionary) -> Dictionary:
	var tables: Dictionary = data.get("memory", empty_tables())
	return {
		"memory": HllMemory.from_dict(tables["memory"]),
		"habits": HllMemory.from_dict(tables["habits"], HllLoopRules.habit_config()),
	}


## Reads the agreed state from a running host or from a client's replica.
static func capture(net: HllNet) -> Dictionary:
	net.replication.flush()
	var phase := net.replication.data(HllSession.PHASE_DOMAIN)
	if phase.is_empty():
		phase = {"phase": 0, "day": 0, "running": false, "interrupted": false}
	var names: Array[String] = []
	for id: int in net.peers:
		names.append(String(net.peers[id]["name"]))
	names.resize(mini(names.size(), MAX_PLAYERS))
	var tables := net.replication.data(MEMORY_DOMAIN)
	if tables.is_empty() or not _check_memory(tables).is_empty():
		tables = empty_tables()
	var growth := net.replication.data(HllGrowthFront.DOMAIN)
	if growth.is_empty() or not HllSchema.validate(growth, HllGrowthFront.state_spec()).is_empty():
		growth = HllGrowthFront.empty_state()
	var world := net.replication.data(WORLD_DOMAIN)
	if world.is_empty() or not _check_world(world).is_empty():
		world = HllWorldSections.defaults()
	var arena := net.replication.data(HllBattleSections.DOMAIN)
	if arena.is_empty() or not HllSchema.validate(arena, HllBattleSections.state_spec()).is_empty():
		arena = HllBattleSections.empty_state()
	return {
		"campaign": HllSaveCodec.plain_data(net.state.to_dict()),
		"phase": phase,
		"items": {"items": net.replication.data(HllNetItems.DOMAIN)},
		"memory": tables,
		"growth": growth,
		"world": world,
		"arena": arena,
		"players": names,
	}


static func save(data: Dictionary, path: String = PATH) -> Error:
	return _checkpoint_store().write(path, KIND, data).error


## The outcome of reading a checkpoint file. `ok()` says whether `payload` is usable.
static func load_result(path: String = PATH) -> HllSaveCodec.Loaded:
	return _checkpoint_store().read(path, KIND)


static func exists(path: String = PATH) -> bool:
	return HllSaveStore.exists(path)


static func delete(path: String = PATH) -> void:
	HllSaveStore.delete(path)


## Starts a new game on `net` (the host) from a checkpoint. The ledger, when given,
## takes the saved items, and what the absent players held is put down at `drop_spot`.
## Returns "" or why nothing was restored; on a refusal nothing changes.
static func apply_to_host(
	data: Dictionary,
	net: HllNet,
	session: HllSession,
	ledger: HllItemLedger = null,
	drop_spot: StringName = &""
) -> String:
	if not net.is_host():
		return "only the host can resume a game"
	var problem := HllSchema.validate(HllSaveCodec.revive(data), schema())
	if not problem.is_empty():
		return problem
	var check := HllPhaseMachine.new()
	if not check.restore(HllSession.machine_state(data["phase"])).ok():
		return "the saved phase is not valid"
	if ledger != null:
		var backup := ledger.to_dict()
		problem = ledger.restore(data["items"])
		if problem.is_empty() and drop_spot != &"":
			problem = ledger.release_absent(drop_spot)
		if not problem.is_empty():
			ledger.restore(backup)
			return problem
	var campaign := CampaignState.from_dict(data["campaign"])
	var fixed: Dictionary = {}
	for key: Variant in campaign.qualities:
		fixed[StringName(key)] = campaign.qualities[key]
	campaign.qualities = fixed
	net.set_campaign(campaign)
	if bool((data["phase"] as Dictionary)["running"]):
		return session.resume_from(data["phase"])
	return ""


static func _checkpoint_store() -> HllSaveStore:
	if _store == null:
		var codec := HllSaveCodec.new()
		codec.set_schema(KIND, schema())
		_store = HllSaveStore.new(codec)
	return _store
