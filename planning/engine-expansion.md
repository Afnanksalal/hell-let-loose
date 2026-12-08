# Engine expansion plan

Scope: take the prototype engine to production quality across the eight epics in [implementation-plan.md](implementation-plan.md). Engine first. Art stays placeholder-grade and swappable behind stable part and asset IDs.

## Quality bar (applies to every workstream)

- No stubs, no placeholder scripts, no TODO-as-implementation, no dead code paths. A feature either works end to end or is not merged.
- Typed GDScript everywhere. No untyped `var`, no `Variant` leaks across module boundaries.
- Every system has GdUnit4 tests: happy path, edge cases, invalid input, and failure/recovery. Network and save code also has corruption, duplicate, reorder and delay cases.
- Deterministic core: simulation takes a seed and inputs and never reads wall-clock time or global RNG. Presentation is separate from authoritative state.
- Trust boundary: the host validates every client request (type, range, size, rate, phase, ownership). Clients are never trusted. Save files are untrusted input: version-checked, size-capped, schema-validated, atomic write with backup.
- Errors are explicit results, not silent failures. No `push_error` as flow control.
- Headless CI passes: import check, full test suite, lint/format check. No test is skipped or weakened to pass.
- Docs and `decisions/register.md` updated in the same PR. Each epic item closes its GitHub issue with evidence.
- Third-party code or assets only with recorded provenance in THIRD_PARTY.

## Order and why

| Wave | Workstreams | Why this order |
| --- | --- | --- |
| 1 | F1 Foundation core, F2 Battle engine, F3 Quality gate | Everything else depends on stable data IDs, phase machine, save format and a deterministic battle core. F3 makes the bar enforceable before more code lands. |
| 2 | N Network authority, H Household, S Story engine | Need Wave 1 contracts. They are independent of each other. |
| 3 | I Identity engine, G Generations and memory | Need save, data and story contracts. |
| 4 | R Release: performance, accessibility, builds, playtest tooling | Measures the finished engine. |

## Workstreams

### F1 Foundation core (issues #23, #22, #21, #20, #43)

- Resource registry: stable IDs, duplicate and missing reference validation, load without file-order dependence, localization keys.
- Phase state machine: day, sunset, night, dawn, result with explicit guards, idempotent duplicate requests, interruption at boundaries. Authoritative state separate from scenes.
- Interaction system: inspect, pick up, use, put down with atomic ownership (no duplication or loss).
- Save system: versioned schema, migration hook, corrupt and unsupported data responses, atomic write, backup, separation of campaign (host) and personal (player) data.

### F2 Battle engine (issues #31, #28, #29, #30)

- Pure deterministic resolver: participants, legal actions, ordering, reject illegal, duplicate and late actions.
- Status effects: timing, duration, stacking, removal. Downed and recovery. Team combos. Total defeat outcome.
- One enemy with readable intent and a cooperative objective. Party scaling from 1 to 6 with idle-player handling.
- Rhythm step stays client-judged against the host clock; the resolver accepts only bounded accuracy values.
- Headless simulation harness that plays thousands of seeded battles to catch invariant breaks.

### F3 Quality gate

- CI: headless import, GdUnit4 full run, gdformat and gdlint check, coverage report for runtime code.
- Test helpers: seeded RNG, fake clock, fake transport with delay, drop, duplicate and reorder.
- Fuzz tests for save loading and network message parsing.
- Docs: testing guide, definition of done tied to this bar.

### N Network authority (issues #6, #40, #41, #42)

- Host-validated request protocol with schema, size, rate and phase checks. Session player IDs. Lobby and ready states.
- Replication of phase, flags, items, battle results. Divergence detection and recovery under delay.
- Disconnect, reconnect and host-loss checkpoints. No reward duplication on retry. Real two-process test.

### H Household (issues #4, #24, #25, #26, #27)

- Needs, parent routines, suspicion with explained causes, crib escape and return, behavior-to-power link that matters in battle.

### S Story engine (issues #37, #36, #38, #39, #5)

- Event prerequisites and persistent outcomes, no contradictory branches, journal and clues, narration and subtitle pipeline, one full branching episode.

### I Identity engine (issues #35, #32, #34, #3)

- Part composition by stable IDs, layer order, compatibility rules, save and restore, customization UI with keyboard and controller focus. Placeholder art behind the IDs.

### G Generations and memory (issues #44, #45, #46, #47, #7)

- Rewards with duplication safety, age transitions, mixed-age parties, memory fade and recovery separate from collections, inheritance contract with migration and recovery plan before irreversible transitions.

### R Release (issues #8, #48, #49, #50, #51)

- Performance targets and profiling, accessibility review, reproducible exports with hashes, notices, recovery docs.

## Process per workstream

1. Branch `eng/<id>-<name>` from `feat/prototype`, one worktree under `D:\hll-worktrees`.
2. Read AGENTS.md, CONTRIBUTING.md, the epic file, and this plan first.
3. Commit in small steps with issue references. Run the full suite before each push.
4. Push the branch. Report issues closed, tests added, and any contract change needed. Do not edit another workstream's owned paths.
5. Integrator reviews, merges, re-runs the full suite, then opens the PR.
