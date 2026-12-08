# GitHub configuration

The Checks workflow has two jobs.

- **Repository checks**: Markdown lint, local documentation links, `gdformat --check` and `gdlint` on `game/` and `tests/` (gdtoolkit 4.5.0), headless import, the startup smoke test, and the full GdUnit4 suite. Any error in the import or startup log fails the job. GdUnit4 reports go up as the `gdunit-reports` artifact.
- **Runtime coverage**: runs the same suite under gdcov, a Godot 4.7.2 build that records line coverage, using the gdUnit4-coverage plugin 1.0.1. Coverage is limited to `game/runtime`. The job writes a per-file table to the run summary, uploads `coverage.lcov`, and fails below the `COVERAGE_FLOOR` set in the workflow. The plugin and gdcov are downloaded by hash for that job and are not committed; the job enables the plugin and the path filter in its own checkout of `project.godot`.

The Release engineering workflow has two jobs that publish nothing. **Performance benchmark** runs the headless benchmark and fails on a regression against `releases/performance/baseline.json` or a missed target. **Reproducible exports** exports Windows and Linux twice with pinned Godot templates, fails unless the files are identical, starts the Linux build, and uploads the builds, `SHA256SUMS` and the engine notice. Neither job is a required check yet; making them required is a repository setting for the owner (select them after they have reported once on main). See [release engineering](../docs/release/README.md).

See the [testing guide](../docs/process/testing.md) for running the same checks locally and for raising the floor.

Main requires a pull request, passing Repository checks and Runtime coverage, linear history and resolved review conversations. Re-apply `rulesets/main.json` after the first run of the new workflow on main, because a required check must have reported once before it can be selected. Version tags cannot be rewritten or deleted. The rulesets directory records those settings for reproducibility.

Issue templates capture tasks, design decisions and defects. The pull request template asks for scope and validation evidence. Workflow action updates are maintained manually.

The Release workflow is manually requested by the repository owner on main. It validates versioned evidence before publishing. Higher gates require actual build and playtest records.
