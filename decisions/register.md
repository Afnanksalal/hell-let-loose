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
| D024 | Accepted | Prototype battle format is round-based: every living, present baby submits one move per round, the round resolves in a fixed rotated order, then the enemy acts. This keeps D010 (pick a move, rhythm step decides strength) and gives a defined idle rule. Revisit after the pacing evaluation (#30). See [Battle engine](../docs/gameplay/battle-engine.md). |
| D025 | Accepted | The host resolver is deterministic from a seed and accepted inputs. It reads no clock and no global random source. Clients send bounded rhythm accuracies (0..1) and the host rejects illegal, duplicate, late, too-early and out-of-range requests. |
| D026 | Accepted | Team combos, enemy guard and telegraphed surge, status stacking, downed/revive/calm-down and idle/away handling use the numbers in the battle engine document. They are tuning values for the prototype, not final balance. |

## Recording a decision

Link the issue, describe the selected option and its consequences, and update the affected subsystem document. Retain the retired option when its tradeoff helps explain the outcome. A draft does not become accepted because it appears in a file.
