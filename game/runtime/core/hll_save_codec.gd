class_name HllSaveCodec
extends RefCounted
## Turns save data into text and back. Pure: it touches no files (see HllSaveStore).
##
## File layout (version 5):
##   {"format": "hll.save", "version": 5, "kind": "campaign", "sha256": "...",
##    "payload": "<the payload as JSON text>"}
## The payload is kept as text so the checksum is taken over exactly the bytes that
## were written. A "campaign" belongs to the host and holds the shared story, the
## memories and the items. A "player" file is personal: one player's looks and
## unlocks. The two never share a file or a schema, and a file of one kind is
## refused when the other is asked for.
##
## A player file has its own version line, `PLAYER_VERSION`, so a change to a player's
## personal data never touches the campaign version. Version 3 player files (name, onesie,
## skin, unlocks) migrate to version 4 (name, look, unlocks).
##
## Version 1 files had no envelope: {"version": 1, "campaign": ..., "memory": ...,
## "habits": ...}. They load through the migration chain like any older version.
##
## Everything read here is untrusted. Decoding checks, in order: size, text, JSON,
## format marker, version, kind, checksum, migration, then the schema of the kind.
## Each failure has its own Status so the game can say what happened.

enum Status {
	OK,
	MISSING,
	TOO_LARGE,
	CORRUPT,
	UNSUPPORTED,
	INVALID,
	WRONG_KIND,
	IO_ERROR,
}

const FORMAT: String = "hll.save"
const CURRENT_VERSION: int = 5
const OLDEST_VERSION: int = 1
## The version of a "player" file, which has its own line of versions.
const PLAYER_VERSION: int = 4
const OLDEST_PLAYER_VERSION: int = 3
const KIND_CAMPAIGN: StringName = &"campaign"
const KIND_PLAYER: StringName = &"player"
## One player's rewards and cosmetics, in the player's own file (HllPersonalProgress).
const KIND_PROGRESS: StringName = &"progress"
const MAX_CAMPAIGN_BYTES: int = 4 * 1024 * 1024
const MAX_PLAYER_BYTES: int = 64 * 1024
const MAX_DAY: int = 100000
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"

var current_version: int = CURRENT_VERSION

## from version -> Callable(payload: Dictionary) -> Dictionary for version + 1, or
## anything else when the data cannot be migrated.
var _migrations: Dictionary = {}
## The same for player files.
var _player_migrations: Dictionary = {}
var _schemas: Dictionary = {}


## What decoding or reading produced.
class Loaded:
	extends RefCounted
	var status: HllSaveCodec.Status = HllSaveCodec.Status.OK
	var message: String = ""
	var kind: StringName = &""
	## The payload, with whole numbers back as ints. Empty unless `status` is OK.
	var payload: Dictionary = {}
	## The version found in the file.
	var version: int = 0
	var migrated: bool = false
	## Where it came from: &"main", &"temp" or &"backup". Empty when nothing loaded.
	var source: StringName = &""
	## True when the main file was unusable and an older copy was loaded instead.
	var recovered: bool = false

	func ok() -> bool:
		return status == HllSaveCodec.Status.OK


## What encoding produced.
class Encoded:
	extends RefCounted
	var text: String = ""
	var error: String = ""

	func ok() -> bool:
		return error.is_empty()


func _init(p_current_version: int = CURRENT_VERSION) -> void:
	current_version = p_current_version
	_migrations[1] = _migrate_v1_to_v2
	_migrations[2] = _migrate_v2_to_v3
	_migrations[3] = _migrate_v3_to_v4
	_migrations[4] = _migrate_v4_to_v5
	_player_migrations[3] = _migrate_player_v3_to_v4
	_schemas[KIND_CAMPAIGN] = campaign_schema()
	_schemas[KIND_PLAYER] = player_schema()
	_schemas[KIND_PROGRESS] = HllPersonalProgress.schema()


## Adds the step that turns a payload of `from_version` into one of the next version.
func register_migration(from_version: int, step: Callable) -> void:
	_migrations[from_version] = step


## The version a file of `kind` is written in.
func version_for(kind: StringName) -> int:
	return PLAYER_VERSION if kind == KIND_PLAYER else current_version


func _oldest_for(kind: StringName) -> int:
	return OLDEST_PLAYER_VERSION if kind == KIND_PLAYER else OLDEST_VERSION


## Replaces the schema the current version's payload of `kind` must satisfy.
func set_schema(kind: StringName, schema: Dictionary) -> void:
	_schemas[kind] = schema


