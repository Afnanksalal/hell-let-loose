# Release engineering

How the game is measured, built, checked for access and supported. These documents back issues [#50](https://github.com/Afnanksalal/hell-let-loose/issues/50), [#51](https://github.com/Afnanksalal/hell-let-loose/issues/51), [#49](https://github.com/Afnanksalal/hell-let-loose/issues/49) and the groundwork for [#8](https://github.com/Afnanksalal/hell-let-loose/issues/8) and [#48](https://github.com/Afnanksalal/hell-let-loose/issues/48). They record what is measured and automated now, and what is still open. Nothing here is a release: no tag or release is published, and a gate needs its own evidence ([release gates](../process/release-gates.md)).

| Document | Covers |
| --- | --- |
| [Performance](performance.md) | Targets, reference hardware, network conditions, the benchmark, the baseline and measured numbers |
| [Builds](builds.md) | Supported platforms, export presets, template pinning, reproducible exports and hashes |
| [Accessibility and input](accessibility.md) | Keyboard and controller reach, subtitle settings, the automated audit, findings and limits |
| [Known issues](known-issues.md) | What is wrong or missing in the current build |
| [Save backup and recovery](save-recovery.md) | Where saves and logs live, how recovery works, how to back up and restore, what to send in a report |
| [Playtest kit](playtest-kit.md) | Capturing the build id, the session script and the observation template |

## What CI runs for this

The `Release engineering` workflow (`.github/workflows/release-engineering.yml`) has two jobs. `Performance benchmark` runs the headless benchmark and fails on a regression against the committed baseline or a missed target. `Reproducible exports` builds Windows and Linux twice, fails unless the bytes are identical, starts the Linux build, and uploads the builds with `SHA256SUMS` and the engine notice. The checks in `tests/release` run in the normal GdUnit4 suite of the `Checks` workflow.

## Decisions

D090 to D099 in the [decision register](../../decisions/register.md).
