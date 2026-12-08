# Builds and exports

Supported platforms, how an export is made, how to tell that it is the same build, and the pins that make it repeatable. Issue [#51](https://github.com/Afnanksalal/hell-let-loose/issues/51). Nothing here publishes a release.

## Supported platforms

| Platform | Architecture | Status |
| --- | --- | --- |
| Windows 10 and 11 | x86_64 | Exported, started in a headless smoke run on the reference machine, played by the developers |
| Linux (glibc desktop) | x86_64 | Exported and started headless in CI only; never played on a Linux desktop |

Not supported: macOS, Web, Android, iOS, ARM builds. The renderer is Compatibility (OpenGL 3), which the reference GPU and most integrated GPUs run. The owner chooses whether to add a platform; a new platform needs a preset, a CI export, a started build and an entry here.

## Export presets

`export_presets.cfg` defines `Windows` and `Linux`.

- Single file: the pack is embedded in the executable (`binary_format/embed_pck=true`).
- Scripts are exported as compressed binary tokens (`script_export_mode=2`).
- `addons/`, `tests/`, `docs/`, `planning/`, `decisions/`, `releases/`, `reports/`, `build/`, `.github/`, `.kiro/` and Markdown files are excluded. The test runner and the GdUnit4 plugin are not in a build.
- `build_info.json` is included. It is written by the export job and holds the commit (see below). It is not committed.
- No icon or version resource is written into the Windows executable (`application/modify_resources=false`), because that step needs an extra tool and would make the output depend on it. The executable therefore shows the Godot icon and no file version. See [known issues](known-issues.md).
- The Windows executable is not code signed. Windows SmartScreen will warn on first start.

## Build id

Every benchmark report and every error log names the build as `<version>+<commit>`, for example `0.1.0+3e58442aa`. The version is `application/config/version` in `project.godot` (a test keeps it equal to `VERSION`). The commit comes from `build_info.json` in the build, or from the `HLL_BUILD_COMMIT` environment variable when running from the editor. A build with neither says `unstamped`; do not accept such a build as evidence.

## Pins

| Part | Pin | Where |
| --- | --- | --- |
| Godot | 4.7.2 stable, Linux zip SHA-256 `cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4` | `GODOT_VERSION` and `GODOT_SHA256` in both workflows |
| Export templates | `Godot_v4.7.2-stable_export_templates.tpz`, SHA-512 below | `TEMPLATES_SHA512` in `release-engineering.yml` |
| GdUnit4, gdtoolkit, coverage tools | See the [testing guide](../process/testing.md) | `checks.yml` |
| Workflow actions | Commit SHAs, updated by hand | The workflow files; a test rejects an unpinned `uses:` |

The templates archive is 1.28 GB. Its SHA-512 is published in the `SHA512-SUMS.txt` file of the godot-builds `4.7.2-stable` release and was checked against a download:

```text
ca4d71c4d7b81dfc15d1a98baa07534aa95b03fdda78a0075b06672e1648d2e5f40980c9adc28d23e1b92e732ee7bf3461997aa804af74ec2fcd7a93ccb84079
```

The export job downloads the archive, checks that hash, and unpacks only the four templates it needs (Windows and Linux, release and debug) into `~/.local/share/godot/export_templates/4.7.2.stable`. To move to another Godot version, change `GODOT_VERSION`, both hashes, this page, `THIRD_PARTY.md` and the testing guide in one pull request, and run the export job; a test fails if the hash here differs from the workflow's.

## Reproducible exports

The export job exports each platform twice into different folders and fails unless the files are byte-identical. On the reference machine two Windows exports of the same commit produced the same SHA-256, and two Linux exports did too (checked with a 2 s gap between exports, so a timestamp would have shown). What makes this hold: the same Godot and templates, the same file list, a build stamp that holds only the commit, and no step that writes the time or the machine name.

A build made on another machine or operating system is not promised to match. The hashes that count are the ones the CI job writes for a commit.

## Hashes

The job uploads an artifact `exports-<commit>` with:

| File | Content |
| --- | --- |
| `hell-let-loose-windows-x86_64.exe` | Windows build |
| `hell-let-loose-linux-x86_64` | Linux build (set the executable bit after download) |
| `build_info.json` | The commit stamp |
| `ENGINE_NOTICES.txt` | Godot's license and the licenses of its bundled libraries, printed by the Linux build itself (`--print-notices`) |
| `SHA256SUMS` | SHA-256 of the four files above, also in the job summary |

Check a download with `sha256sum --check SHA256SUMS`. A release for a gate attaches this artifact's `SHA256SUMS` and links the run.

## Run an export by hand

```powershell
New-Item -ItemType Directory -Force build/windows | Out-Null
'{"commit": "' + (git rev-parse HEAD) + '"}' | Set-Content -NoNewline build_info.json
& $env:GODOT_BIN --headless --path . --export-release Windows build/windows/hell-let-loose.exe
```

The export folder must exist. Install the templates for the exact Godot version first (Editor, Manage Export Templates, or unpack the `.tpz`); for a portable Godot the folder is `editor_data/export_templates/4.7.2.stable` next to the executable. Start the build with `--headless --quit-after 120 -- --smoke-test` and expect the line `Game ready`.

## Notices

Every build needs the engine's license text. The `ENGINE_NOTICES.txt` above is generated from the engine in the build. The game does not show it yet: there is no credits screen, so it must be shipped next to the build. [THIRD_PARTY.md](../../THIRD_PARTY.md) records the engine, tools and plugins, and `tests/release/test_notices.gd` checks it against `addons/`, the asset provenance table and the pins. Original-asset provenance is in [asset provenance](../../assets/provenance.md).

## Still open for a release

- The owner's decision on platforms and on signing.
- A final name, icon and version resource, and the naming and rights review (gate G5).
- A credits screen or a shipped notice file.
- A play-through of the Linux build on a Linux desktop.
