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
| D031 | Accepted | The host validates every client request and every client RPC: rate limit per peer, request id (a repeat gets the first verdict and never runs twice), kind, schema and size, session phase, and ownership, with the player id taken from the sender and never from the payload. Clients check every message from the host against a schema before use. Players have a stable player id and a secret token; a returning token takes the slot back during a 90 second grace period once the game has started. Personal player data is sent as name and looks only. |
| D032 | Accepted | Shared state is replicated as named domains (lobby, campaign, flags, journal, phase, items, battle) with revisions, deltas and digests. A client applies a delta only when it builds on its revision and matches the digest; a gap, a damaged state or a missed beat makes it ask the host for a full copy, and the divergence is recorded. In a network battle the host computes accuracy and crit from the verified hit log and the host clock, and applies the outcome to the campaign once. |
| D033 | Accepted | When the host is lost a client writes a checkpoint (campaign state, phase, items, player names; no personal data, no memory tables) through the save codec, and any player can host a new game from it. There is no host migration. A request id is handled once across a reconnect, so a retry cannot repeat a reward. |
| D040 | Accepted | The battle scene and solo loop run on `HllBattleEngine`; the old turn resolver is removed. A round is: enemy intent shown, each standing baby picks a move and plays its chart, the party plays one defense chart, the engine resolves. The rhythm step passes only bounded accuracies (`HllBattleRules.bounded_accuracy`). Solo engine time is virtual (chart lengths), never the wall clock. See [Battle engine](../docs/gameplay/battle-engine.md). |
| D041 | Accepted | The engine outcome reaches the campaign only through `take_outcome_state()` applied with `CampaignState.set_q` (`night_won`, `night_lost`). Forgotten moves (memory strength below 0.2, from `HllMemory`, else the replicated `mem_<id>` quality) are removed from `HllBattleParticipant.move_ids`. A baby that forgot every move keeps `tantrum_wail`. |
| D042 | Accepted | Battle data and storylets load through `HllRegistry`. Combos are a registered kind. Baby moves are the moves no enemy uses. `HllBattleData.check()` adds a trial battle per enemy to the content check, and the smoke test fails on any problem. |
| D043 | Accepted | The warm bottle is the first battle item. A baby holding one can wake a downed friend as a free action: the engine is asked first, then the `HllItemLedger` consumes the bottle, then the engine revives the friend with 50% of max hp. Each baby without a bottle gets a new one at the start of a night. The ledger is saved with the campaign. |
| D044 | Accepted | Enemy intent text is built from data (move, target, enemy surge name) with `battle.intent.*` templates from the localization catalogue; `HllContent.UI_TEXTS` holds strings no Resource owns and is checked with the catalogue. |

## Recording a decision

Link the issue, describe the selected option and its consequences, and update the affected subsystem document. Retain the retired option when its tradeoff helps explain the outcome. A draft does not become accepted because it appears in a file.