static func max_bytes(kind: StringName) -> int:
	return MAX_PLAYER_BYTES if kind == KIND_PLAYER or kind == KIND_PROGRESS else MAX_CAMPAIGN_BYTES


# --- encoding ---------------------------------------------------------------------


## Checks `payload` against the schema of `kind` and builds the file text. Data that
## would not load again is refused here, so a save never writes what it cannot read.
func encode(kind: StringName, payload: Dictionary) -> Encoded:
	var out := Encoded.new()
	if not _schemas.has(kind):
		out.error = "unknown save kind '%s'" % kind
		return out
	var plain: Dictionary = plain_data(payload)
	var problem := HllSchema.validate(plain, _schemas[kind])
	if not problem.is_empty():
		out.error = "payload does not fit its schema: %s" % problem
		return out
	var body := JSON.stringify(plain, "", true)
	var envelope := {
		"format": FORMAT,
		"version": version_for(kind),
		"kind": String(kind),
		"sha256": body.sha256_text(),
		"payload": body,
	}
	out.text = JSON.stringify(envelope, "", true)
	if out.text.to_utf8_buffer().size() > max_bytes(kind):
		out.text = ""
		out.error = "save would be larger than %d bytes" % max_bytes(kind)
	return out


# --- decoding ---------------------------------------------------------------------


func decode(raw: PackedByteArray, kind: StringName) -> Loaded:
	var out := Loaded.new()
	out.kind = kind
	if not _schemas.has(kind):
		return _fail(out, Status.INVALID, "unknown save kind '%s'" % kind)
	var data: Variant = _parse_file(raw, kind, out)
	if data == null:
		return out
	var opened: Variant = (
		_open_envelope(data, kind, out)
		if (data as Dictionary).has("format")
		else _open_legacy(data, kind, out)
	)
	if opened == null:
		return out
	var upgraded: Variant = _upgrade(opened, out, kind)
	if upgraded == null:
		return out
	var payload: Dictionary = upgraded
	var problem := HllSchema.validate(payload, _schemas[kind])
	if not problem.is_empty():
		return _fail(out, Status.INVALID, problem)
	out.payload = revive(payload)
	return out


## The file as a JSON object, or null after filling in the failure.
func _parse_file(raw: PackedByteArray, kind: StringName, out: Loaded) -> Variant:
	var problem := {}
	var json := JSON.new()
	if raw.size() > max_bytes(kind):
		problem = _problem(Status.TOO_LARGE, "file is larger than %d bytes" % max_bytes(kind))
	elif raw.is_empty():
		problem = _problem(Status.CORRUPT, "file is empty")
	elif not _looks_like_an_object(raw):
		problem = _problem(Status.CORRUPT, "file is not a JSON object")
	elif not is_utf8(raw) or raw.get_string_from_utf8().is_empty():
		problem = _problem(Status.CORRUPT, "file is not text")
	elif json.parse(raw.get_string_from_utf8()) != OK or not json.data is Dictionary:
		problem = _problem(Status.CORRUPT, "file is not a JSON object")
	if not problem.is_empty():
		_fail(out, problem["status"], problem["message"])
		return null
	return json.data


## Runs the migrations from the file's version to the current one. Returns the upgraded
## payload, or null after filling in the failure.
func _upgrade(payload: Dictionary, out: Loaded, kind: StringName) -> Variant:
	var version := out.version
	var steps: Dictionary = _player_migrations if kind == KIND_PLAYER else _migrations
	while version < version_for(kind):
		var step: Variant = steps.get(version)
		if not step is Callable or not (step as Callable).is_valid():
			_fail(out, Status.UNSUPPORTED, "no way to upgrade from version %d" % version)
			return null
		var upgraded: Variant = (step as Callable).call(payload.duplicate(true))
		if not upgraded is Dictionary:
			_fail(out, Status.CORRUPT, "upgrading from version %d failed" % version)
			return null
		payload = upgraded
		version += 1
		out.migrated = true
	return payload


static func _problem(status: Status, message: String) -> Dictionary:
	return {"status": status, "message": message}


