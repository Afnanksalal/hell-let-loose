# Items: gear, skills, cosmetics and crafting

This document describes the item system of workstream W4. The accepted choices are D140 to D149 in the [decision register](../../decisions/register.md). Numbers in the data are drafts for playtest.

## Parts and generation

Every part is a Resource under `game/data/items/`, loaded through `HllRegistry` kinds that start with `item_`. A part has an id, a name and flavour text (both localized), a stage range from baby (0) to adult (4), an optional unlock id and tags.

| Kind | Folder | Shipped |
| --- | --- | --- |
| Gear base | `gear` | 42 |
| Skill | `skills` | 41 |
| Cosmetic | `cosmetics` | 61 |
| Affix (prefix or suffix) | `affixes` | 57 |
| Rarity tier | `rarities` | 5 |
| Ingredient | `ingredients` | 44 |
| Recipe | `recipes` | 49 |

`HllItemGenerator` builds one item from a base, a rarity and up to four affixes. It is deterministic from the seed, the spec, the unlock state and the novelty history. The name comes from the templates in `naming.json`; no name repeats within a save. The flavour text is the base line, one line per affix and a closing line with generated details.

## Crafting

The player picks a table verb and up to four household things. A match makes the result and writes the recipe in the book. A miss costs nothing and gives a funny line. After several different misses the table hints at a recipe the character could make now. All checks run on the host (`HllItemHost`).

## Progression links

- A reward that `HllCampaignProgress` pays once drops ingredients and maybe an item, once (`HllItemGrants`).
- A mystery crate costs toy parts.
- Sticker cosmetics are bought through `HllPersonalProgress` (`HllItemShop`).
- On a generation change only cosmetics carry, as heirlooms marked with the generation they came from (`HllItemSection.next_generation`).

## Interfaces to other workstreams

- Unlocks: `HllItemUnlocks` adapts `is_unlocked(id)` and `grant(id, cause)` of `HllUnlocks`. `HllItemCatalog.unlock_ids` lists the ids the items ask for.
- Novelty: `HllItemNovelty` adapts `score(kind, key)` and `mark(kind, key)` of `HllNovelty`.
- Save: the campaign section `items` (`HllItemSection`) has a schema, a default and a checker. The integrator adds it with the version bump.
