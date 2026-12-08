# Acceptance and evidence

Every change meets the engineering quality bar in the [engine expansion plan](../../planning/engine-expansion.md#quality-bar-applies-to-every-workstream). The sections below say what evidence each kind of change needs. How to run the checks is in the [testing guide](testing.md).

## Every runtime change

- CI is green: format and lint, headless import and startup, the full GdUnit4 suite and the runtime coverage floor. No test is skipped, deleted or weakened to pass.
- Code is typed GDScript with no untyped `var` and no `Variant` passed across module boundaries.
- The simulation is deterministic: it takes a seed and inputs, and never reads wall-clock time or the global RNG. Presentation stays separate from authoritative state.
- Failures are explicit results, not silent failures and not `push_error` as flow control.
- Tests cover the happy path, edge cases, invalid input, and failure with recovery.
- The affected documents and the [decision register](../../decisions/register.md) are updated in the same pull request.
- Third-party code or assets have provenance recorded in [THIRD_PARTY](../../THIRD_PARTY.md).
- The pull request links the issue, names the Godot version, and gives reproduction steps and test results.

## Design decisions

Record the selected option, the tradeoff, the issue and affected documents. A comparison alone is unfinished if later tasks still cannot tell which behavior to implement.

## Shared state and network code

- The host validates every client request for type, range, size, rate, phase and ownership. Tests send a request that fails each check and confirm state is unchanged.
- Tests cover duplicate, reordered, dropped and delayed messages using the fake transport, and a reward or other effect is applied once.
- A message parser has a fuzz endpoint in `tests/fuzz/fuzz_net_target.gd`.
- Shared-state changes need two-client evidence, from the loopback rig or a real two-process run.

## Persistence

- Save files are untrusted input: version-checked, size-capped and schema-validated. The loader returns an explicit error for corrupt or unsupported data.
- Writes are atomic with a backup, and campaign data stays separate from personal data.
- Tests cover save and load round trip, migration from each supported earlier version, corrupt and truncated files, and interruption during a write.
- The save loader stays covered by `tests/fuzz/fuzz_save_target.gd`; update the target when the format or entry point changes.

## Art and content

Check representative poses, customization combinations, readability and import behavior. Record authorship and rights. A story event needs a playable or inspectable path through each supported outcome, including a failure or interruption where relevant.

## Release readiness

Link the exact candidate commit, builds, acceptance evidence and known issues. A checklist item is complete only when someone can inspect what supports it. Closing an epic or milestone does not by itself pass the associated release gate.
