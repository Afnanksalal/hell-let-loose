class_name HllItemSection
extends RefCounted
## The item system's campaign section, `items` (D147): the items the household owns, the
## ingredient stacks, the recipes found, the combinations tried, the names already used, the
## novelty history and the ids of the rewards already turned into drops. It has a schema, a
## default, `to_dict` and `from_dict`, and a checker that compares a saved section with the
## catalogue (`problem_with`). The integrator adds it to the campaign payload with the
## version bump; nothing here touches the save codec.
##
## Only cosmetics outlive a generation (D146). `next_generation` builds the next section
## from this one: the cosmetics come along as heirlooms marked with the generation they came
## from, and so do the used names and the novelty history, so no name repeats within one
## save. Items, ingredients, recipes and paid reward ids start fresh.

const SAVE_VERSION: int = 1
const HARD_MAX_ITEMS: int = 512
const HARD_MAX_NAMES: int = 8192
const MAX_GENERATION: int = 9999
## How many skills may be equipped at once (owner default, D228).
const SKILL_SLOTS: int = 3

var tables: HllItemTables
var seed_value: int = 1
var generation: int = 1
var serial: int = 0
var items: Array[HllGeneratedItem] = []
var ingredients: Dictionary = {}
var recipes: Array[StringName] = []
var tried: Dictionary = {}
var names: Array[String] = []
var seen: Dictionary = {}
var claimed: Array[String] = []
var crafts: int = 0
var dud_streak: int = 0
## The uids of the skills the household's babies have equipped, at most SKILL_SLOTS (D228).
var equipped: Array[String] = []

var _name_set: Dictionary = {}
var _claimed_set: Dictionary = {}


func _init(p_tables: HllItemTables = null) -> void:
	tables = p_tables if p_tables != null else HllItemTables.shared()


# --- items -------------------------------------------------------------------------


func item(uid: String) -> HllGeneratedItem:
	for entry in items:
		if entry.uid == uid:
			return entry
	return null


func has_item(uid: String) -> bool:
	return item(uid) != null


func items_of_kind(kind: StringName) -> Array[HllGeneratedItem]:
	var out: Array[HllGeneratedItem] = []
	for entry in items:
		if entry.kind == kind:
			out.append(entry)
	return out


func heirlooms() -> Array[HllGeneratedItem]:
	var out: Array[HllGeneratedItem] = []
	for entry in items:
		if entry.is_heirloom():
			out.append(entry)
	return out


## True when the household owns an item made from this base.
func owns_base(kind: StringName, base: StringName) -> bool:
	for entry in items:
		if entry.kind == kind and entry.base == base:
			return true
	return false


func can_add_item() -> bool:
	return items.size() < tables.limit("max_items")


## Stores a new item: gives it its uid and records its name. Refuses (and changes nothing)
## when the section is full, the name is already used, or the item does not fit the schema.
func add_item(entry: HllGeneratedItem) -> bool:
	if not can_add_item() or _name_set.has(entry.display_name.to_lower()):
		return false
	var made := entry.duplicate_item()
	made.uid = "g%di%d" % [generation, serial + 1]
	if not HllSchema.validate(made.to_dict(), HllGeneratedItem.schema()).is_empty():
		return false
	serial += 1
	entry.uid = made.uid
	items.append(entry)
	_record_name(entry.display_name)
	return true


## Removes an item. A name stays used: nothing in the save may take it again.
func remove_item(uid: String) -> HllGeneratedItem:
	for i in items.size():
		if items[i].uid == uid:
			var gone := items[i]
			items.remove_at(i)
			equipped.erase(uid)
			return gone
	return null


## The lower-case names the save already has. A copy: changing it changes nothing.
func taken_names() -> Dictionary:
	return _name_set.duplicate()


func has_name(text: String) -> bool:
	return _name_set.has(text.to_lower())


func _record_name(text: String) -> void:
	var lower := text.to_lower()
	if _name_set.has(lower):
		return
	if names.size() >= tables.limit("max_names"):
		_evict_oldest_name()
	names.append(lower)
	_name_set[lower] = true