## What is wrong with an envelope's format, version and kind, or {}. Records the version.
func _envelope_problem(data: Dictionary, kind: StringName, out: Loaded) -> Dictionary:
	var version: Variant = _whole(data.get("version"))
	var found_kind: Variant = data.get("kind")
	if version is int:
		out.version = version
	var problem := {}
	if not data["format"] is String or data["format"] != FORMAT:
		problem = _problem(Status.CORRUPT, "not a Hell Let Loose save")
	elif not version is int:
		problem = _problem(Status.CORRUPT, "version is missing")
	# Campaign and player files version independently, so a file of the other kind is
	# named as such before its version is compared with this kind's.
	elif found_kind is String and StringName(found_kind as String) != kind:
		problem = _problem(
			Status.WRONG_KIND, "this is a %s save, not a %s save" % [found_kind, kind]
		)
	elif version > version_for(kind):
		problem = _problem(
			Status.UNSUPPORTED, "saved by a newer version of the game (%d)" % version
		)
	elif version < _oldest_for(kind):
		problem = _problem(Status.UNSUPPORTED, "save version %d is not known" % version)
	elif not found_kind is String:
		problem = _problem(Status.CORRUPT, "kind is missing")
	return problem


## What is wrong with an envelope's payload and checksum, or {}.
func _checksum_problem(data: Dictionary) -> Dictionary:
	var body: Variant = data.get("payload")
	var sum: Variant = data.get("sha256")
	if not body is String or not sum is String:
		return _problem(Status.CORRUPT, "payload or checksum is missing")
	if (body as String).sha256_text() != (sum as String).to_lower():
		return _problem(Status.CORRUPT, "checksum does not match")
	return {}


## Returns the payload dictionary of a version-2-style file, or null after filling
## in the failure.
func _open_envelope(data: Dictionary, kind: StringName, out: Loaded) -> Variant:
	var problem := _envelope_problem(data, kind, out)
	if problem.is_empty():
		problem = _checksum_problem(data)
	if not problem.is_empty():
		_fail(out, problem["status"], problem["message"])
		return null
	var body: String = data["payload"]
	var inner := JSON.new()
	if inner.parse(body) != OK or not inner.data is Dictionary:
		_fail(out, Status.CORRUPT, "payload is not a JSON object")
		return null
	return inner.data


## A version 1 file: no envelope, only campaign saves existed.
func _open_legacy(data: Dictionary, kind: StringName, out: Loaded) -> Variant:
	var version: Variant = _whole(data.get("version"))
	if not version is int:
		_fail(out, Status.CORRUPT, "not a Hell Let Loose save")
		return null
	out.version = version
	if version > current_version:
		_fail(out, Status.UNSUPPORTED, "saved by a newer version of the game (%d)" % version)
		return null
	if version != 1:
		_fail(out, Status.CORRUPT, "not a Hell Let Loose save")
		return null
	if kind != KIND_CAMPAIGN:
		_fail(out, Status.WRONG_KIND, "this is a campaign save, not a %s save" % kind)
		return null
	var payload := data.duplicate()
	payload.erase("version")
	return payload


func _fail(out: Loaded, status: Status, message: String) -> Loaded:
	out.status = status
	out.message = message
	out.payload = {}
	return out


# --- migrations -------------------------------------------------------------------


## Version 2 added the item ledger to campaign saves.
static func _migrate_v1_to_v2(payload: Dictionary) -> Variant:
	if not payload.has("campaign"):
		return null
	payload["items"] = {"items": {}}
	return payload


## Version 3 added the household (needs, suspicion, powers, escape state) and the story
## journal (objectives, clues, narration told, the storylet waiting for a choice). An older
## save has neither, so it gets the household of a game that has not started (the game
## starts a new household when it cannot match it to the party, see
## HllHouseholdEngine.restore) and the journal of a story not yet told. Campaign qualities
## and the journal it already has are untouched.
static func _migrate_v2_to_v3(payload: Dictionary) -> Variant:
	if not payload.has("campaign"):
		return null
	payload["household"] = HllHouseholdEngine.fresh_save()
	payload["story"] = {"version": 1, "objectives": {}, "clues": [], "narrated": []}
	return payload


## Version 4 added rewards and generations: the `progression` section (campaign balances,
## owned upgrades, paid reward ids), the `legacy` section (generation, aging stages,
## archives, heirlooms) and the `chronicle` (why each memory exists). An older save has
## earned none of it, so it gets the empty sections of a first generation. Everything it
## already holds is untouched. Files of other kinds (a player file) carry no campaign data
## and are never migrated by this step (player files have their own chain).
static func _migrate_v3_to_v4(payload: Dictionary) -> Variant:
	if not payload.has("campaign"):
		return payload
	payload["progression"] = HllCampaignProgress.empty_dict()
	payload["legacy"] = HllLegacy.empty_dict()
	payload["chronicle"] = HllMemoryBook.empty_dict()
	return payload


