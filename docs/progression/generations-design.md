# Rewards, memory, aging and generations

Status: implemented as the engine for epic #18 (issues #7, #44, #45, #46, #47). Decisions D080 to D087 are accepted. D088 and D089 are open and listed at the end. Content in the data files is placeholder-grade; the mechanics are the part that is fixed.

Code: `game/runtime/progression/` and `game/runtime/memory/`. Data: `game/data/progression/rewards.json` and `game/data/aging/` (`memory_rules.json`, `stages.json`, `inheritance.json`, `default_aging.tres`). Tests: `tests/progression/` and `tests/memory/`.

## What each part owns

| Data | Owner | Where it is saved | Touched by forgetting or aging |
| --- | --- | --- | --- |
| Toy parts, nightmare essence, owned upgrades, paid reward ids | Campaign (host) | Campaign save, `progression` section | No |
| Stickers, bought cosmetics, paid reward ids | Each player | `user://progress_v1.json` (kind `progress`) | No |
| Name, looks, unlocks | Each player | `user://player_v1.json` (unchanged schema) | No |
| Memory strength | Campaign (host) | `memory` and `habits` tables | Yes, only this |
| Why a memory exists | Campaign (host) | `chronicle` section | Only its recovery counters |
| Aging stage, generation, archives, heirlooms | Campaign (host) | `legacy` section | Stage only |

## Rewards and equipment (#44, D080, D081)

A resource exists only if the data states what it is for. The shipped model has three.

| Resource | Owner | Paid by | Used for |
| --- | --- | --- | --- |
| Toy parts | Campaign | Night battles | Every equipment upgrade |
| Nightmare essence | Campaign | Won night battles | The function part of an upgrade |
| Stickers | Player | Won night battles, finished story episodes | Cosmetics |

Story tokens and trust from the [resource study](economy-and-unlocks.md) are not in the model, because nothing needs them yet (D089).

An upgrade adds a function. `rattle_shockwave` adds `shockwave` (battle), `wagon_hitch` adds `carry_extra` and `wagon_lantern` adds `night_sight` (household). `HllCampaignProgress.has_function(id)` is the question a consumer asks. The battle and household engines call it where they apply the function; that wiring belongs to the integrator (see the contract list in the report).

### Duplication and loss

- A payout has a reward id: `g<generation>_d<day>_<mission>_a<attempt>`. `HllProgressHost.report_outcome` builds it from what the host saw. A reward id pays once, whatever the outcome sent later. A repeat is `DUPLICATE` and changes nothing.
- A retry of a failed mission is a new attempt and earns its own reward once. A won mission is not paid again.
- A lost mission pays the small share in the table. An abandoned one pays nothing and is still settled. No outcome removes anything; only a bought upgrade spends.
- A grant above a cap is clipped and the clipped amount is returned in the result.
- Clients can only send `buy_upgrade`. A request is checked for shape, size, sender, phase (day or sunset), rate and request id. A request id is handled once per player, so a retry after a reconnect gets the stored answer.
- Personal rewards leave as one notice per actor. `HllPersonalProgress.apply_notice` checks it against the data and applies each reward id once. A notice for a campaign resource is refused.

## Memory (#46, D082, D083)

`HllMemoryBook.ingest` turns a real event into a memory. Events are built by `HllMemoryEvents` from what the game already reports.

| Event | Source | Makes |
| --- | --- | --- |
| `story_choice` | A `choice` entry in the campaign journal | `story_<storylet>` (story) |
| `household_verb` | An accepted household request | The `dog` or `sneak` habit |
| `battle_move` | A move the host accepted | The move id (skill) |
| `battle_end` (won) | `HllBattleEngine.result()` | `foe_<enemy>` (foe) |
| `friendship` | A relationship the story or household sets up | `friend_<name>` (friend) |

A repeat of the same event id is counted once. A different event for a known memory reinforces it. The kinds, their start strength, fade and gain scales and the rules above are data. `HllMemory` keeps the strength and the fade rule of D016; a kind only scales them.