## When the list of used names is full, the oldest name no item holds is forgotten.
func _evict_oldest_name() -> void:
	var held: Dictionary = {}
	for entry in items:
		held[entry.display_name.to_lower()] = true
	for i in names.size():
		if not held.has(names[i]):
			_name_set.erase(names[i])
			names.remove_at(i)
			return
	_name_set.erase(names[0])
	names.remove_at(0)


# --- ingredients -------------------------------------------------------------------


func ingredient_count(id: StringName) -> int:
	return int(ingredients.get(id, 0))


## Adds up to `amount` and returns how many fitted under the stack cap.
func add_ingredient(id: StringName, amount: int) -> int:
	var room := tables.limit("max_stack") - ingredient_count(id)
	var added := clampi(amount, 0, maxi(room, 0))
	if added > 0:
		ingredients[id] = ingredient_count(id) + added
	return added


## Takes ingredients, id -> amount. Atomic: nothing is taken unless all of it is there.
func take_ingredients(wanted: Dictionary) -> bool:
	for id: StringName in wanted:
		if ingredient_count(id) < int(wanted[id]):
			return false
	for id: StringName in wanted:
		var left := ingredient_count(id) - int(wanted[id])
		if left > 0:
			ingredients[id] = left
		else:
			ingredients.erase(id)
	return true


# --- recipes and claims ------------------------------------------------------------


func knows_recipe(id: StringName) -> bool:
	return recipes.has(id)


## Adds a recipe to the book. Returns true the first time.
func learn_recipe(id: StringName) -> bool:
	if recipes.has(id):
		return false
	recipes.append(id)
	return true


func has_claimed(claim_id: String) -> bool:
	return _claimed_set.has(claim_id)


## Remembers a reward or request id. Returns false when it was already there or the list
## is full.
func claim(claim_id: String) -> bool:
	if _claimed_set.has(claim_id) or claimed.size() >= tables.limit("max_claims"):
		return false
	claimed.append(claim_id)
	_claimed_set[claim_id] = true
	return true


func claims_full() -> bool:
	return claimed.size() >= tables.limit("max_claims")


# --- generations -------------------------------------------------------------------


## The section of the next generation (D146). Only cosmetics carry, each as an heirloom
## marked with the generation it first belonged to. `chosen` limits the carry to those uids
## when it is not empty; at most `max_heirlooms` come along, the strongest first. Used names
## and the novelty history carry too, because they belong to the save, not to the items.
## This section is not changed.
func next_generation(chosen: Array[String] = []) -> HllItemSection:
	var next := HllItemSection.new(tables)
	next.seed_value = seed_value
	next.generation = mini(generation + 1, MAX_GENERATION)
	var pool: Array[HllGeneratedItem] = []
	for entry in items:
		if entry.kind == &"cosmetic" and (chosen.is_empty() or chosen.has(entry.uid)):
			pool.append(entry)
	pool.sort_custom(_stronger_first)
	var room := tables.limit("max_heirlooms")
	for entry in pool:
		if next.items.size() >= room:
			break
		var heir := entry.duplicate_item()
		if heir.heirloom == 0:
			heir.heirloom = entry.generation
		heir.carried = mini(entry.carried + 1, MAX_GENERATION)
		next.items.append(heir)
	for text in names:
		next._record_name(text)
	for entry in next.items:
		next._record_name(entry.display_name)
	next.seen = seen.duplicate()
	return next


static func _stronger_first(a: HllGeneratedItem, b: HllGeneratedItem) -> bool:
	if a.power != b.power:
		return a.power > b.power
	if a.generation != b.generation:
		return a.generation < b.generation
	return a.uid < b.uid


# --- save --------------------------------------------------------------------------


func to_dict() -> Dictionary:
	var stacks: Dictionary = {}
	for id: StringName in ingredients:
		stacks[String(id)] = int(ingredients[id])
	var item_dicts: Array[Dictionary] = []
	for entry in items:
		item_dicts.append(entry.to_dict())
	return {
		"version": SAVE_VERSION,
		"seed": seed_value,
		"generation": generation,
		"serial": serial,
		"items": item_dicts,
		"ingredients": stacks,
		"recipes": recipes.duplicate(),
		"tried": tried.duplicate(),
		"names": names.duplicate(),
		"seen": seen.duplicate(),
		"claimed": claimed.duplicate(),
		"crafts": crafts,
		"dud_streak": dud_streak,
		"equipped": equipped.duplicate(),
	}


