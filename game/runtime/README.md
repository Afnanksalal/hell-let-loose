# Runtime

Runtime code. Authoritative state is kept apart from presentation, so the same result can be reproduced on every client.

| Folder | Holds |
| --- | --- |
| `core/` | Phase and phase machine, resource registry and content, locale, item ledger, schema checks, save codec and store, player data, `CampaignState` |
| `session/` | Host-authoritative phase loop and rhythm score intake |
| `net/` | Connection, peers, request and event channel |
| `game/` | The main scene controller, loop rules, save facade, settings and UI cards |
| `story/` | Storylets, selector, engine, journal, validator, explorer, votes and narration (see the [story engine](../../docs/architecture/story-engine.md)) |
| `identity/` | Character parts, looks, composer, poses, look gate and character view (see the [identity engine](../../docs/architecture/identity.md)) |
| `diagnostics/`, `accessibility/` | Build id, local error log, benchmark report format and performance targets; subtitle size and contrast (see [release engineering](../../docs/release/README.md)) |
| `battle/`, `household/`, `memory/`, `audio/`, `fx/` | One folder per subsystem |

The [foundation core](../../docs/architecture/foundation-core.md) page describes the shared layer. The [Godot architecture](../../docs/architecture/godot.md) page describes responsibilities.
