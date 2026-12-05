# Known issues

What is wrong or missing in the build at this commit, as found while preparing [#50](https://github.com/Afnanksalal/hell-let-loose/issues/50), [#51](https://github.com/Afnanksalal/hell-let-loose/issues/51) and [#49](https://github.com/Afnanksalal/hell-let-loose/issues/49). The list is a release input: review and update it for every release candidate, and link each new defect to an issue. Support scope is at the end.

## Release blockers for any public build

- **No credits or notices screen.** The engine's license text must ship with a build. The export job produces `ENGINE_NOTICES.txt`; it has to be shipped next to the build or shown in the game ([builds](builds.md)).
- **No final name, icon or version resource.** The Windows executable shows the engine icon and no file version.
- **Windows build is not signed.** SmartScreen warns on first start.
- **No external playtest** ([#48](https://github.com/Afnanksalal/hell-let-loose/issues/48)) and no complete vertical-slice scope ([#8](https://github.com/Afnanksalal/hell-let-loose/issues/8)). Neither the household numbers (D059) nor the battle pacing have player evidence.

## Gameplay and content

- Party sizes above 6 are not possible: the battle engine seats at most 6, while the design target is 2 to 8 players.
- One episode (the missing sock) exists. Names, jokes and the enemies are drafts.
- The house, the battle stage and the note lanes have no mouse or touch input for the lanes and no on-screen focus state ([accessibility](accessibility.md)).
- Narration has no recorded voice. Every line is a subtitle.

## Performance

- The night battle's first seconds have a frame spike (worst frame 32 ms on the reference machine) while resources and sounds are created ([performance](performance.md)).
- Only a 4-player party, one night and the reference machine are measured.

## Network

- Joining a game in progress and reconnecting are covered by tests on loopback, not by a session between two machines on different networks.
- The replica protocol repairs loss, duplicates and reordering in the replay; it has not been run over a real bad connection.

## Builds

- The Linux build has only been started headless, in CI. It has not been played on a Linux desktop.
- The Windows and Linux builds are about 131 MB and 95 MB.
- A native crash (a fault inside the engine) is not caught by the error log; only the engine's own `godot.log` records it ([save and recovery](save-recovery.md)).

## Accessibility

See [accessibility](accessibility.md): hard-coded English text, no way to ease the rhythm timing, settings only in the pause menu, no screen reader, no player test.

## Support scope

Supported for a build named in a release: the platforms in [builds](builds.md), the save format of that version and the recovery steps in [save and recovery](save-recovery.md). Reports go through a GitHub issue ([SUPPORT.md](../../SUPPORT.md)) with the build id and the newest error log attached. Saves written by an older version are migrated on load; a save written by a newer version is never overwritten. No support is offered for modified builds, other platforms or a build without a build id.
