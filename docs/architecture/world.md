# World, discovery and day generation

The progressive layer lives in `game/runtime/world/`. Decisions D190 to D195 record the choices. The host owns the only writable copy; clients only ask.

## Pieces

| Class | Job |
| --- | --- |
| `HllUnlocks` | The shared gate. `is_unlocked(id)` and `grant(id, cause)`. Each unlock keeps its cause, day and order. |
| `HllDiscoveryTree` | Counts events (`record`) and opens every `HllUnlockRule` whose count and prerequisites are met. Produces "You discovered X because Y." |
| `HllDayGenerator` | Builds a day plan from `HllDayPart` resources, scored through `HllNoveltyPort`. |
| `HllNoveltyPort` | Adapter to the shared `HllNovelty` (`score(kind, key)`, `mark(kind, key)`), with local counts when no backend is set. |
| `HllWorldMemory` | Neighbours who remember, and the house's marks, repairs and heirlooms across generations. |
| `HllWorld` | Holds all of the above, answers client requests and saves the `world` section. |
| `HllWorldHooks` | Turns household verbs and night outcomes into events and starts a day when the phase machine enters DAY. |
| `HllWorldContent` | Registry kinds `unlock` and `day_part`, and the validation a registry cannot do. |

## Discovery

A rule is `starting` or names an `event` and a `count`, plus optional `requires`. Time never opens one: validation refuses a rule with no event. Categories are room, area, verb, recipe, fight and boss, and an id starts with its category (`room_attic`, `boss_vacuum`). Only events some rule names are counted, so unknown events are refused.

Systems gate content with `unlocks.is_unlocked(&"fight_aim")`. A day part may carry `requires_unlock`, so visitors from the street appear only once the street is open.

## Day plans

A plan holds a weather, parent mood and schedule, one or two visitors, house changes, a special event, a holiday on its calendar day, modifiers, an incident (culprit, deed, fallout) and an optional neighbour. Parts carry `tags` and `avoid_tags` so a storm never meets a picnic, and numeric `effects` that the plan sums for other systems.

Eight candidates are built from seeded rolls. A candidate whose key the save already used is refused. Of the rest, the one with the freshest parts wins. `begin_day(day)` is idempotent and refuses days before the current plan.

## World memory

Neighbours are created by visits, named from a first name, a last name and a trait part. `remember_deed` stores a weighted memory and moves the opinion. Returning neighbours mention their strongest memory. At the end of a generation opinions cool, memory weights halve (never to zero), and neighbours retire after three generations but stay remembered. The house keeps its marks. A repair (needs `verb_fix_things`) leaves a scar. Heirlooms record the generation they came from.

## Saving

`HllWorld.to_dict()` is the campaign section `world`. `HllWorld.schema()` checks it, `HllWorld.default_section()` starts a new campaign, and `HllWorld.from_dict(registry, data)` never fails: damaged data gives a fresh world and a `load_error`. The integrator adds the section to the campaign schema and the version bump.

## Adding content

Add a `.tres` file under `game/data/world/unlocks/` or `game/data/world/parts/`, with an id that matches the file name and starts with its category or slot. Regenerate `game/data/locale/en.json` with `HllContent.base_catalogue_json`, and run the smoke test, which validates the content.

## In the live game

`HllWorldFront` (`game/runtime/game/`) runs the world on the authority (D210 to D217). The world uses the game's shared `HllNovelty` through `HllNoveltyPort.backend`. `HllWorldHooks` is bound to the game's phase machine and fed by accepted household verbs, night outcomes and clean dawn returns. Each day's plan drives the household (suspicion and rest), the `world_*` storylets, the journal and the day banner. The `world` section is saved with `variety` and `reputation` in campaign save version 5 and in checkpoints. The house's marks and heirlooms are in `HllHouseMemory` (`memory.house`).

The visiting neighbour (`HllVisitor`, D243) keeps its mood and line in the optional `visitor` field of the `world` section (D261), so a day resumed halfway shows them as they were. A save without the field gives a calm neighbour.
