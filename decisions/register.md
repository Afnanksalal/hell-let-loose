# Design decisions

Accepted direction guides implementation. Open choices require a recorded outcome before code depends on them. Draft names and episodes remain design studies.

| ID | Status | Decision |
| --- | --- | --- |
| D001 | Accepted | Hell Let Loose is the working title; final naming is unresolved. |
| D002 | Accepted | Daytime social care and household mischief connect to secret nighttime demon battles. |
| D003 | Target | Cooperative play for 2 to 8 players; sessions roughly 20 to 30 minutes. |
| D004 | Accepted | Player actions decide how the plot progresses. There is no fixed storyline; authored incidents are chosen and shaped by campaign state. |
| D005 | Accepted | The campaign reaches adulthood, fading identity and a new generation. |
| D006 | Retired | Pixel-grid art production. |
| D007 | Accepted | Colorful drawn characters with bold outlines and exaggerated acting. |
| D008 | Accepted | Extensive character customization is a central system. |
| D009 | Accepted | Battles emphasize distinct moves, status effects and team tactics. |
| D010 | Accepted | Battles are turn-based like classic Pokemon (pick a move, status effects, party tactics) with a rhythm-lane timing step like Friday Night Funkin' to execute the move. Timing accuracy changes move strength. Lane count, song source and 8-player turn order remain open. |
| D011 | Accepted | Comic plots and narration accompany an authored supernatural mystery. |
| D012 | Accepted | Household stealth uses readable routines, distractions and physical comedy. |
| D013 | Accepted | Daytime behavior can produce absurd nighttime powers; individual moves remain drafts. |
| D014 | Draft | Setting names, mythology and chapter outline. |
| D015 | Partial | Networking: Godot high-level multiplayer over ENet with an authoritative host. Each client judges its own rhythm input against a host-synced clock and sends the score to the host. Camera and production scope remain open. |
| D016 | Accepted | Aging and memory fade progressively. Reinforcement slows the fade: skills, friends and habits that a player keeps using are remembered longer; unused ones fade first. Age bands, ending and next-generation placement remain open. |
| D017 | Accepted | One repository contains the full game codebase, assets, tests and documentation. |
| D018 | Accepted | Public GitHub repository, issue board, pull-request workflow and release gates. |
| D019 | Open | Hackathon category selection. |
| D020 | Accepted | Public writing describes the game directly without comparison-based branding. |
| D021 | Accepted | All rights reserved; viewing and inspiration do not grant redistribution or sale rights. |
| D022 | Accepted | Standard workflow checks; no standalone repository-check scripts or generated test suite. |
| D023 | Accepted | Godot 4.7.2 with typed GDScript and the Compatibility renderer. See [Godot architecture](../docs/architecture/godot.md). |
| D024 | Accepted | The day has five phases: day, sunset, night, dawn and result. An authoritative `HllPhaseMachine` checks every move (allowed edges, guards, duplicates, interruption); scenes only present it. `BEDTIME` and `MORNING` remain aliases of sunset and dawn so authored storylets keep their values. The result phase shows the morning report and writes the save. See [foundation core](../docs/architecture/foundation-core.md). Issue #21. |
| D025 | Accepted | Authored data is found by a stable `(kind, id)` pair held in an `HllRegistry`; the id equals the file name, a duplicate id drops every claimant, and loading does not depend on file order. Localization keys are `kind.id.field`; `en.json` is checked against the authored text. Issue #22. |
| D026 | Accepted | An `HllItemLedger` is the only way an item changes hands: each item is in one place, operations are all-or-nothing, and a repeated request id returns the first answer. The host measures distance, actor and phase; clients only name the verb and ids. Issue #20. |
| D027 | Accepted | Saves are versioned envelopes (format, version, kind, SHA-256) with a schema per kind, a migration chain, a size cap, an atomic write with a backup and a temp-file recovery path. The host campaign and a player's personal data are separate kinds and files. A save from a newer version is reported and never replaced. Issue #43. |
| D028 | Accepted | Prototype battle format is round-based: every living, present baby submits one move per round, the round resolves in a fixed rotated order, then the enemy acts. This keeps D010 (pick a move, rhythm step decides strength) and gives a defined idle rule. Revisit after the pacing evaluation (#30). See [Battle engine](../docs/gameplay/battle-engine.md). |
| D029 | Accepted | The host resolver is deterministic from a seed and accepted inputs. It reads no clock and no global random source. Clients send bounded rhythm accuracies (0..1) and the host rejects illegal, duplicate, late, too-early and out-of-range requests. |
| D030 | Accepted | Team combos, enemy guard and telegraphed surge, status stacking, downed/revive/calm-down and idle/away handling use the numbers in the battle engine document. They are tuning values for the prototype, not final balance. |
| D050 | Accepted | The household is one deterministic, host-authoritative `HllHouseholdEngine`. Time arrives as host milliseconds and moves in whole seconds, dice are a pure function of seed, day, second and a salt, and every client request is validated (shape, ids, actor, room, reach, phase, items, needs, cooldown) with a repeated request id answered once. See [Household engine](../docs/gameplay/household-engine.md). Issues #4, #24, #25, #26, #27. |
| D051 | Accepted | The household's items belong to one `HllItemLedger` (D026) and nothing else moves them. The single-baby scene keeps its quality flags as a projection: `HllHouseholdRules.apply_interaction` rebuilds a ledger from the flags, lets it decide and writes the flags back. |
| D052 | Accepted | Baby needs are hunger, rest and comfort. Each has two ways to meet it with different costs, a full need refuses its action, actions have a cooldown and at most two cries happen per baby per day, so needs are choices with a bounded cost and not chores. A low need is shown with its label, effect and a hint, and any one action recovers it. Replaces the "exact meters undecided" note in the daytime design for the prototype only. |
| D053 | Accepted | Suspicion is one value that changes only through a named cause. Every change is logged with its size and a sentence for the player, a noise nobody hears costs nothing, putting back a noticed item gives relief once, quiet time drains it, and half carries into the next day. Its tier sets sunset supervision (sleeping parent, television, monitor, waiting up). |
| D054 | Accepted | Behavior-to-power rules: a power is discovered the first time its behavior is done, lasts a number of played nights, refreshes, extends or ignores a repeat as its definition says, competes for two night slots chosen by the baby and locked at night start, and ends early on listed events. All values live in `game/data/household/household_tuning.tres` and are prototype values, not balance. |
| D055 | Accepted | A power changes a battle only through the battle engine's public API: the household builds an `HllBattleParticipant` with changed max hp and extra moves before `HllBattleEngine.create_default`. Sugar Rush (Teething Chomp, -6 hp), Biscuit's Pal (+14 hp) and Cozy Snuggle (Cuddle Heal) are the three drafts, and tests show each is a real advantage or trade in seeded battles. |
| D056 | Accepted | The crib escape is a set of stages with parent checks on the suspicion tier's schedule. A decoy blanket fools a check, hiding avoids one, a thrown toy delays one and a free teammate adds climbing steps. At dawn each baby returns before the parent wakes (clean) or not (detected), whatever the night's result. A detected return brings a closer watch, a locked cookie jar and a rough start next day; a clean one a calmer, rested day. |
| D057 | Accepted | The campaign save is version 3 and carries the household. A version 2 save upgrades with the household of a game that has not started; `restore` refuses data that does not match the party or the ledger, and the game then starts a new household. The household schema is part of the codec's campaign schema. See [foundation core](../docs/architecture/foundation-core.md). |
| D058 | Accepted | The parent's home is a graph of four rooms (nursery, hall, kitchen, bedroom). Noises are heard within one room when quiet and two when loud, the monitor hears the nursery at sunset from the alert tier, a heard noise sends the parent to investigate for a few seconds, and a missing item is noticed once when the parent is in the room it belongs to. |
| D059 | Open | The household numbers (drain rates, restores, suspicion sizes, tier floors, check intervals, power sizes) are starting points. Playtest observations on interruption frequency and daytime enjoyment (issue #24) are still to be recorded before any of them is accepted as balance. |

## Recording a decision

Link the issue, describe the selected option and its consequences, and update the affected subsystem document. Retain the retired option when its tradeoff helps explain the outcome. A draft does not become accepted because it appears in a file.
