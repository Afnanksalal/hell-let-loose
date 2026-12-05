# Changelog

## 0.1.0 (unreleased)

- Wired the household, story and network battle into the live game. The house scene runs on the household engine through a link (needs, suspicion with reasons, powers, the climb out of the crib, the walk home at dawn), the story is offered and settled by the story engine with party votes and narration, co-op battles score from each player's hit log on the host, checkpoints keep the babies' memories, and every client request has its own schema, phase and owner check. One save version (3) holds the household and the story.
- Added the identity engine: characters built from stable part ids (body, face, outfit, hair, headwear) with layer order, attachment points and compatibility rules checked at load; a composer that refuses incompatible looks with reasons and repairs missing content without crashing; idle, move, interact and attack poses as data; a keyboard and controller customization screen reached from the lobby; the look saved in the player's own file (player file version 4, with a migration from version 3; the campaign version is unchanged); and looks sent as part ids that the host checks against its registry (network protocol 3).
- Added host-validated networking: a request protocol with rate limit, request ids, schema, phase and ownership checks; stable player ids with reconnect and a grace period; replicated domains for flags, journal, phase, items and battle with divergence detection and recovery; a host-verified network battle that computes accuracy from the hit log and applies its outcome once; checkpoints on host loss with resume from the lobby; the lobby sends the player's own name and looks. Clients now check every message from the host, which fixes the crash found by the fuzz suite.
- Added the story engine: authored event prerequisites and outcomes checked by a static validator and a day-cycle exploration, participants with fallbacks, interruption and resume, party votes, a journal of objectives and shared or personal clues stored in the campaign save (save version 3, with an upgrade from versions 1 and 2), a narration pipeline with localization keys, subtitles, volume and mute, and the first branching episode (the missing sock) played headlessly through every branch.

- Added the foundation core: a resource registry with stable ids, validation and localization keys; a phase machine with day, sunset, night, dawn and result phases, guards, duplicate-request handling and interruption; an item ledger with atomic ownership; and a versioned save system with schema validation, migration, atomic write, backup and recovery, with the host campaign kept apart from personal player data. Saves written by the first version are migrated on load.

- Integrated the prototype loop: main scene with title, Day, Bedtime, Night battle and Morning report, phase wipes with title cards, solo save and continue, memory fading for moves and habits, and co-op over the lobby (host-run story and battle, every peer plays every chart). Audio, Net and Session are now autoloads.
- Selected Godot and documented the runtime architecture and bootstrap requirements.
- Expanded planning into linked epics and implementation tasks.
- Established the game repository layout for runtime source, scenes, data, interface code, original assets and tests.
- Documented the session loop, battle questions, customization, neighborhood stories and generational progression.
- Added the project board, initial issues, milestones and pull-request workflow.
- Added Markdown and local-link checks, branch protection and version-tag protection.
- Defined release gates and evidence requirements from repository foundation through a playable release.
- Added the copyright notice and contribution policy.