## Version 5 added the sections of the life, world and battle layers in one step (D230).
## Life (D222): `stages` (stage starts, verb history, the elders of an earlier generation),
## `social` (keepsakes, trust, mentors, story tokens) and `gear` (the generated items,
## ingredients, recipes). The household's ledger of things keeps the key `items`, so the item
## generator's section is `gear`. An older save has earned none of it, so it gets the empty
## sections of the generation its legacy names. A character stage that an older build wrote as
## a name (infancy, toddlerhood, childhood, adolescence, adulthood) is turned into the stage's
## index, and stage ids that had other names are the five of HllStageNames. World (D210):
## `variety`, `world` and `reputation`, from HllWorldSections. Battle (D203): `sequences`,
## `bosses` and `effects`, from HllBattleSections.
## Everything the save already holds is untouched, and a section it already has is kept.
static func _migrate_v4_to_v5(payload: Dictionary) -> Variant:
	if not payload.has("campaign"):
		return payload
	var generation := 1
	var legacy: Variant = payload.get("legacy")
	if legacy is Dictionary:
		generation = maxi(int((legacy as Dictionary).get("generation", 1)), 1)
		HllStageNames.migrate_legacy(legacy as Dictionary)
	var stages := HllStageBook.empty_dict()
	var social := HllSocialState.empty_dict()
	social["generation"] = generation
	var gear := HllItemSection.empty_dict()
	gear["generation"] = generation
	payload["stages"] = stages
	payload["social"] = social
	payload["gear"] = gear
	HllWorldSections.fill(payload)
	HllBattleSections.add_defaults(payload)
	return payload


## Version 4 player files hold a `look` (part ids and colour indices) in place of the
## `onesie` and `skin` numbers. The old numbers become the clothing and skin colours of a
## look with the default parts, wrapped into their palettes as they always were when drawn.
static func _migrate_player_v3_to_v4(payload: Dictionary) -> Variant:
	if not HllSchema.validate(payload, _player_v3_schema()).is_empty():
		return null
	return {
		"name": payload["name"],
		"look": HllLook.from_legacy(payload["onesie"], payload["skin"]).to_wire(),
		"unlocked": payload["unlocked"],
	}


# --- schemas ----------------------------------------------------------------------


## What a version 3 player payload had to be. Checked before it is migrated, so a damaged
## old file is refused and not turned into a default look.
static func _player_v3_schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["name", "onesie", "skin", "unlocked"],
		"fields":
		{
			"name": {"type": "string", "min": 1, "max": 24},
			"onesie": {"type": "int", "min": 0, "max": 15},
			"skin": {"type": "int", "min": 0, "max": 15},
			"unlocked":
			{"type": "array", "max": 256, "items": {"type": "string", "pattern": ID_PATTERN}},
		},
	}


static func campaign_schema() -> Dictionary:
	var id_text := {"type": "string", "max": 64}
	var memory := {
		"type": "dict",
		"strict": true,
		"required": ["entries"],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"used_today": {"type": "array", "max": 512, "items": id_text},
			"entries":
			{
				"type": "dict",
				"max": 512,
				"key_max": 64,
				"values":
				{
					"type": "dict",
					"strict": true,
					"required": ["strength"],
					"fields":
					{
						"id": id_text,
						"strength": {"type": "number", "min": 0.0, "max": 1.0},
						"last_used_day": {"type": "int", "min": 0, "max": MAX_DAY},
					},
				},
			},
		},
	}
	var journal_entry := {
		"type": "dict",
		"strict": true,
		"required": ["day", "kind", "id"],
		"fields":
		{
			"day": {"type": "int", "min": 0, "max": MAX_DAY},
			"kind": {"type": "string", "max": 32},
			"id": id_text,
			"data": {"type": "dict", "max": 64, "key_max": 64, "values": {"type": "value"}},
		},
	}
	var fields := {
		"campaign":
		{
			"type": "dict",
			"strict": true,
			"required": ["qualities", "journal", "rng_seed", "day_index"],
			"fields":
			{
				"version": {"type": "int", "min": 0, "max": 1000},
				"qualities":
				{"type": "dict", "max": 1024, "key_max": 64, "values": {"type": "value"}},
				"journal": {"type": "array", "max": 4096, "items": journal_entry},
				"rng_seed": {"type": "int", "min": -9007199254740991, "max": 9007199254740991},
				"day_index": {"type": "int", "min": 0, "max": MAX_DAY},
			},
		},
		"memory": memory,
		"habits": memory,
		"household": HllHouseholdEngine.save_schema(),
		"story": HllStoryJournal.schema(),
		"progression": HllCampaignProgress.schema(),
		"legacy": HllLegacy.schema(),
		"chronicle": HllMemoryBook.schema(),
		"items":
		{
			"type": "dict",
			"strict": true,
			"required": ["items"],
			"fields":
			{
				"items":
				{
					"type": "dict",
					"max": HllItemLedger.MAX_ITEMS,
					"key_max": 64,
					"values":
					{
						"type": "dict",
						"strict": true,
						"required": ["kind", "place"],
						"fields":
						{
							"kind": {"type": "string", "pattern": ID_PATTERN},
							"place": {"type": "string", "max": 80},
						},
					},
				},
			},
		},
	}
	# The sections of the life (D222), world (D210) and battle (D203) layers join here, each from
	# the class that owns it.
	fields["stages"] = HllStageBook.schema()
	fields["social"] = HllSocialState.schema()
	fields["gear"] = HllItemSection.schema()
	fields.merge(HllWorldSections.specs())
	fields.merge(HllBattleSections.schema_fields())
	var required: Array[String] = [
		"campaign",
		"memory",
		"habits",
		"items",
		"household",
		"story",
		"progression",
		"legacy",
		"chronicle",
	]
	required.append_array(["stages", "social", "gear"])
	required.append_array(HllWorldSections.KEYS)
	required.append_array(HllBattleSections.required_names())
	return {"type": "dict", "strict": true, "required": required, "fields": fields}


