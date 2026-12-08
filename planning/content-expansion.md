# Content and variety expansion

Owner direction recorded 2026-12-06. This resolves D088 and D089 and starts wave 5. Same quality bar as [engine-expansion.md](engine-expansion.md). Art stays simple and swappable.

## Owner decisions

### D088 resolved: ending and generations

- The ending is earned by actions, not picked from a menu. Several endings come from what the party actually did over the campaign: reputation, trust, relationships, boss outcomes, chaos caused, secrets found. Endings are not ranked as "good" or "bad", and each one is funny.
- The next generation is played inside this game.
- Old babies grow into the adults (the parents and neighbors) of the next generation. Each season they slowly fade as active characters, but their memory stays in the world.
- Only cosmetics carry over. Generational cosmetics are heirlooms passed down, marked with the generation they came from.

### D089 resolved: stages, numbers and systems

- Every age stage ships: baby, toddler, kid, teen, adult.
- How long a stage lasts depends on play progress (milestones, memories, story), not a fixed day count. Each stage has its own pacing curve. The teen stage is a deliberate slow burn.
- Gear, skills and cosmetics come from a large, varied, funny catalogue with rarity and stage limits.
- Daily activity shapes skills. Example: a baby that drinks a lot of milk during the day gets diarrhea at night and can throw dirty diapers at ghosts. Every such rule is data with a clear cause, a duration and a counterplay.
- These systems ship fully: keepsakes, mentors, story tokens, trust.

### Variety

- Fights use many different sequence types, not only the rhythm lanes. Every fight minigame reports a bounded score to the authoritative engine.
- There are several bosses, each with its own phases, mechanic and comedy.
- Nothing should feel repeated. This covers story, dialog, narration and the day cycle. The goal is unique, interactive and very funny play.

## Wave 5 workstreams

| ID | Area | Owns |
| --- | --- | --- |
| V1 | Fight sequences and bosses | `game/runtime/battle/sequences/`, `game/scenes/battle/`, `game/data/bosses/`, `tests/battle/` |
| V2 | Daily activity to skills, gear and cosmetics catalogue | `game/runtime/household/` behavior rules, `game/data/skills/`, `game/data/gear/`, `game/data/cosmetics/`, `tests/skills/` |
| V3 | Life stages, generations, keepsakes, mentors, trust and tokens | `game/runtime/progression/`, `game/runtime/memory/`, `game/data/aging/`, `game/data/progression/`, `tests/progression/` |
| V4 | Story variety, endings, narration, anti-repetition | `game/runtime/story/`, `game/data/story/`, `tests/story/` |

## Shared rules

- **Anti-repetition:** content never repeats a line, event or modifier until its pool is used up. The system remembers what each save has already seen.
- **Comedy:** humor stays playful and kid-safe in tone, with gross-out and slapstick allowed. No real brands or real people.
- **Data:** all content is data loaded through `HllRegistry` with localization keys. A smoke test validates it.
- **Testing:** every system is deterministic from seed and state, the host validates every request, and every system has seeded property tests.

## Progressive engine (owner direction, 2026-12-06)

The game grows like a sandbox. Play unlocks new systems, places, recipes and threats. Content is built from parts by seeded generators, so two campaigns and two days never play the same.

- **Discovery tree:** verbs, rooms, neighborhood areas, crafting recipes, fight types and bosses unlock from what the party did. No unlock comes from day count alone.
- **Generators over lists:** days, events, dialog lines, items, enemies and boss variants are built from parts by seeded grammars and recipes. Authored pieces are seeds, not the whole pool.
- **Novelty budget:** a per-save history scores how fresh each pick is. Generators prefer unseen combinations. A test measures that 100 seeded days have no repeated day plan or line.
- **Escalation:** the world reacts to the party's history. Neighbors remember, threats adapt to favorite tactics, and the house changes over generations.

## Wave 5 split (replaces the four-row table above)

| ID | Area | Owns |
| --- | --- | --- |
| W1 | Fight sequence framework and 6+ minigame types | `game/runtime/battle/sequences/`, `tests/battle/sequences/` |
| W2 | Bosses and enemy generator | `game/data/bosses/`, `game/runtime/battle/bosses/`, `tests/battle/bosses/` |
| W3 | Daily activity to body states and skills | `game/runtime/household/effects/`, `game/data/effects/`, `tests/effects/` |
| W4 | Item generator: gear, skills, cosmetics, crafting | `game/runtime/items/`, `game/data/items/`, `tests/items/` |
| W5 | Life stages, dynamic pacing, generation handoff, fading adults | `game/runtime/progression/stages/`, `game/data/aging/`, `tests/progression/stages/` |
| W6 | Keepsakes, mentors, trust, story tokens | `game/runtime/progression/social/`, `game/data/social/`, `tests/progression/social/` |
| W7 | Action-driven endings and reputation | `game/runtime/story/endings/`, `game/data/story/endings/`, `tests/story/endings/` |
| W8 | Variety engine: novelty history, dialog and narration grammar | `game/runtime/variety/`, `game/data/lines/`, `tests/variety/` |
| W9 | World and day generator, discovery tree, world memory | `game/runtime/world/`, `game/data/world/`, `tests/world/` |

### Shared interfaces (fixed before work starts)

- **`HllFightSequence`** (W1) exposes `id`, `setup(seed, difficulty, party)`, `input(event)` and `finish() -> {score: 0..1, events}`. Bosses (W2) pick sequences by id.
- **`HllNovelty`** (W8) exposes `score(kind, key) -> float` and `mark(kind, key)`. The novelty history is saved in a campaign section `variety`. Every generator calls it.
- **`HllUnlocks`** (W9) exposes `is_unlocked(id)` and `grant(id, cause)`. The unlock list is saved in a campaign section `world`. Other workers gate content by unlock id.
- **Save sections:** each worker adds one campaign section. The integrator makes one version bump.
