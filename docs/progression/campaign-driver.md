# Headless campaign driver and measured pacing

Status: test support plus findings, wave 5 follow-up. No tuning number was changed.

Code: `tests/support/hll_campaign_driver.gd`, `hll_campaign_home.gd` and `hll_campaign_night.gd`. Tests: `tests/game/test_campaign_driver.gd`.

## What the driver is

`HllCampaignDriver` plays a seeded solo campaign without scenes. It holds the same authoritative layers `HllGame` holds and calls them at the same points:

- the solo phase machine;
- the household (`HllHomeFront` around `HllHouseHost`);
- the story (`HllStoryFront`);
- the battle, with bosses and fight sequences (`HllBattleFront`, `HllFoe`);
- the world, the reputation and the ending (`HllWorldFront`);
- the growth, life, social and item systems (`HllGrowthFront`, `HllGrowthDesk`);
- the save (`HllGameSaves.build`, the same builder the game uses).

The baby is played through `HllHouseActions.plan` and the house link, and the host checks every walk and request. Nights are played the way `HllBattle` plays them solo. A rhythm chart is pressed note by note with jitter. A fight sequence is played from `HllSequenceAutoplayer`'s reference log, with some events dropped according to the driver's `skill`. The engine decides the outcome.

It lives in `tests/support` because it is a test harness, not a player feature. Its only runtime hook is `HllGameSaves.build`, which the game's `payload` now calls.

Every choice the driver makes is a function of the seed, the day and the journal length. A campaign saved and loaded at a morning therefore plays on like one that was not.

## Measured days per stage

The runs used skill 0.9 unless a different skill is shown. Each number is the day the stage was reached. A dash means the stage was not reached within the days played.

| Seed | Skill | Days played | Toddler | Kid | Teen | Adult | Ending |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 0.9 | 260 | 3 | - | - | - | - |
| 2 | 0.9 | 330 | 3 | - | - | - | - |
| 2 | 1.0 | 90 | 3 | - | - | - | - |
| 3 | 0.9 | 330 | 3 | 17 | - | - | - |
| 3 | 0.8 | 90 | 3 | 19 | - | - | - |
| 4 | 0.95 | 90 | 3 | - | - | - | - |
| 11 | 0.9 | 30 | 3 | - | - | - | - |
| 23 | 0.9 | 30 | 3 | 17 | - | - | - |
| 37 | 0.9 | 30 | 3 | 18 | - | - | - |

One played day costs about 0.7 s headless, so 330 days take about 4 minutes.

## Finding 1: normal play stalls in the toddler or kid stage

The earned ending is not reachable in normal play with the shipped stage data. Every seed reached the toddler stage at day 3, the baby stage's minimum. Seeds 1, 2 and 4 then stayed toddlers for the rest of the run (up to 330 days). Seeds 3, 23 and 37 became kids at days 17 to 19 and then stayed kids.

The cause is how progress is measured (`HllStagePacing.progress_of` over `HllStageSignals.gained_since`). Progress is what the character gained since the stage began, and three of the four signals are counts of things alive at that moment:

- **Memories:** memories at or above the cite strength.
- **Story:** story memories with any strength.
- **Mastery:** the summed strength of skills and habits.

All three are highest early. The baby stage meets almost every storylet and move for the first time, so the toddler stage starts from a high baseline. After that, the pool of storylets and moves barely grows, and memories fade. The live counts drop below the baseline and stay there, so the gain is zero.

Milestones are the only signal that still grows, and they are first-time flags. Most of them are taken as a baby.

For example, seed 2 in the toddler stage at day 318 gained 2 milestones, 0 memories, 0 story and 0 mastery. That is progress 0.30 against the floor 0.60. Seed 3 in the kid stage at day 304 gained nothing at all: progress 0.00 against 0.65. More skill did not help (seed 2 at skill 1.0).

## Finding 2: no storylet completes a teen arc

The teen stage needs 3 of its 4 arcs (`arc_first_crush`, `arc_rival_band`, `arc_big_secret`, `arc_curfew_truce`). The stage rules read these as campaign flags. No shipped storylet or system sets any `arc_*` flag. Even if finding 1 is fixed, no campaign can leave the teen stage, so the adult stage and the ending stay out of reach.

## Finding 3: a reload moves some memory strengths

`HllMemory` keeps a used-today set that is not saved. The morning reinforces story choices and friendships after the day's fade (`HllLoopRules.end_day` runs before `HllGrowthFront.dawn`). In a running game, those memories then skip the next day's fade. In a reloaded game they do not.

For example, `story_bed_crib_breakout` is 0.8396 after the next day without a reload and 0.8295 after a reload. The difference is under 0.05 in the test. It changed no night, stage or day plan in the measured runs, but over a long campaign it could tip a memory across a threshold.

`test_a_save_and_load_mid_campaign_changes_nothing` compares every saved section except memory strengths, and bounds the drift.

## Fixed: a reload made a second warm bottle

A loaded ledger puts down what a baby the household does not seat is holding (`release_absent`). In solo play this is Bo's warm bottle. The next night's `HllBattleItems.restock` then made a new bottle, and the old one stayed on the nursery floor, so every reload added one bottle. Restock now picks up an unused bottle stocked for that baby before it makes a new one. Two new cases are in `tests/battle/test_battle_items.gd`.

## Smaller notes

- The stage table in [stages](stages.md) gives the baby stage 10 minimum days, but `game/data/aging/stages/baby.json` has 3.
- A test cannot reach the ending and generation 2 by progress until findings 1 and 2 are settled. `test_a_played_ending_starts_the_next_generation_in_solo` still covers the ending and the handoff, starting from an adult.
