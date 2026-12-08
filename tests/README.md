# Game tests

Tests use [GdUnit4](https://github.com/godot-gdunit-labs/gdUnit4) 6.2.3, installed in `addons/gdUnit4`. Put suites in a folder per area, such as `tests/smoke/`.

Run all tests from the repository root:

```powershell
$env:GODOT_BIN = "<path to Godot console exe>"
.\addons\gdUnit4\runtest.cmd -a tests -c
```

CI runs the same suites headless (`--headless ... GdUnitCmdTool.gd --add tests -c --ignoreHeadlessMode`) after the import and startup check. Reports go to `reports/`, which is not committed.

The areas are `core` (phase machine, registry, locale, item ledger and session phases), `save` (codec, store, facade and fuzzing of save loading), `net`, `game`, `battle`, `story` (validator, engine, journal, save, narration, the episode playthrough and a seeded random-play property test), `household`, `memory`, `world` (unlocks, discovery tree, day generator, world memory, the saved section and its hooks), `audio`, `fx` and `smoke`. Tests that write files use their own `user://test_*` paths and remove them afterwards. Fuzz tests use fixed seeds so a failure reproduces.

Early coverage should exercise phase transitions, battle resolution, behavior effects, save/load and authoritative state across two clients. Integration tests should verify consequences between day, night and the following day.

Shared helpers (seeded RNG, fake clock, fake transport, fuzz generators) are in `tests/support/` and fuzz suites are in `tests/fuzz/`. See the [testing guide](../docs/process/testing.md) for the full workflow, CI checks and coverage.

Documentation style and links are checked separately by GitHub Actions.
