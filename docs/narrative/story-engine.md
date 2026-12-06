# Story engine

This page describes how storylets are authored and selected. The host-side engine that offers them, the journal, the validator, narration and the save format are in the [story engine architecture](../architecture/story-engine.md).

The plot has no fixed order (D004). Authored pieces called storylets sit in a pool. What the players do during the day changes campaign state, and state decides which storylets can fire at bedtime, at night and the next morning.

## Parts

| Part | File | Job |
| --- | --- | --- |
| Storylet | `game/runtime/story/hll_storylet.gd` | A `Resource` with conditions, text and choices. Also holds the pure condition evaluator and effect applier. |
| Selector | `game/runtime/story/hll_story_selector.gd` | Filters, ranks and picks a storylet. Applies a choice and logs it. |
| Narrator | `game/runtime/story/hll_narrator.gd` | Turns state and journal into short comic callback lines. |
| Content | `game/data/story/*.tres` | One storylet per file. The file name is the storylet id. |
| Demo | `game/scenes/story/story_demo.tscn` | Typewriter text, bouncy choices and a debug panel. |

The selector takes a `CampaignState`. It has no autoload and holds no state of its own, so the host runs it and clients only show the result.

## Storylet fields

| Field | Meaning |
| --- | --- |
| `id` | Stable `StringName`. Matches the file name. |
| `phase` | `Phase.Id`: Day, Sunset (Bedtime), Night or Dawn (Morning). The result phase carries no storylets. |
| `conditions` | List of `{quality, op, value}`. All must hold. |
| `weight` | Chance share inside its priority tier. Zero never fires while others exist. |
| `priority` | Higher tiers win. Only the top eligible tier is drawn from. |
| `once` | Fires at most once per campaign, read from the journal. |
| `text` | Narrator text. `{quality}` is replaced with the current value. |
| `choices` | List of `{label, effects, follow_up, conditions, journal}`. `follow_up` is an optional storylet id shown next. `conditions` hides the choice until they hold. `journal` opens or closes an objective or discovers a clue. |
| `participants` | Optional ids (`dog`, `mom`, `dad`) the storylet needs. |
| `fallback_id` | The storylet that plays when a participant is away. Required with `participants`. |

Condition ops: `>=`, `<=`, `==`, `flag` (quality is truthy) and `not_flag`. A missing quality reads as 0 or false. The reserved quality `@day` reads the campaign day.

Effect ops: `set` and `add`. `suspicion` stays within 0 to 100.

## Selection

1. Keep storylets whose phase matches, whose conditions hold and, for `once`, that are not in the journal.
2. Sort by priority, highest first. Keep the top tier.
3. Draw by weight with a `RandomNumberGenerator` seeded from `rng_seed + day_index`, mixed with the phase and the journal length so repeated draws on one day differ. The same state always gives the same pick, so a run replays in a test.

`begin()` picks and records the storylet as `storylet` in the journal. `apply_choice()` applies the effects, records a `choice` entry and returns the follow-up id.

## Night state

Night openings carry `not_flag night_opened` and set `night_opened` and `night_enemy` (`sock_monster` or `haunted_mobile`). Night follow-ups need `night_opened`. Every Morning choice clears `night_opened`, `night_won`, `night_lost` and the per-night flags, so the next night can open again.

| Quality | Written by | Read by |
| --- | --- | --- |
| `suspicion`, `has_flashlight`, `vase_broken`, `dog_friend`, `cookies_eaten` | Day and Bedtime storylets, Household | Night openings, Morning outcomes |
| `clue_count`, `haunt_level` | Day, Bedtime and Night storylets | Night clues, Morning text, Battle |
| `night_enemy` | Night openings | Battle |
| `night_won`, `night_lost` | Battle | Morning outcomes |

## How day play changes the night

| Day state | Night opening |
| --- | --- |
| Vase broken | Haunted mobile (priority 5) |
| Cookies eaten and suspicion at most 39 | Sock monster (priority 5) |
| Flashlight found | Haunted mobile, lit (priority 3) |
| Nothing notable | Sock monster fallback (priority 0) |

Morning picks by result and suspicion: a win or a loss, each split at suspicion 40. A broken vase gets its own inquiry when no result applies.

## Narrator

`HllNarrator.callbacks(state, phase)` returns one line for each matching rule. A rule lists phases, optional conditions and optional `fired` (a storylet id in the journal). A broken vase at Morning is mocked, cookie crumbs are blamed on wind, and a loyal dog guards the door. Line choice is seeded from the state.

## Teen arcs

Four arcs (`arc_first_crush`, `arc_rival_band`, `arc_big_secret`, `arc_curfew_truce`) are chains of storylets in `game/data/story/teen_*.tres`, listed in `HllStoryContract.ARCS` (D254, D255). A storylet of an arc needs `scene_stage == 3` (the party's youngest stage, written by `HllLifeFront` at each dawn) and a `scene_stage_days` threshold, and plays once at priority 6 in the day phase. The first choice of an arc writes a beat (an enum such as `crush_beat`), the matching middle scene writes the next beat, and the finale sets the arc flag and a `milestone_arc_*` flag. Every choice goes forward.

The validator checks that every beat value that is written is read and the other way round, that arc storylets are teen only and that a finale sets both flags. The explorer explores the arcs on their own and requires that from every reachable state some path sets the arc's flag. See [stage pacing](../progression/stage-pacing.md) for the day steps.

## Adding a storylet

1. Add a `.tres` in `game/data/story/` named after its id.
2. Give it conditions that read qualities and choices that write them. Declare any new quality in `HllStoryContract` first.
3. Run the content check (`HllContent.check()` or the smoke test). It must report nothing.
4. Regenerate `game/data/locale/en.json` from `HllContent.base_catalogue_json`.
5. Cover it with a test in `tests/story/`: eligible for state X, and choice Y changes quality Z.

## Limits

- `once` is per campaign. There is no per-day variant; use a quality flag.
- Narrator rules live in code as data. Move them to resources if the list grows.
