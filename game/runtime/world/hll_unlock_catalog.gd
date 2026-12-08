class_name HllUnlockCatalog
extends RefCounted
## The one list of unlock ids (D232). The campaign has a single HllUnlocks (the world's), and
## every system that gates content by an unlock id or opens one goes through it. This class
## says which ids exist and who can open each:
##
## - the discovery tree (HllUnlockRule resources): the id of every rule;
## - the house: `room_<room>` for every room of the floor plan, granted when a baby walks in
##   (the parents' bedroom is `room_parents_bedroom`);
## - the bosses: `beat_<boss>` for every authored boss, granted when the party wins;
## - trust: `gate_<gate>` for every trust gate, granted when the gate opens;
## - keepsakes: `callback_<scene>` for every callback scene a keepsake can open.
##
## Bosses, boss parts, items and discovery rules name the ids they need. `problems` lists
## every needed id nobody can open, so the content check refuses content that could never
## be reached.

const ROOM_CAUSE: String = "entered_room"
## Household rooms whose unlock id is not `room_<room>`.
const ROOM_IDS: Dictionary = {&"bedroom": &"room_parents_bedroom"}


## The unlock id a baby opens by walking into `room` (an HllHouseholdTuning room id).
static func room_unlock(room: StringName) -> StringName:
	return ROOM_IDS.get(room, StringName("room_%s" % room))


## The unlock id the party opens by beating `boss_id`.
static func boss_unlock(boss_id: StringName) -> StringName:
	return StringName("beat_%s" % boss_id)


## Every id something can open, mapped to what opens it.
static func grantable(registry: HllRegistry = null) -> Dictionary:
	var reg := registry if registry != null else HllContent.shared()
	var out: Dictionary = {}
	for id in reg.ids(HllWorldContent.KIND_UNLOCK):
		out[id] = "the discovery tree"
	for room in HllHouseLayout.FLOOR_ROOMS:
		out[room_unlock(room)] = "walking into the %s" % room
	for boss_id in HllBossData.boss_ids(reg):
		out[boss_unlock(boss_id)] = "beating %s" % boss_id
	var social := HllSocialData.load_default()
	for type_id: Variant in social.trust["types"]:
		for gate: Dictionary in (social.trust["types"][type_id] as Dictionary)["gates"]:
			out[StringName("gate_%s" % gate["id"])] = "the %s trust gate" % gate["id"]
	for callback: Dictionary in social.keepsakes["callbacks"]:
		var scene := StringName(String(callback["id"]))
		out[HllKeepsakes.unlock_id(scene)] = "a keepsake"
	return out


## Every id some content needs, mapped to the first thing that needs it.
static func referenced(registry: HllRegistry = null) -> Dictionary:
	var reg := registry if registry != null else HllContent.shared()
	var out: Dictionary = {}
	for boss_id in HllBossData.boss_ids(reg):
		_need(out, HllBossData.boss(boss_id, reg).unlock_id, "boss %s" % boss_id)
	for part_id in reg.ids(HllBossData.KIND_PART):
		var part := reg.get_resource(HllBossData.KIND_PART, part_id) as HllBossPart
		if part != null:
			_need(out, part.unlock_id, "boss part %s" % part_id)
	for unlock_id in HllItemCatalog.shared().unlock_ids():
		_need(out, unlock_id, "an item")
	for rule_id in reg.ids(HllWorldContent.KIND_UNLOCK):
		var rule := reg.get_resource(HllWorldContent.KIND_UNLOCK, rule_id) as HllUnlockRule
		for required in rule.requires:
			_need(out, required, "discovery %s" % rule_id)
	return out


## One line for every needed id that nothing can open. Empty when every gate can open.
static func problems(registry: HllRegistry = null) -> Array[String]:
	var can := grantable(registry)
	var needed := referenced(registry)
	var ids: Array = needed.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return String(a) < String(b))
	var out: Array[String] = []
	for id: Variant in ids:
		if not can.has(id):
			out.append("unlock %s (needed by %s) can never be granted" % [id, needed[id]])
	return out


static func _need(out: Dictionary, id: StringName, who: String) -> void:
	if id != &"" and not out.has(id):
		out[id] = who
