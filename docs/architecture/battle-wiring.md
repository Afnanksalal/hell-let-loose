# Battle wiring

How the fight sequences (W1), the bosses and the enemy generator (W2) and the body states (W3) run in the live game. Decisions D200 to D205.

## A night

1. At night the authority asks `HllFoeDesk.choose` for the foe. The enemy generator decides from the campaign seed, the day and the `bosses` section: a warm-up minion on night 1, a hand-designed boss on night 2, then a seeded mix of minions, boss variants and bosses (D202).
2. `HllBattle` builds an `HllFoe`. A boss fight is an `HllBossBattle` on top of the engine and is only ever advanced with `HllFoe.tick`, which calls `HllBossBattle.tick`, so the boss plans and announces every next round. Co-op ticks the same way through `HllNetBattle.foe`.
3. Each baby's seat is built from the household (`battle_participant`), so its body states lend skills. Every engine is set up with the tables of `HllEffectsBattle`, so those skills are legal (D201).
4. For every move the director plans a sequence; when a boss asked for a kind this round, `HllFoe.shape_plan` swaps in that kind and keeps the director's seed (D200). Rhythm plays the move's chart; every other kind plays in `HllSequenceRunner` and is sent as `battle_seq`, which the host replays against its own plan.
5. The boss's barks, phase lines and quirk lines are shown as captions (`HllFoe.new_lines`). Its telegraph names the phase and says when the weak spot is open.

## What the client sees

A client has no engine. The battle view carries a `foe` part (`HllFoe.view_spec`): name, look, weak spot, phase, the sequence kind and telegraph of the round, the defense chart, the boss's own statuses and the last lines it said. The client's stand-in foe reads it, so the client plans the same sequence as the host and plays the same defense chart.

## Daily activity

Household verbs count as activities by themselves. Scenes count the rest (`HllSceneActivities`): rooms (`room_kitchen` serves mashed peas, `room_hall` has mud), settled storylets (`story_<id>`) and accepted battle moves (`move_<id>`). Each scene counts once a day for each baby (`HllHouseholdEngine.note_scene`). Entering a room also grants the discovery `room_<room>`, which can open a gated boss.

## Save

Save version 5 holds three sections, kept together by `HllBattleSections` (D203):

| Section | Class | Default |
| --- | --- | --- |
| `sequences` | `HllSequenceHistory` | No pattern played. |
| `bosses` | `HllBossMemory` | No fight, no unlock, no novelty counts. |
| `effects` | `HllEffectsData` | No body state. |

The v4 to v5 step is `HllSaveCodec._migrate_v4_to_v5`, which calls `HllBattleSections.add_defaults`. Other groups that also move to version 5 add one call each to that step and one line each to `campaign_schema`. The host replicates the sections as the `arena` domain and a checkpoint holds them. A new generation keeps `sequences` and `bosses` and starts `effects` fresh (D205).

## Adapters kept for other groups

`HllBossNovelty` and `HllBossUnlocks` still keep local counts and a local unlock list in the `bosses` section. When `HllNovelty` and `HllUnlocks` land, pass them as `source` in `HllFoeDesk.choose` and in the boss setup.
