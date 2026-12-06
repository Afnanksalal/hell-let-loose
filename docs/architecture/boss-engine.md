# Boss engine and enemy generator

Wave 5 workstream W2. Decisions D120 to D129 in the [decision register](../../decisions/register.md). Code lives in `game/runtime/battle/bosses/`, content in `game/data/bosses/`, tests in `tests/battle/bosses/`.

## Layers

`HllBattleEngine` stays the only authority over damage, statuses, rounds and outcomes. `HllBossBattle` wraps one engine and adds the boss:

1. It builds the engine's `HllEnemy` from an `HllBossDef` and starts the battle.
2. After each resolved round it reads the new engine events, opens the weak point, moves the boss to its next phase, runs the boss mechanic and the quirk, and announces the next intent by writing `engine.intent`.
3. At the end it records the fight in `HllBossMemory` and grants `beat_<boss id>` for a hand-designed boss.

Drive a fight with `HllBossBattle.tick(now_msec)`. Send party actions to `engine.submit`. Read `plan` (the telegraphed intent, with its fight sequence id) and `snapshot()` for a screen.

## A boss

| Part | Data |
| --- | --- |
| `HllBossDef` | id, name, hp, `unlock_id`, mechanic id and its explanation, weak point explanation, barks, extra lines, inline statuses (the `exposed` status is required) |
| `HllBossPhase` | `enter_below` hp share, guard, weakness (a baby attack move), `weak_combos`, moves, fight sequence ids, mechanic params |
| `HllBossMove` | an attack (an inline `HllMove` and a telegraph with one `%s` for the target) or a surge (power, name, plain telegraph), weight, tag, party minimum, and the baby moves it counters |

Moves and statuses are inline so they are never mistaken for baby moves or shared statuses. `HllBossData.check` validates every boss, runs a trial battle at every party size and is part of `HllContent.check`, so the smoke test covers it.

## The cooperative weak point

Two standing babies open it by landing one of the phase's guard-breaking combos in the same round. A lone baby opens it by hitting the phase's weakness move. An open weak point applies `exposed` (1.5 times damage taken for two rounds) and calls the mechanic's `on_exposed`.

## Mechanics

| Boss | Mechanic | Rule |
| --- | --- | --- |
| Mismatched Sock Monster | `pair_swap` | The weakness alternates between two moves every round, and the telegraph names the current one. |
| Dust Bunny Swarm Queen | `swarm` | Bunnies grow each round, thicken the guard and sneeze on babies. Weak hits scatter one, the duet blows half away. |
| Vacuum Wraith | `suction` | A bag fills with damage dealt and heals half of it. A full bag bursts as a surge. The duet empties it. |
| Bathtime Kraken | `bubble_bath` | A bubble cuts a baby's damage until a friend cuddles it free. The duet pops all bubbles. |
| Broccoli Lich | `phylactery` | Florets heal it every round. Weak hits chomp one, the duet clears the plate. |
| Lullaby Banshee | `sleep_song` | A verse grows each quiet round and ends in a drowsy song. A combo rewinds it, a stagger stops it. |
| Mirror Baby | `mirror` | Copies the last party move every few rounds and fears the party's least used attack. |
| Dentist Phantom | `lamp_cycle` | A lamp toggles a heavy guard and an open guard. The duet smashes the lamp for a round. |

A mechanic is a subclass of `HllBossMechanic` and works only through the public methods of `HllBossBattle` (statuses, healing, guard, weakness, the log and `ctx.rng`).

## Scaling and adaptation

The engine scales boss hp and extra attacks by party size. `HllBossScaling` adds a gentler start for one baby (70% hp) and two (90%), a surge that weakens slightly per extra baby, and counts that grow with the party. The boss studies the party: one adapt level per two recorded fights, up to three. Level 1 moves its weakness away from the party's favourite move, level 2 prefers counters to that move, and each level adds 5% hp.

## Enemy generator

`HllEnemyGenerator` builds a monster from a body, a trait, an ability, a weakness and a quirk (`HllBossPart`). Each request draws 12 seeded candidates and keeps the freshest by novelty, then marks it. `generate_minion` returns a one-phase `HllBossDef`. `generate_variant` returns an `HllBossVariant` for a hand-designed boss. `pick_boss` chooses the least met unlocked boss. A part with an `unlock_id` stays out of the pool until that discovery is made.

## Interfaces and their connection

| Interface | Adapter | Until it is connected |
| --- | --- | --- |
| `HllFightSequence` ids | `HllBossSequences` | Connected (D200): `HllBossSequences.live` knows every registered kind. An empty list resolves to `rhythm`. |
| `HllNovelty` | `HllBossNovelty` | Local counts in the `bosses` section. Pass the real object as `source`. |
| `HllUnlocks` | `HllBossUnlocks` | A local unlock list in the `bosses` section. Pass the real object as `source`. |

## Save section

`HllBossMemory` is the campaign section `bosses`: version 1, strict schema, capped tables, `to_dict`, `from_dict` (null when invalid) and `from_dict_or_default`. It is not yet part of the save codec; the integrator adds it with the next version bump.
