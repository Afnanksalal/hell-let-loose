# Structure

| Path | Holds |
| --- | --- |
| `game/runtime/` | Production GDScript |
| `game/scenes/` | Scene composition |
| `game/data/` | Authored definitions (moves, items, story pieces) as Resources |
| `game/ui/` | Interface code |
| `assets/` | Original art and audio. Record each in `assets/provenance.md` |
| `tests/` | GdUnit4 suites, mirrored by area (`tests/smoke/`, `tests/battle/`, ...) |
| `docs/` | Design and architecture. Update with each change |
| `decisions/register.md` | Decision log. Update when a choice changes |
| `addons/gdUnit4/` | Third-party test plugin. Do not edit |

Naming: snake_case files and resource paths, PascalCase nodes, typed GDScript everywhere.
Keep `.uid` files in git. Never commit `.godot/`, `build/`, `reports/`.
