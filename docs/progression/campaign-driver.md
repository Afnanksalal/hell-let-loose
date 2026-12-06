# Headless campaign driver and measured pacing

Status: test support, wave 5 follow-up. Its findings are fixed (see below).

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

The numbers moved with the growth fix. They are in [stage pacing](stage-pacing.md) and asserted by `tests/game/test_full_campaign.gd`: three seeds, 91 played days each, baby 3, toddler 14, kid 20, teen 43, adult 10. Before the fix, no seed got past the toddler or kid stage in 330 days.

One played day costs about 0.5 s headless.

## Findings, and how each was fixed

1. **Toddler and kid stages stalled.** Progress was the net gain of things that fade. It is now earned from what the character does and never goes down ([stage pacing](stage-pacing.md), D250 to D252).
2. **No storylet completed a teen arc.** The four arcs are now storylet chains that set the `arc_*` flags, and the validator and explorer prove each can be finished (D254, D255).
3. **A reload moved some memory strengths.** `HllMemory` saves its used-today list (`used_today`, D256). `test_a_save_and_load_mid_campaign_changes_nothing` compares every saved section and every memory strength after a reload.
4. **A reload made a second warm bottle.** `HllBattleItems.restock` picks up an unused bottle stocked for that baby first. Two cases are in `tests/battle/test_battle_items.gd`.
5. **The stage table said the baby stage had 10 minimum days.** `baby.json` has 3, and [stages](stages.md) now says so.

## Smaller notes

- The handoff's save holds a stand-in household (`HllHouseholdEngine.fresh_save`). Starting from it, `HllGame` and the driver both warn that the saved household was not used and start a new one. `test_full_campaign.gd` expects exactly that notice.
- Upgrades still carry to the next generation (D259).
