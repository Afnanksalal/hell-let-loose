# How long a stage lasts

Status: wave 5 growth fix. Decisions D250 to D259. Code: `game/runtime/progression/stages/hll_stage_earning.gd`, `hll_stage_book.gd` and `hll_stage_pacing.gd`. Tests: `tests/progression/stages/test_stage_earning.gd` and `tests/game/test_full_campaign.gd`. The stage data is described in [stages](stages.md).

## What was wrong

The campaign driver found that normal play stalled in the toddler and kid stages ([campaign driver](campaign-driver.md)). Progress was the net gain of things that fade, such as memories above a strength and the summed strength of skills, since the stage began. Those are highest in the first days, then fade below the stage's starting point, so the gain stayed at zero and a character never grew up.

## How progress is earned now

Progress is the sum of what the character did, and it never goes down. `HllStageEarning.observe` runs once at dawn, after the memory step, and credits:

| What happened | Earns |
| --- | --- |
| A memory is formed | 1 `memories`, and 1 `story` for a story choice or 1 `mastery` for a skill or habit |
| A memory is used again on a later day | 0.5 in its own signal (`story`, `mastery` or `memories`) |
| A new `milestone_*` flag is set | 1 `milestones` |
| A stage verb is used for the first time | 1 `milestones` |
| A stage verb is used | 0.5 `mastery` |

The stage book keeps the totals (`earned`), what the last dawn saw (`observed`) and how often each thing was credited (`repeats`). A stage keeps the totals it started with (its baseline), so its progress is what was earned inside it. `HllStagePacing` is unchanged: progress against the stage's targets and weights, the need curve, `min_days` and the arcs.

### Repeating is slow, variety is fast

Each time the same thing is credited again it is worth 0.6 of the time before, down to 0.03 of its amount (`HllStageBook.REPEAT_FACTOR` and `REPEAT_FLOOR`). A skill used every day for a stage earns about 1.25 in all. Twenty different things earn twenty. The floor is above zero, so a character who only repeats one thing still gets there, slowly. A book with no room for a new thing credits it at the floor.

Practice is counted afresh in each stage. The pool of memories and moves is finite, and a teen practising what a toddler practised is practising it in a new life.

### Saves

The three fields are optional in the `stages` section. A section saved before them loads with its baselines cleared (they were in the old units) and its first dawn only looks: nothing is earned for the past. The save version is not bumped.

## The teen arcs

The teen stage needs 3 of its 4 arcs. Each arc is a chain of four storylets in `game/data/story/teen_*.tres`, three choices each, shown in the day phase to a teen only (`scene_stage` is 3). The arcs are told one after the other. See [story engine](../narrative/story-engine.md#teen-arcs).

| Arc | Flag | Steps (stage day) |
| --- | --- | --- |
| The First Crush | `arc_first_crush` | 3, 8, 13 |
| The Garage Band Feud | `arc_rival_band` | 18, 23, 28 |
| The Big Secret | `arc_big_secret` | 33, 38, 43 |
| The Curfew Truce | `arc_curfew_truce` | 48, 53, 58 |

The first choice of an arc picks a beat (bold or shy, loud or soft, hide or trap, argue or deal). Each beat has its own middle scene, and both lead to the finale. A finale sets the arc flag and a story milestone. Three arcs are done on stage day 43, so a teen is a teen for about 43 days.

## Measured pacing

Three seeds (11, 23, 37), skill 0.9, played by `HllCampaignDriver` from day 1 to the ending (`test_full_campaign.gd`):

| Seed | Whole campaign | Baby | Toddler | Kid | Teen | Adult |
| --- | --- | --- | --- | --- | --- | --- |
| 11 | 91 days | 3 | 14 | 20 | 43 | 10 |
| 23 | 91 days | 3 | 14 | 20 | 43 | 10 |
| 37 | 91 days | 3 | 14 | 20 | 43 | 10 |

The target feel is a whole campaign of 60 to 150 played days with the teen stage the longest, and the test asserts both. An engaged player leaves the baby, toddler and kid stages at their minimum days. The teen stage is held by its arcs. The adult stage ends at `HllWorldFront.ADULT_DAYS`, and the ending follows at dawn.

What was tuned, and why:

- The day of each arc step. With steps 3 days apart (arcs done by stage day 27) the teen stage ended at about its minimum of 36 days. Steps 5 days apart put the third arc on day 43.
- Nothing else. The minimum days, curves, targets and weights of the five stages are as they were. The first measurement after the earning change already fell in the target range.

## Open

Upgrades still carry to the next generation (`inheritance.json`, D087), which is wider than the owner's rule that only cosmetics carry (D259).
