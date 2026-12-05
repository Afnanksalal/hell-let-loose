# Battle engine

The prototype battle core lives in `game/runtime/battle/hll_battle_engine.gd` (`HllBattleEngine`). It is authoritative and has no scene or animation dependency. Decisions: [D028, D029, D030](../../decisions/register.md). The older single-player scene still uses `HllBattleResolver`; the engine reuses that class's damage formulas.

## Determinism

The engine reads no wall clock and no global random source. Inputs are the seed, the registered party, and the accepted requests with the host clock value (`now_msec`) they arrived at. Random choices come from `HllBattleRng`, a seeded xorshift32 generator. The same seed and inputs give the same `event_log` (compare with `log_digest()`).

## Round flow

1. The enemy intent for the round is published (`intent`), so players plan against it.
2. Each living, present baby calls `submit`. The round resolves when every expected baby has submitted or the deadline passes (`tick(now_msec)`, 20 s window).
3. Resolution order: status upkeep (damage, healing, countdown, expiry), idle marking, party actions in a roster order that rotates by one seat each round, team combos right after the second move lands, the enemy action, then recovery and the next intent.
4. The battle ends the moment the enemy or the whole party is down. Remaining actions that round are skipped and no event follows `battle_end`.

## Request validation

`submit` checks, in order: phase, actor is a party seat, round number (stale or future), host clock not before the round start, request not after the deadline, actor not downed, no earlier request this round, move is in the actor's list, target is legal for that move, accuracy and defense accuracy are finite and within 0..1, a crit claim has accuracy of at least 0.85, and a nonzero accuracy cannot arrive sooner than the chart length (`length_beats` x 500 ms). A rejected request returns a reason code and changes nothing. The first accepted request per baby per round is final.

The rhythm step stays on the client. The client reports one accuracy for the move chart and one for the defense lane step. For networked play the host should pass its own recomputed accuracy from the verified hit log (see [networking](../architecture/networking.md)), never the claimed value.

## Statuses

| Rule | Behavior |
| --- | --- |
| Timing | Ticks at the start of the holder's round, then the counter drops. At zero the status expires. A status applied this round first ticks next round. |
| Stacking | Per status: refresh (keep the longer duration), extend (add turns up to `max_turns`) or ignore (a running copy is left alone and a resisted event is logged). Sticky and spooked extend to 5, sleepy ignores, the rest refresh. |
| Cancel | A status can list statuses it removes when it lands. Hyped and sleepy cancel each other. Cozy removes spooked and sticky. |
| Cleanse | Healing moves remove every status not marked beneficial (hyped and cozy stay). |
| Defeat | A fighter that reaches 0 hp loses all statuses. |
| Landing | Debuffs need at least 0.25 accuracy to land. Against a defended hit the chance is cut by up to 75% of the defense accuracy. |

## Downed, recovery and defeat

- A baby at 0 hp is downed and cannot act. Each downed baby raises enemy damage by 10%, up to three babies (the draft "loud tantrum").
- A teammate's heal move can target a downed baby. It revives to the larger of the heal amount and 25% of max hp.
- A downed baby calms down by itself after 3 rounds with 20% of max hp, once per battle.
- Total defeat is the whole party down at once. A battle that reaches round 60 also ends as a defeat (`exhausted`).
- `take_outcome_state()` returns `{night_won, night_lost}` once, for the caller to write to the campaign. `result()` summarizes survivors, downed babies and rounds.

## Team combos

Two different babies landing the paired moves in one round (each at 0.4 accuracy or better) fires the combo once, right after the second move. Data lives in `game/data/moves/combos/`.

| Combo | Moves | Effect |
| --- | --- | --- |
| Wail and Bomb | tantrum wail + diaper bomb | 18 damage ignoring guard, spooked, opens guard |
| Wet Chomp | spit-up splash + teething chomp | 14 damage ignoring guard, sticky, opens guard |
| Snuggle Pile | nap shield + cuddle heal | 8 hp to both babies |

## Enemy: Sock Monster

- Guarded: damage taken is multiplied by 0.35. A guard-breaking combo opens the guard for the rest of that round and the next one.
- Telegraphed surge: every third round the intent reads "Static Surge", which hits every baby for 22 before defense. A guard-breaking combo in that round staggers it and the enemy loses the action.
- Other rounds the intent names the move and the target. The enemy acts after all party actions and attacks the target it announced (a new living target is chosen if that baby fell).
- The cooperative objective is therefore: land a combo to open the guard for damage, and land one on surge rounds to cancel the surge. The haunted mobile has no guard or surge and plays as a plain attacker.

## Idle players and party size

- A baby that submits nothing is idle: it takes enemy hits with a defense accuracy of 0.3. After 2 idle rounds in a row it is marked away and the round no longer waits for it. Acting again clears that.
- If everyone is away, the round advances on the deadline.
- Enemy hp is multiplied by `1 + 0.55 x (party size - 1)`. With 4 or more babies the enemy gets one extra attack per round. Party size is 1 to 6.

## Simulation harness

`HllBattleSim.run(seed)` plays a whole battle with simulated active, flaky and idle players and hostile requests (unknown move, bad target, NaN accuracy, stale round, late request). It checks hp bounds, downed flags, status durations, no double party action per round, a gapless event sequence, exactly one `battle_end`, and that rejected requests leave no trace. `tests/battle/test_battle_sim.gd` runs 2000 seeds and replays 150 seeds to compare logs. Run one seed in a test to reproduce a failure.

## Not done here

- The battle scene still runs the older resolver; wiring it to the engine is a presentation task.
- Pacing and readability numbers (issue #30) need playtests. The values above are starting points.
- Item-based revives, enemy intent localization keys and battle replication over the network need their own work.
