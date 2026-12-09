# Third-party notices

The project uses Godot as its selected engine. The repository holds no engine binaries, code libraries or production asset packs. Exported builds contain the engine through Godot's export templates (see below), and development uses the plugin and tools listed after that.

Before adding a dependency or distributing a build, record its name, version, source, license and required notices. Godot's engine terms remain separate from the game's rights notice. A restrictive project notice does not replace third-party permissions.

Production artwork and audio are tracked in [asset provenance](assets/provenance.md). Workflow actions are pinned in .github/workflows/ and retain their respective upstream terms.

## Engine in exported builds

| Name | Version | Source | License | Use |
| --- | --- | --- | --- | --- |
| Godot Engine export templates | 4.7.2-stable | [godotengine/godot-builds](https://github.com/godotengine/godot-builds/releases/tag/4.7.2-stable) | MIT (Godot Engine contributors and Juan Linietsky, Ariel Manzur), plus the licenses of the libraries bundled in the engine | Windows and Linux templates are embedded in every exported build. The templates archive is pinned by SHA-512 in .github/workflows/release-engineering.yml and docs/release/builds.md. A build must ship the engine notice that the build prints with `--print-notices` (the export job saves it as ENGINE_NOTICES.txt). |

tests/release/test_notices.gd checks this file against addons/, assets/provenance.md and the pinned versions.

## Development plugins

| Name | Version | Source | License | Use |
| --- | --- | --- | --- | --- |
| gdUnit4 | 6.2.3 | [godot-gdunit-labs/gdUnit4](https://github.com/godot-gdunit-labs/gdUnit4) | MIT (Mike Schulze) | Test runner in addons/gdUnit4. Not part of exported builds. |
| gdtoolkit | 4.5.0 | [Scony/godot-gdscript-toolkit](https://github.com/Scony/godot-gdscript-toolkit) | MIT | GDScript lint and format, locally and in CI. Not distributed. |
| gdUnit4 Coverage | 1.0.1 | [godot-gdunit-labs/gdUnit4-coverage](https://github.com/godot-gdunit-labs/gdUnit4-coverage) | MIT | Coverage plugin, installed to addons/gdunit4_coverage by the CI coverage job only. Not committed or distributed. |
| gdcov | 4.7.2-stable | [gdUnit4-coverage releases](https://github.com/godot-gdunit-labs/gdUnit4-coverage/releases/tag/gdcov-4.7.2-stable) | MIT (patched Godot Engine) | Godot build that records coverage, used by the CI coverage job only. Not distributed. |

## Fonts

| Name | Version | Source | License | Use |
| --- | --- | --- | --- | --- |
| Lilita One | Regular (google/fonts main, 2026-12) | [google/fonts ofl/lilitaone](https://github.com/google/fonts/tree/main/ofl/lilitaone) | SIL Open Font License 1.1 (Juan Montoreano). Text in assets/fonts/LilitaOne-OFL.txt | Heading and button font, shipped in exported builds. |
| Nunito | Variable wght (google/fonts main, 2026-12) | [google/fonts ofl/nunito](https://github.com/google/fonts/tree/main/ofl/nunito) | SIL Open Font License 1.1 (The Nunito Project Authors). Text in assets/fonts/Nunito-OFL.txt | Body text font, shipped in exported builds. |
