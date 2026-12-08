class_name HllItemFixture
extends RefCounted
## One item system wired for tests: the shipped catalogue, a campaign unlock list and novelty
## history of its own (the world's HllUnlocks and the variety's HllNovelty in the game), a
## section and a generator over all of them.

var catalog: HllItemCatalog
var unlocks: HllUnlocks
var section: HllItemSection
var novelty: HllNovelty
var generator: HllItemGenerator


static func make(seed_value: int = 1, open_everything: bool = true) -> HllItemFixture:
	var fixture := HllItemFixture.new()
	fixture.catalog = HllItemCatalog.shared()
	fixture.unlocks = HllUnlocks.new()
	if open_everything:
		fixture.open_everything()
	fixture.section = HllItemSection.new(fixture.catalog.tables)
	fixture.section.seed_value = seed_value
	fixture.novelty = HllNovelty.new()
	fixture.generator = HllItemGenerator.new(fixture.catalog, fixture.unlocks, fixture.novelty)
	return fixture


func open_everything() -> void:
	for id in catalog.unlock_ids():
		unlocks.grant(id, "test")


## Puts `amount` of every ingredient that can be found into the section.
func stock(amount: int = 5) -> void:
	for entry in catalog.parts_of(HllItemContent.KIND_INGREDIENT):
		section.add_ingredient(entry.id, amount)


## Makes `count` items of a kind and stores them. Returns the stored items.
func roll(kind: StringName, stage: int, count: int) -> Array[HllGeneratedItem]:
	var out: Array[HllGeneratedItem] = []
	for i in count:
		var spec := HllItemSpec.make(
			kind, stage, section.generation, "crate:%d" % (section.serial + 1)
		)
		var made := generator.generate(
			HllItemSeed.derive(section.seed_value, "test:%d" % section.serial),
			spec,
			section.taken_names()
		)
		if made != null and section.add_item(made):
			out.append(made)
	return out