### Forgetting

A memory at 0 is forgotten. Forgetting changes that strength and nothing else. The book has no reference to collections, cosmetics, upgrades, items, personal files or saves. `tests/memory/test_forgetting_separation.gd` runs 600 days and seeded random play and requires every save section outside the memory tables, the personal progress, the player data and every non-memory quality to be unchanged.

A forgotten memory keeps its chronicle record. Repeating the event does not revive it. A keepsake of the memory's kind brings it back to `restore_to` (0.35), at most three times, with a three-day cooldown, once per event id. `HllMemoryBook.finale_references()` lists every record with `remembered` and `cited`. The finale can refer to any record as something that happened. It can present a memory as still recalled only when `cited` is true (strength at or above 0.25).

## Age transitions and mixed parties (#45, D084, D085)

The trigger is not a session count. `age_days` rises once per finished day. A character moves up one stage only at dawn, and only when all of these hold: enough days (`min_age_days` of the next stage), enough `milestone_*` flags set by the story, and `min_days_between` days since the last change. A short session that ends before dawn changes nothing. `HllAgeTransition` writes only the stage, a `stage_<actor>` quality and one journal entry.

For friends at different stages `HllMixedParty.resolve` always gives a result when the party can play at all. The scene is built for the youngest stage. A friend within `max_peer_gap` (1) stages is a peer. A friend further ahead is a mentor at 0.75 power, and the youngest get a 0.1 assist bonus while a mentor is present. Each friend keeps their own stage and looks. An empty party, more than six or an out-of-range stage is refused with a reason.

### Requirements per stage

Only infancy exists as playable content (`committed: true` in `stages.json`). The rest are placeholders until D089 is decided.

| Stage | Committed | Content | Customization | Scene |
| --- | --- | --- | --- | --- |
| Infancy | Yes | The current game | Current parts | The house |
| Toddlerhood | No | Open | Open | Open |
| Childhood | No | Open | Open | Open |
| Adolescence | No | Open | Open | Open |
| Adulthood | No | Open | Open | Open |

## Finale and inheritance (#47, D087)

Nothing irreversible happens before the previous generation is archived and verified.

1. Check the finale flag is set, a character is at the final stage, the ending is a known study and the payload fits the save schema.
2. Archive: write the whole finished save to `<save>.gen<N>.archive`.
3. Verify: read the archive back and compare its digest with the save's.
4. Build the next generation's payload and check it fits the schema.
5. Commit: write it with the atomic store (the previous save stays as `.bak`), read it back and check the generation. If it does not read back, restore from the archive.

`restore(path, N)` writes archive N back as the save. It checks the archive against the digest the current save recorded. Without a readable current save it restores the archive as it stands. Archives are never deleted by the game, and `HllSave.delete` does not remove them.

| Kind | What happens |
| --- | --- |
| Transfers | Personal files (never opened). Equipment upgrades. World flags listed in `inheritance.json`. Item kinds listed there (none yet). |
| Archives | The whole finished save. The chronicle records, kept in the new save as heirlooms (newest 64; older ones stay in the archive). |
| Starts fresh | Day count, journal, story progress, household needs, memories, habits, resource balances, paid reward ids. |

A new generation uses a new generation number in its reward ids, so an old id cannot match.

## Migration

The campaign save is version 4 (D086). The v3 to v4 step adds `progression`, `legacy` and `chronicle` in their first-generation form and keeps everything else. Version 1, 2 and 3 fixtures are in `tests/progression/fixtures` and load through the whole chain. A save with an upgrade or balance the data does not allow is refused when loaded.

## Open decisions

D088 and D089 in the [register](../../decisions/register.md) hold these. None of them is decided by the code.

- Which ending ships, where the next generation becomes playable and whether former characters return as adults.
- Day counts and milestones per stage and which stages the first game commits.
- The equipment and cosmetic lists, every cost and grant, and whether story tokens or trust become resources.
- Which keepsake kinds exist, the recovery limits and the cite threshold.
- Which world flags and item kinds carry to the next generation.
