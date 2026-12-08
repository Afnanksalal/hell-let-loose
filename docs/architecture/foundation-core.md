# Foundation core

The shared layer under the session loop, battles and story: data identity, the phase machine, item ownership and saves. It lives in `game/runtime/core/`, with the campaign save facade in `game/runtime/game/hll_save.gd`. Nothing here reads a clock or a global random generator, and nothing depends on a scene.

Decisions: [D024](../../decisions/register.md) to [D027](../../decisions/register.md).

## Resource registry

`HllRegistry` finds every authored Resource by a stable `(kind, id)` pair. `HllContent` declares the game's kinds and where their files live.

| Kind | Class | Folder | References |
| --- | --- | --- | --- |
| `move` | `HllMove` | `game/data/moves/` | `status_id` is a `status` |
| `status` | `HllStatus` | `game/data/moves/statuses/` | none |
| `enemy` | `HllEnemy` | `game/data/moves/enemies/` | `moves` and `weakness` are `move` ids |
| `storylet` | `HllStorylet` | `game/data/story/` | each choice's `follow_up` and the `fallback_id` are `storylet` ids; journal entries name a `clue` or an `objective` |
| `clue` | `HllClue` | `game/data/story/clues/` | `objective` is an `objective` |
| `objective` | `HllObjective` | `game/data/story/objectives/` | none |
| `narration` | `HllNarrationLine` | `game/data/story/narration/` | `after_clue` is a `clue`, `after_choice` names a `storylet` |

Rules:

- An id is lower snake case, at most 64 characters, and equals its file name.
- An id used twice in one kind is a conflict. Every Resource that claims it is dropped and the report names each file, so the outcome never depends on which file was read first.
- Files and `add` calls can come in any order and give the same registry and the same problem list.
- `validate()` returns sorted problems: unreadable files, wrong class, bad id, conflicts and references to ids that do not exist. `HllContent.check()` adds the story validation ([story engine](story-engine.md)) and the localization check. The `--smoke-test` run fails when either finds a problem.

### Localization keys

A key is `kind.id.field`, for example `move.binky_blast.name` or `storylet.day_vase_wobble.choice_0_label`. The authored Resource keeps its text in the authoring language (`en`), and `game/data/locale/en.json` is the catalogue of those texts. `HllRegistry.check_locale` reports keys the content needs and the catalogue lacks, catalogue keys no Resource uses, and texts that drifted from their Resource. `HllLocale.text(key, fallback)` returns the authored text when a translation is missing, so a missing translation never breaks play.

After changing authored text, regenerate the catalogue from `HllContent.base_catalogue_json(HllContent.load_all())` and commit it with the content.

Catalogues are untrusted input: capped at 4 MiB and 50000 strings, with checked keys, languages and text lengths.

## Phase machine

`HllPhaseMachine` is the authoritative phase. Scenes present what it reports.

```text
DAY -> SUNSET -> NIGHT -> DAWN -> RESULT -> DAY (day + 1)
          \-------------^   (SUNSET may go straight to DAWN when the baby is caught in bed)
```

`Phase.Id` also keeps the original names: `BEDTIME` is `SUNSET` and `MORNING` is `DAWN`. They have the same values, so storylets and code written with the old names keep working. `Phase.ORDER` lists the four phases that can carry storylets; `Phase.CYCLE` lists all five.

Every request is checked in this order: running, interrupted, valid target, requester serial, allowed edge, guards.

| Result | Meaning |
| --- | --- |
| `APPLIED` | The machine moved. |
| `DUPLICATE` | The machine was already there: same request id, an older serial, or the current phase. Succeeds and changes nothing. |
| `NOT_RUNNING`, `INTERRUPTED` | Refused until started or resumed. |
| `INVALID_TARGET`, `INVALID_SERIAL` | Not a phase, or a serial the machine has not reached. |
| `NOT_ALLOWED`, `GUARD_FAILED` | The edge does not exist, or a guard returned a reason. |

`serial` counts changes. A requester sends the serial it acted on, so two requests from the same phase move the game once. `interrupt(reason)` freezes the machine at its last boundary; `resume()` reports the phase to restart from its beginning. `sync` applies the host's phase on a client and announces a change only once. `to_dict` and `restore` carry the state through a save and refuse anything malformed.

`HllSession` owns the networked machine. A timer that fires after the phase moved on does nothing, and a new connection resets the client machine so a stale phase cannot hide the host's. The solo game uses its own machine, with the campaign owning the day counter, and its `_phase_done` only takes effect once per phase.

The result phase is where the morning report is shown and the day is saved. Dawn plays the morning storylet.