## Builds the section from a dictionary that passed `schema` and `problem_with`.
static func from_dict(raw: Dictionary, p_tables: HllItemTables = null) -> HllItemSection:
	var section := HllItemSection.new(p_tables)
	section.seed_value = int(raw["seed"])
	section.generation = int(raw["generation"])
	section.serial = int(raw["serial"])
	for entry: Dictionary in raw["items"]:
		section.items.append(HllGeneratedItem.from_dict(entry))
	for id: String in raw["ingredients"]:
		section.ingredients[StringName(id)] = int(raw["ingredients"][id])
	for id: String in raw["recipes"]:
		section.recipes.append(StringName(id))
	for key: String in raw["tried"]:
		section.tried[key] = int(raw["tried"][key])
	for text: String in raw["names"]:
		section.names.append(text)
		section._name_set[text] = true
	for key: String in raw["seen"]:
		section.seen[key] = int(raw["seen"][key])
	for claim_id: String in raw["claimed"]:
		section.claimed.append(claim_id)
		section._claimed_set[claim_id] = true
	section.crafts = int(raw["crafts"])
	section.dud_streak = int(raw["dud_streak"])
	for uid: String in raw["equipped"]:
		section.equipped.append(uid)
	return section


static func empty_dict() -> Dictionary:
	return HllItemSection.new().to_dict()


static func schema() -> Dictionary:
	var id := {"type": "string", "pattern": HllItemTables.ID_PATTERN}
	var count := {"type": "int", "min": 1, "max": 1000000}
	return {
		"type": "dict",
		"strict": true,
		"required":
		[
			"version",
			"seed",
			"generation",
			"serial",
			"items",
			"ingredients",
			"recipes",
			"tried",
			"names",
			"seen",
			"claimed",
			"crafts",
			"dud_streak",
			"equipped",
		],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"seed": {"type": "int", "min": 0, "max": 2147483647},
			"generation": {"type": "int", "min": 1, "max": MAX_GENERATION},
			"serial": {"type": "int", "min": 0, "max": 999999},
			"items": {"type": "array", "max": HARD_MAX_ITEMS, "items": HllGeneratedItem.schema()},
			"ingredients": {"type": "dict", "max": 256, "key_max": 64, "values": count},
			"recipes": {"type": "array", "max": 256, "items": id},
			"tried": {"type": "dict", "max": 2048, "key_max": 200, "values": count},
			"names":
			{
				"type": "array",
				"max": HARD_MAX_NAMES,
				"items": {"type": "string", "min": 1, "max": HllGeneratedItem.MAX_NAME}
			},
			"seen": {"type": "dict", "max": 4096, "key_max": 100, "values": count},
			"claimed":
			{"type": "array", "max": 4096, "items": {"type": "string", "min": 1, "max": 96}},
			"crafts": {"type": "int", "min": 0, "max": 1000000},
			"dud_streak": {"type": "int", "min": 0, "max": 1000000},
			"equipped":
			{
				"type": "array",
				"max": SKILL_SLOTS,
				"items": {"type": "string", "pattern": HllGeneratedItem.UID_PATTERN},
			},
		},
	}


## What a saved section may hold, checked against the catalogue and the rule tables: "" or
## the first problem. Shape first, then every reference and every rule the host keeps.
static func problem_with(raw: Dictionary, catalog: HllItemCatalog = null) -> String:
	var known := catalog if catalog != null else HllItemCatalog.shared()
	var shape := HllSchema.validate(raw, schema())
	if not shape.is_empty():
		return shape
	var limits := known.tables
	var item_problem := _items_problem(raw, known)
	if not item_problem.is_empty():
		return item_problem
	for id: String in raw["ingredients"]:
		if not known.has_part(HllItemContent.KIND_INGREDIENT, StringName(id)):
			return "unknown ingredient %s" % id
		if int(raw["ingredients"][id]) > limits.limit("max_stack"):
			return "ingredient %s is over the stack cap" % id
	for id: String in raw["recipes"]:
		if not known.has_part(HllItemContent.KIND_RECIPE, StringName(id)):
			return "unknown recipe %s" % id
	if (raw["recipes"] as Array).size() != _distinct(raw["recipes"] as Array):
		return "a recipe is listed twice"
	if (raw["claimed"] as Array).size() != _distinct(raw["claimed"] as Array):
		return "a claim is listed twice"
	var equipped_problem := _equipped_problem(raw)
	if not equipped_problem.is_empty():
		return equipped_problem
	if (raw["claimed"] as Array).size() > limits.limit("max_claims"):
		return "too many claims"
	if (raw["names"] as Array).size() > limits.limit("max_names"):
		return "too many names"
	if (raw["tried"] as Dictionary).size() > limits.limit("max_tried"):
		return "too many tried combinations"
	if (raw["seen"] as Dictionary).size() > limits.limit("max_seen"):
		return "novelty history is too large"
	return ""


