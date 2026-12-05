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
| D060 | Accepted | Authored story is checked before it ships. `HllStoryValidator` runs inside `HllContent.check` (so inside the smoke test) and rejects prerequisites that can never be met together, a choice that writes rival flags or two values for one quality, undeclared qualities, wrong value types, follow-up loops, hidden-only choices and journal entries that name missing ids. A day-cycle exploration (`HllStoryExplorer`) over every reachable flag state then rejects a branch that can leave rival flags true together, a phase with nothing sure to play and an episode that can start and not finish. Issue #37. |
| D061 | Accepted | Story qualities are declared in `HllStoryContract`: flags, counters with ranges, enums, rival (exclusive) flag groups, results only the game may set (`night_won`, `night_lost`, `bedtime_caught`) and the episodes that must always finish. A storylet cannot use a quality that is not declared, so a typo is a content error and not a silent flag. Issue #37. |
| D062 | Accepted | A storylet may name `participants` (dog, mom, dad) and a `fallback_id`. While a participant's `away_<id>` flag is set the engine plays the fallback and does not mark the original as played; with no stand-in the phase answers `UNAVAILABLE`. A session interruption turns active objectives into `interrupted`, refuses offers and choices, and `resume` offers the same waiting storylet again with no new roll. Issue #37. |
| D063 | Accepted | `HllStoryEngine` picks from seed and campaign state only, applies a choice on a trial copy first and refuses it (`CONTRADICTION`, nothing changed) if it would add a broken rule, and refuses stale, hidden or out-of-range requests without changing state. A party choice is a vote: most votes win, a tie goes to a seeded roll, no valid vote takes the first offered choice. Issue #37. |
| D064 | Accepted | The story journal holds objectives (`active`, `done`, `failed`, `interrupted`) and clues. A shared clue belongs to the party and shows for every character, including one who joins late; a personal clue shows only for its finder. Only shared clues gate the story, through a `clue_<id>` flag the engine mirrors into the campaign. The journal view lists only discovered clues and never counts or names the rest. An objective completes only when enough of its clues were found, otherwise it ends as failed. Issue #38. |
| D065 | Accepted | The campaign save is version 3: the payload gains a required `story` section (the journal, the narration already told and the storylet waiting for a choice), checked by `HllStoryJournal.schema()` through `HllSchema`. A version 2 save upgrades with an empty journal and a version 1 save upgrades through both steps. Issue #38. |
| D066 | Accepted | Narration is rare and local. A line speaks only at a discovery or at the consequence of a real earlier choice, at most two lines a phase, each once per campaign. Text comes from the localization catalogue by key (`narration.<id>.text`) with the authored text as fallback, and `{choice}` quotes the label of the option the party took, in the player's language. Volume, mute and subtitle settings live in `HllNarrationPipeline` and are applied to every cue. Issue #39. |
| D067 | Accepted | No voice recording ships yet. `voice_id` on a narration line is reserved for an audio asset id; every shipped line is subtitle-only. Any recorded voice, text translation or audio needs its rights and provenance recorded in THIRD_PARTY before it is added. Issue #39. |
| D068 | Accepted | The first implemented episode is "the missing sock": a mismatched sock and a fluff trail on day two or later, a laundry count at sunset, the sock monster at night and four dawn endings (triumph, defeat, caught at bedtime, slept through) that set the next day's mood. Names, jokes and the sock monster itself stay drafts, but the structure (a day branch, a sunset complication, a night battle, a dawn consequence, a failure path and a next-day change) is the episode contract for later episodes. Issues #5 and #36. |
| D069 | Accepted | The live scene (`HllGame`) still picks storylets through `HllStorySelector`; the engine is the host-side contract the integrator wires in. Until then the episode runs headless in `tests/story/test_episode_playthrough.gd`. Integration is: call `HllStoryEngine.begin_phase` and `choose` in place of `begin` and `apply_choice`, pass the journal to `HllSave.save_game`, and restore it from `HllSave.load_game`. Issue #36. |

## Recording a decision

Link the issue, describe the selected option and its consequences, and update the affected subsystem document. Retain the retired option when its tradeoff helps explain the outcome. A draft does not become accepted because it appears in a file.