## Item ledger

`HllItemLedger` holds every item in exactly one place: a world spot, an actor's hands, or gone (used up). Operations are `inspect`, `pick_up`, `use`, `put_down` and `give`.

- Each operation checks everything first and then changes one place, so an item is never in two places and never lost. Two actors going for one item are served in arrival order and the second is told it is not available.
- Each takes a request id. A repeat returns the first answer with `duplicate` set and does nothing. Apply the effects of a use only when `duplicate` is false.
- The host supplies the actor, the measured distance and the phase. A client payload only names the verb, item, spot and recipient; `apply_request` refuses unknown fields, bad ids and oversize request ids.
- Item kinds set pickable, consumable, usable in the world, usable phases, reach and the storylet-format effects of a use.
- `remove_actor` puts everything an actor holds down at a spot, all or nothing. `release_absent` does the same for holders that are not present after a load.
- `restore` validates a saved ledger before changing anything, and `check_invariants` reports any broken rule.

## Saves

| Class | Job |
| --- | --- |
| `HllSchema` | Declarative checks of untrusted plain data, with the path of the first problem |
| `HllSaveCodec` | File text to payload and back: envelope, checksum, version, migration, schema |
| `HllSaveStore` | Files: size cap, atomic write, backup, recovery |
| `HllSave` | The host's campaign save, as the game calls it |
| `HllPlayerData` | One player's name, looks and unlocks, in their own file |

A file is `{"format": "hll.save", "version": 3, "kind": "campaign", "sha256": "...", "payload": "<JSON text>"}`. The checksum covers the payload text exactly as written.

| Kind | Owner | Path | Holds |
| --- | --- | --- | --- |
| `campaign` | The host (or solo player) | `user://save_v1.json`, `user://save_coop_v1.json` | Campaign qualities and journal, both memories, item ledger, household, story journal |
| `player` | One player on their own machine | `user://player_v1.json` | Name, character look (part ids and colour indices), unlocked cosmetic ids. Its own version line, `PLAYER_VERSION` 4; version 3 files (onesie and skin) migrate. See [identity engine](identity.md) |

The two kinds have different schemas and a file of one kind is refused as the other (`WRONG_KIND`). A co-op client never writes the host campaign.

Loading checks, in order: size cap (4 MiB campaign, 64 KiB player), text, JSON, format marker, version, kind, checksum, migration, schema. Each failure has its own status.

| Status | When | What happens |
| --- | --- | --- |
| `MISSING` | No file | New game |
| `TOO_LARGE` | Over the cap | Not read; falls back like `CORRUPT` |
| `CORRUPT` | Not JSON, wrong marker, checksum mismatch, failed migration | Falls back to the temp file, then the backup |
| `INVALID` | Fits the format but not the schema | Falls back like `CORRUPT` |
| `UNSUPPORTED` | Saved by a newer version, or no migration path | Reported. Never replaced and never swapped for an older backup |
| `WRONG_KIND` | A player file where a campaign file is expected | Reported, never replaced |
| `IO_ERROR` | The file cannot be opened or read | Falls back |

A write encodes and validates first, writes `<path>.tmp`, reads it back, keeps a valid current file as `<path>.bak` (a damaged one is set aside as `<path>.corrupt`), then renames the temp file into place. A crash at any step leaves the old file, or a backup plus a valid temp file, and `read` finds them. `HllGame.load_notice` carries the message when a continue could not load the save as written.

### Migration

`HllSaveCodec.CURRENT_VERSION` is 3. A migration is `register_migration(from_version, step)`; the step receives a copy of the payload and returns the payload for the next version, or anything else to fail. Steps run in order until the current version, then the schema of the current version applies. Version 1 files (no envelope) migrate to version 2 by gaining an empty item ledger. Version 2 files migrate to version 3 in one step that adds both new sections: the household of a game that has not started (needs, suspicion, powers and escape state, see [household engine](../gameplay/household-engine.md); the game starts a new household when the saved one does not match its party) and an empty story journal ([story engine](story-engine.md)). A version 1 file therefore passes through both steps. To change the format: raise `CURRENT_VERSION`, register the step from the old version, update the schema and add a fixture file of the old version to the tests.

## Tests

`tests/core/` covers the machine, session, registry, locale and ledger. `tests/save/` covers the codec, store, facade, the game's reaction to unusable saves and fuzzing of save loading: mutated bytes, random bytes, random JSON-like text, valid envelopes around random data, deep nesting and extreme numbers. Loading must return a status and any data it accepts must pass the schema and build the live objects.