static func _items_problem(raw: Dictionary, known: HllItemCatalog) -> String:
	var list: Array = raw["items"]
	if list.size() > known.tables.limit("max_items"):
		return "too many items"
	var uids: Dictionary = {}
	var names_held: Dictionary = {}
	for name_text: String in raw["names"]:
		if name_text != name_text.to_lower() or names_held.has(name_text):
			return "a used name is not lower case or is listed twice"
		names_held[name_text] = true
	var heirlooms := 0
	for entry: Dictionary in list:
		var problem := _item_problem(entry, raw, known)
		if not problem.is_empty():
			return problem
		if uids.has(entry["uid"]):
			return "item %s is listed twice" % entry["uid"]
		uids[entry["uid"]] = true
		if not names_held.has((entry["name"] as String).to_lower()):
			return "item %s has a name the save does not list" % entry["uid"]
		if int(entry["heirloom"]) > 0:
			heirlooms += 1
	if heirlooms > known.tables.limit("max_heirlooms"):
		return "too many heirlooms"
	return ""


static func _item_problem(entry: Dictionary, raw: Dictionary, known: HllItemCatalog) -> String:
	var uid: String = entry["uid"]
	var kind := StringName(entry["kind"] as String)
	if not HllItemCatalog.item_kinds().has(kind):
		return "item %s has an unknown kind" % uid
	var base := known.item_part(kind, StringName(entry["base"] as String))
	if base == null:
		return "item %s has an unknown base" % uid
	if known.rarity(StringName(entry["rarity"] as String)) == null:
		return "item %s has an unknown rarity" % uid
	for affix_id: String in entry["affixes"]:
		if not known.has_part(HllItemContent.KIND_AFFIX, StringName(affix_id)):
			return "item %s has an unknown affix" % uid
	if (entry["affixes"] as Array).size() != _distinct(entry["affixes"] as Array):
		return "item %s repeats an affix" % uid
	var made := int(entry["generation"])
	if made > int(raw["generation"]):
		return "item %s is from a later generation" % uid
	if not uid.begins_with("g%di" % made):
		return "item %s has a uid from another generation" % uid
	if made == int(raw["generation"]) and int(uid.substr(uid.find("i") + 1)) > int(raw["serial"]):
		return "item %s is past the serial counter" % uid
	var heirloom := int(entry["heirloom"])
	if heirloom > 0:
		if kind != &"cosmetic":
			return "only a cosmetic can be an heirloom"
		if heirloom > made or int(entry["carried"]) < 1 or made >= int(raw["generation"]):
			return "item %s has a bad heirloom mark" % uid
	elif int(entry["carried"]) != 0 or made != int(raw["generation"]):
		return "item %s is from an earlier generation without an heirloom mark" % uid
	return ""


static func _equipped_problem(raw: Dictionary) -> String:
	var skills: Dictionary = {}
	for entry: Dictionary in raw["items"]:
		if entry["kind"] == "skill":
			skills[entry["uid"]] = true
	var list: Array = raw["equipped"]
	if list.size() != _distinct(list):
		return "a skill is equipped twice"
	for uid: String in list:
		if not skills.has(uid):
			return "equipped %s is not an owned skill" % uid
	return ""


static func _distinct(list: Array) -> int:
	var seen_values: Dictionary = {}
	for entry: Variant in list:
		seen_values[entry] = true
	return seen_values.size()
