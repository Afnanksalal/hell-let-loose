# Testing guide

This guide explains how to run the project checks locally, how to write tests that meet the [quality bar](../../planning/engine-expansion.md#quality-bar-applies-to-every-workstream), and what CI enforces. The [definition of done](definition-of-done.md) says which evidence a change needs.

## Tool versions

| Tool | Version | Source of the pin |
| --- | --- | --- |
| Godot | 4.7.2 | `GODOT_VERSION` in `.github/workflows/checks.yml` |
| GdUnit4 | 6.2.3 | `addons/gdUnit4`, committed |
| gdtoolkit (`gdformat`, `gdlint`) | 4.5.0 | `GDTOOLKIT_VERSION` in `.github/workflows/checks.yml` |
| gdUnit4 Coverage plugin and gdcov | 1.0.1 and 4.7.2-stable | `COVERAGE_PLUGIN_VERSION` in `.github/workflows/checks.yml` |

Change a pin in the workflow, in this table and in [THIRD_PARTY](../../THIRD_PARTY.md) in the same pull request.

## Run the checks locally

Install the format and lint tools once:

```powershell
python -m venv ..\gdtoolkit-venv
..\gdtoolkit-venv\Scripts\pip install gdtoolkit==4.5.0
```

Then, from the repository root:

```powershell
$env:GODOT_BIN = "<path to Godot 4.7.2 console exe>"
..\gdtoolkit-venv\Scripts\gdformat --check game tests   # drop --check to rewrite files
..\gdtoolkit-venv\Scripts\gdlint game tests
& $env:GODOT_BIN --headless --path . --editor --import
& $env:GODOT_BIN --headless --path . --quit-after 120 -- --smoke-test
& $env:GODOT_BIN --headless --path . -s res://addons/gdUnit4/bin/GdUnitCmdTool.gd --add tests -c --ignoreHeadlessMode
```

Import again after adding or renaming a `class_name` script, or the new class is not found. Do not pass `-d` to the test command: with the debugger attached, a script error stops a headless run at a breakpoint and the run hangs. Without `-d`, GdUnit4 fails the test that raised the error.

To run one area, replace `tests` with a folder or file, for example `--add tests/fuzz`.

## What CI enforces

The `Checks` workflow runs on every pull request and on pushes to main.

- **Repository checks**: Markdown lint and local links, `gdformat --check` and `gdlint` over `game/` and `tests/`, headless import and startup with no `ERROR:` or `SCRIPT ERROR:` in the logs, and the full GdUnit4 suite. A skipped, failing or erroring test fails the job.
- **Runtime coverage**: the same suite under gdcov, line coverage of `game/runtime` only. The job fails below `COVERAGE_FLOOR`. The floor starts below the measured baseline so that unrelated work does not trip it. Raise it in the same pull request that adds tests; never lower it to make a change pass.

Both jobs are required checks on main. See [GitHub configuration](../../.github/WORKFLOWS.md).

### Coverage locally

Coverage needs the gdcov runner, which is a patched Godot build, and the plugin. Neither is committed. To reproduce the CI number on Windows, copy the repository to a scratch folder, unpack the [gdUnit4-coverage release](https://github.com/godot-gdunit-labs/gdUnit4-coverage/releases/tag/v1.0.1) into its `addons/`, enable `res://addons/gdunit4_coverage/plugin.cfg` in `project.godot`, add `filter/include_paths=PackedStringArray("res://game/runtime/")` under `[gdunit4_coverage]`, and run the suite with the gdcov executable and `-- --gdunit4-coverage` after the test arguments. The LCOV file is written to the project's `user://coverage/coverage.lcov`. Do not commit the plugin or the `project.godot` edits.

## Writing tests

Put suites in `tests/<area>/test_<subject>.gd` extending `GdUnitTestSuite`. Name tests for the behavior, such as `test_duplicate_request_does_not_double_reward`. Every system needs:

1. The happy path.
2. Edge cases: empty, minimum, maximum, boundary values.
3. Invalid input: wrong types, out-of-range values, unknown IDs.
4. Failure and recovery: a refused action leaves state unchanged, and the next valid action still works.
5. For network and save code: corruption, duplicate, reorder and delay cases.

Rules:

- Simulation code takes a seed and inputs. Tests pass an `HllTestRng` and an `HllFakeClock`; they do not call `randi()`, `Time.get_ticks_msec()` or `await get_tree().create_timer(...)` to make logic work.
- Do not weaken or skip a test to get a green run. Fix the code or raise the problem.
- Assert on results (a returned error, an unchanged state), not on `push_error` output.
- Tests that write files use `user://` paths and delete them in `after_test`.
- Typed GDScript applies to tests too.

## Test helpers (`tests/support`)

| Helper | Purpose |
| --- | --- |
| `HllTestRng` | Seeded generator that never touches the global RNG. `int_in`, `float_in`, `chance`, `pick`, `shuffled`, `bytes`, `text`, and `fork(label)` for an independent derived stream. |
| `HllFakeClock` | Manual time. `schedule(delay_msec, callable)`, `cancel(id)`, `advance(msec)` runs due callbacks in time order, `advance_until_idle()`, `now_msec`. |
| `HllFakeTransport` | In-memory message transport on a fake clock and seeded RNG. `register(endpoint, receiver)`, `send(from, to, message)`, per-direction `Link` with delay, jitter, drop, duplicate and reorder rates (`Link.delayed`, `Link.lossy`, `Link.hostile`), `drop_next`, `set_partitioned`, counters and a `delivery_log`. Messages are deep-copied on send and delivery. |
| `HllCampaignDriver` | A seeded solo campaign played headless through the game's own layers, with `HllCampaignHome` (day, bedtime, dawn) and `HllCampaignNight` (the battle). `play_day`, `play_until_ending`, `resume`, `section_digests`. See [campaign driver](../progression/campaign-driver.md). |
| `HllFuzz` | Input generators: `random_variant`, `mutate_variant`, `mutate_bytes`, `deeply_nested_json`, hostile string and number lists, and `env_seed` / `env_iterations`. |

Example: a reorder and duplicate test for a message handler.

```gdscript
var clock := HllFakeClock.new()
var rng := HllTestRng.new(7)
var wire := HllFakeTransport.new(clock, rng)
wire.register(1, host.handle_message)  # func(from: int, message: Variant) -> void
wire.set_default_link(HllFakeTransport.Link.hostile())
for i in 50:
  wire.send(2, 1, {"request_id": i, "kind": "claim_reward"})
  clock.advance(5)
clock.advance_until_idle()
# Each request ID was applied once, whatever order and duplicates arrived.
```

The helpers have their own tests in `tests/support/test_support_*.gd`. A change to a helper must keep them green, because other suites rely on its behavior.

## Release checks (`tests/release`)

The release tests run in the full suite. They cover the build id, the error log, the benchmark report format, a quick run of the real benchmark, the keyboard and controller audit, subtitle settings, and third-party notices. The full benchmark is a scene, not a test; see [performance](../release/performance.md#run-it) for the headless and windowed commands. Moving screen text into the locale catalogue shrinks the baseline in `tests/release/ui_text_baseline.json` (see [accessibility](../release/accessibility.md)).

## Fuzz tests (`tests/fuzz`)

Fuzz suites feed damaged input to the trust boundaries and require a clean refusal: an empty result or a well-formed one, the session still alive, and no script error. They are deterministic. A failure message names the seed and iteration. Replay with `HLL_FUZZ_SEED=<seed>` and explore longer with `HLL_FUZZ_ITERATIONS=5000`; the defaults stay small enough for every pull request.

Each suite attacks a target file, so retargeting never touches the suite:

- `fuzz_save_target.gd`: `valid_documents()` builds real save files through the save code, `load_bytes()` hands bytes to the loader, and `problem_with()` states what a loader result must satisfy. When the save format or loader entry point changes, edit these three functions.
- `fuzz_net_target.gd`: lists the RPC endpoints a client sends to the host and the host sends to clients, builds arguments, and checks the session invariants. When a message is added, renamed or changes arity, edit the endpoint tables.

Messages travel over a real loopback ENet connection through `HllTestRig`, so the engine's own decoding is part of what is tested. A new message type needs an endpoint entry and a test that its handler rejects wrong types, ranges and sizes.

## Finding a flaky test

Run the area in a loop with the same seed. Common causes are real time (`create_timer`, tick counts), the global RNG, a port reused by another test, and a file left in `user://` by an earlier test. Replace real time with `HllFakeClock` and the global RNG with `HllTestRng`, and give each test its own file and port. A flaky test is a defect; do not retry it in CI.
