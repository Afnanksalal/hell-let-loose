# Third-party notices

The project uses Godot as its selected engine. No engine binaries, external plugins, code libraries or production asset packs are currently distributed in this repository.

Before adding a dependency or distributing a build, record its name, version, source, license and required notices. Godot's engine terms remain separate from the game's rights notice. A restrictive project notice does not replace third-party permissions.

Production artwork and audio are tracked in [asset provenance](assets/provenance.md). Workflow actions are pinned in .github/workflows/ and retain their respective upstream terms.

## Development plugins

| Name | Version | Source | License | Use |
| --- | --- | --- | --- | --- |
| gdUnit4 | 6.2.3 | [godot-gdunit-labs/gdUnit4](https://github.com/godot-gdunit-labs/gdUnit4) | MIT (Mike Schulze) | Test runner in addons/gdUnit4. Not part of exported builds. |
| gdtoolkit | 4.5.0 | [Scony/godot-gdscript-toolkit](https://github.com/Scony/godot-gdscript-toolkit) | MIT | GDScript lint and format, locally and in CI. Not distributed. |
| gdUnit4 Coverage | 1.0.1 | [godot-gdunit-labs/gdUnit4-coverage](https://github.com/godot-gdunit-labs/gdUnit4-coverage) | MIT | Coverage plugin, downloaded by the CI coverage job only. Not committed or distributed. |
| gdcov | 4.7.2-stable | [gdUnit4-coverage releases](https://github.com/godot-gdunit-labs/gdUnit4-coverage/releases/tag/gdcov-4.7.2-stable) | MIT (patched Godot Engine) | Godot build that records coverage, used by the CI coverage job only. Not distributed. |