static func player_schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["name", "look", "unlocked"],
		"fields":
		{
			"name": {"type": "string", "min": 1, "max": 24},
			"look": HllLook.wire_spec(),
			"unlocked":
			{
				"type": "array",
				"max": 256,
				"items": {"type": "string", "pattern": ID_PATTERN},
			},
		},
	}


# --- plain data -------------------------------------------------------------------


## JSON cannot hold StringNames or non-text keys. Everything becomes plain text and
## numbers; values with no JSON form are kept as they are so the schema refuses them.
static func plain_data(value: Variant) -> Variant:
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			out[str(key)] = plain_data(value[key])
		return out
	if value is Array:
		var list: Array = []
		for item: Variant in value:
			list.append(plain_data(item))
		return list
	if value is StringName:
		return String(value)
	return value


## JSON returns every number as a float. Whole numbers go back to int.
static func revive(value: Variant) -> Variant:
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			out[key] = revive(value[key])
		return out
	if value is Array:
		var list: Array = []
		for item: Variant in value:
			list.append(revive(item))
		return list
	if value is float and is_finite(value) and value == floorf(value) and absf(value) < 1.0e9:
		return int(value)
	return value


## A cheap check before the bytes are turned into text: the first and last byte that is
## not white space must be the braces of a JSON object.
## True when the bytes are well-formed UTF-8: no overlong forms, no surrogates, nothing past
## U+10FFFF.
## Checked before the engine decodes the text, so a damaged file is refused quietly instead of
## the decoder logging an error for every bad byte.
static func is_utf8(raw: PackedByteArray) -> bool:
	var i := 0
	var size := raw.size()
	while i < size:
		var lead := raw[i]
		if lead < 0x80:
			i += 1
			continue
		var extra := 0
		var low := 0x80
		var high := 0xbf
		if lead >= 0xc2 and lead <= 0xdf:
			extra = 1
		elif lead >= 0xe0 and lead <= 0xef:
			extra = 2
			low = 0xa0 if lead == 0xe0 else 0x80
			high = 0x9f if lead == 0xed else 0xbf
		elif lead >= 0xf0 and lead <= 0xf4:
			extra = 3
			low = 0x90 if lead == 0xf0 else 0x80
			high = 0x8f if lead == 0xf4 else 0xbf
		else:
			return false
		if i + extra >= size:
			return false
		if raw[i + 1] < low or raw[i + 1] > high:
			return false
		for k in range(2, extra + 1):
			if raw[i + k] < 0x80 or raw[i + k] > 0xbf:
				return false
		i += extra + 1
	return true


static func _looks_like_an_object(raw: PackedByteArray) -> bool:
	var first := 0
	while first < raw.size() and raw[first] in [0x20, 0x09, 0x0a, 0x0d]:
		first += 1
	var last := raw.size() - 1
	while last > first and raw[last] in [0x20, 0x09, 0x0a, 0x0d]:
		last -= 1
	return first < last and raw[first] == 0x7b and raw[last] == 0x7d


static func _whole(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floorf(value) and absf(value) < 1.0e9:
		return int(value)
	return value
