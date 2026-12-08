# Wave 5 worker brief (shared)

Read first: `AGENTS.md`, `planning/engine-expansion.md` (quality bar), `planning/content-expansion.md` (owner direction, progressive engine, W1-W9 split, shared interfaces), `docs/process/testing.md`, `docs/architecture/foundation-core.md`, `decisions/register.md`.

Godot: `D:\Development Tools\Godot\4.7.2\godot.cmd`. In a fresh worktree run `--headless --editor --import --quit` first. Always run Godot with `--quit` or `--quit-after` and a shell timeout so it cannot hang. Do not list `addons/` or `.godot/`.

## Rules

- Production quality. No stubs or placeholders, typed GDScript throughout, and never weaken or skip a test.
- Content must be deterministic from seed and state. The host validates every client request.
- Content is data loaded through `HllRegistry`, with localization keys. Validate it in the smoke test, and regenerate `en.json` with `HllContent.base_catalogue_json`.
- Humor must be very funny, kid-safe in tone. Gross-out and slapstick are fine. No real brands or people.
- Novelty means generators build content from parts. Authored pieces are seeds, not the whole pool.
- Stay inside your owned folders. Touch shared files only at small hook points, and list every such edit in your report.
- Do not bump save `CURRENT_VERSION`. Give your module a campaign section with `to_dict`/`from_dict`, a schema and a default. Test it standalone, including fuzzing. The integrator adds the version bump and the migration.
- If you need another worker's interface (`HllFightSequence`, `HllNovelty`, `HllUnlocks`) before it exists, code against the interface in `content-expansion.md` behind a small adapter in your folder. Note this in your report.
- Use only your own decision ID range in `decisions/register.md`.
- Tests: happy path, edge cases, invalid input, recovery, and a seeded property test. Import, smoke and the full suite must pass with 0 failures and 0 errors. `gdformat --check` and `gdlint` must be clean on your files.
- Commit in small steps. Push with `git push origin <your branch>`, never to `feat/prototype`, `main` or `eng/wave*`.
- Final report: what you built, test count, edits outside your folders, and interface notes.

Another worker is merging in `D:\hll-worktrees\eng-w3`. Never touch it.
