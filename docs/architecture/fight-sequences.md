# Fight sequences

A fight move is played as one minigame, a fight sequence. The battle engine still receives one bounded accuracy per move; the sequence is how the player earns it. Decisions D110 to D116 record the choices.

## The interface

`HllFightSequence` is the shared interface for the bosses and the battle scene.

| Member | Meaning |
| --- | --- |
| `id` | The kind id, the key in `HllSequenceRegistry`. |
| `setup(seed, difficulty, party)` | Builds the pattern. Returns an empty string or the reason it refused. `difficulty` is 0 to 1 and `party` holds one dictionary per player (1 to 6). |
| `input(event)` | Offers `{t, a, v, p}`: seconds, action name, a number, the player slot. Returns `{accepted, reason, ...}`. A refused event is not logged. |
| `finish()` | Returns `{score 0..1, events}`. `events` is the accepted input log. |

A sequence reads no clock and no global random numbers. Its pattern depends on the seed alone, and its score depends on the pattern and the log alone.

## Kinds

| Kind | Name in game | Team shape |
| --- | --- | --- |
| `rhythm` | Lullaby Lanes | Notes are dealt out in turn. Uses `HllChartRun`, the same judge as the old rhythm path. |
| `mash` | Binky Tug-of-War | Every press pulls the same rope; the enemy pulls harder against a bigger team. |
| `throw` | Diaper Toss | Shared ammo and shared targets. Sleeping cats must not be hit. |
| `dodge` | Dodge the Drip | Each player dodges alone; the score averages the team. |
| `needle` | Stop the Squeak | Rounds go to the players in turn. |
| `simon` | Mobile Memory | Symbols go to the players in turn. |
| `chord` | Team Squish | Each player owns one button of a chord and the team lands them together. |
| `crawl` | Crawl Race | Each player crawls; the team's average distance races a rival. |

A new kind needs a class and one `HllSequenceRegistry.register` call.

## Choosing and checking

`HllSequenceDirector.plan_for_seat(seed, round, seat, move kind)` picks the kind and the sequence seed. It is a pure function, so the host and every client agree without sending the plan. The `rhythm` plan keeps the move's authored chart and the `battle_act` request. Every other plan uses `battle_seq`.

The client sends its input log. `HllNetBattle` replays it through `HllSequenceReplay`, which builds the same sequence from the host's plan, feeds every event through `input` and takes the replay's score. A log that any event refuses, a log later than the host clock, or a claimed score that does not match is refused whole.

## Novelty

`HllSequenceHistory` is the campaign section `sequences`. `HllSequenceDirector.fresh_battle_seed` picks a battle seed whose first rounds make patterns the save has not seen, and every played pattern is marked.

## Presentation

Each kind returns a draw list from `visual(t)`. `HllSequenceView` draws it with palette ids, and `HllSequenceRunner` (`game/scenes/battle/sequences/sequence_runner.tscn`) plays one sequence for one local player from keyboard or controller input. Changing the art means changing the view, not a kind.
