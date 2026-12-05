class_name HllCheckpoint
extends RefCounted
## The progress every peer agrees on, written to disk so a game can go on after the host
## is lost. A client holds a replica of the campaign flags, the journal, the phase and the
## items, so when the host goes away it can save them at once (`HllNet.checkpoint_path`),
## and any player can later host a new game from the file.
##
## A checkpoint holds the campaign state, the phase machine's state, the item ledger and
## the player names of the game. It holds no personal data (see HllPlayerData) and no
## memory or habit tables, which only the host's own save has. The file uses the save
## codec: a version marker, a size cap, schema validation, an atomic write with a backup,
## and an explicit status when the file is damaged or from a newer version.

const PATH: String = "user://checkpoint_v1.json"
const KIND: StringName = &"checkpoint"
const MAX_PLAYERS: int = 16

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
			"players":
			{
				"type": "array",
				"max": MAX_PLAYERS,
				"items": {"type": "string", "max": HllNet.MAX_NAME_LENGTH},
			},
		},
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
	return {
		"campaign": HllSaveCodec.plain_data(net.state.to_dict()),
		"phase": phase,
		"items": {"items": net.replication.data(HllNetItems.DOMAIN)},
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
