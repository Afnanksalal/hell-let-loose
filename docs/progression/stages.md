# Life stages and the next generation

Status: implemented for wave 5, workstream W5. Decisions D150 to D159. Numbers and texts in the data files are drafts that playtests will tune; the mechanics are fixed. The parent design is in [aging-and-generations](aging-and-generations.md) and [generations-design](generations-design.md).

Code: `game/runtime/progression/stages/`. Data: `game/data/aging/stages/<stage>.json` and `game/data/aging/elders.json`. Tests: `tests/progression/stages/`.

## The five stages

| Stage | Index | Tone | Minimum days | Floor of the need | Own arcs |
| --- | --- | --- | --- | --- | --- |
| Baby | 0 | Gross-out slapstick | 3 | 0.55 | 0 |
| Toddler | 1 | Loud chaos | 14 | 0.60 | 0 |
| Kid | 2 | Schemes and snacks | 20 | 0.65 | 0 |
| Teen | 3 | Dry deadpan, slow burn | 36 | 0.90 | 3 of 4 |
| Adult | 4 | Tired wisdom | final stage | final stage | 0 |

A stage file holds the verbs (each with a trait and the reason it works), the threats, the fight styles (ids of fight sequences), the household rules and the comedy parts. A household rule always states its cause, its duration and its counterplay. For example, a baby that drinks many bottles by day has a gassy night (a diaper bomb to throw at ghosts), and burping the baby before bedtime or a cozy blanket cancels it.

`HllStageCatalogue` loads and validates the five files. Its stage index is the one `HllAgeRules` and `HllLegacy` use, so a character at stage 2 is a kid. `problems_with(rules)` reports a count mismatch.

## How long a stage lasts (D151, D152)

`HllStagePacing` decides, and `HllStageTransition` writes the change at dawn.

1. `HllStageEarning` credits what the character does: memories formed and used again, story choices, mastery practice, milestones. The totals only rise, and repeating one thing is worth less each time. See [stage pacing](stage-pacing.md).
2. Progress is the weighted share of each signal's target that the character earned since the stage began. Weights and targets are per-stage data.
3. The need is read from the stage's curve at the day in the stage: the full target on `min_days`, easing to the floor. The floor stays above zero, so waiting is never enough.
4. The character moves on when the day is at least `min_days`, the stage's arcs are done and progress meets the need.

A more engaged character is never slower than a less engaged one, and nobody is faster than `min_days`. The teen stage has the longest minimum, a floor near the full target and three of its four arcs (`arc_first_crush`, `arc_rival_band`, `arc_big_secret`, `arc_curfew_truce`), which the teen's storylet chains set as campaign flags (D254).

## The next generation (D153 to D156)

`HllStageHandoff.hand_over` checks the data, derives the next stage book, then runs the archive, verify, commit step of `HllGenerationTransition` unchanged. It returns the new `stages` section for the integrator to save.

| Who | Becomes |
| --- | --- |
| The two most parent-like adults | Parents |
| The next four adults | Neighbours |
| Other adults, and anyone who did not reach adult | Echoes |

Parent-likeness and personality come from what the character did. Every verb used is counted by trait (`HllStageBook.note_verb`). The most used verbs are what the elder is known for, and the chronicle gives what they remember.

### Fading

A season is `season_days` days. Each season an elder's presence falls by the role's fade. Lines per day, help and visits follow presence to zero. Their memory stays: what they are known for, their remembered records and their echo line are fixed, and the echo line (the world speaking about them) works at any presence.

Only cosmetics carry between generations, as heirlooms marked with their generation. Elders carry no power, item, upgrade or resource.

## Mixed-age parties (D157)

`HllStageParty` builds on `HllMixedParty`. The youngest stage sets the scene, threats, fight styles and household rules. Everyone can use the scene verbs, peers also keep their own, and mentors play down. Present elders can be asked for help and do not count toward the party limit.

## Save section (D158)

The `stages` section (`HllStageBook`) has a schema, an empty default, `to_dict` and `from_dict`. It is not yet part of the campaign save: the integrator adds it with the version bump and a migration to `HllStageBook.empty_dict()`.

## Comedy and repetition (D159)

`HllStageVoice` and `HllElderVoice` build lines from parts. A told line is remembered and not told again until the pool is used up. A stage has 100 to 150 distinct lines, and an elder has 64 per known verb.

A headless campaign driver measured how long the stages take in play. See [stage pacing](stage-pacing.md) for the measured days per stage and [campaign-driver](campaign-driver.md) for the driver.
