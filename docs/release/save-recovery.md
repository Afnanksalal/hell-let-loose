# Save backup and recovery

For players and testers: where the game keeps its files, how it recovers from a damaged save, how to back up and restore by hand, and what to send with a report. Nothing the game writes is sent anywhere.

## Where the files are

The game writes to Godot's per-user folder for the project, shown here as `<user>`:

| System | `<user>` |
| --- | --- |
| Windows | `%APPDATA%\Godot\app_userdata\Hell Let Loose` |
| Linux | `~/.local/share/godot/app_userdata/Hell Let Loose` |

Open it from the folder shown in the file manager, or paste the path above.

| File | Holds |
| --- | --- |
| `save_v1.json` | The solo game (campaign, household, story, memory) |
| `save_coop_v1.json` | The host's co-op game, written each morning |
| `checkpoint_v1.json` | A co-op game interrupted when the host was lost, so it can be resumed from the lobby |
| `player_v1.json` | Your own name and looks (never sent to a host except name and looks) |
| `settings_v1.cfg` | Volume and subtitle settings |
| `logs/hll-errors-*.log` | The game's error log, one file per run, with the build id at the top. The newest five are kept |
| `logs/godot.log` | The engine's own log, including a crash |

Each save can have neighbors: `.tmp` (a write in progress), `.bak` (the previous good save) and `.corrupt` (a damaged file set aside).

## How the game protects a save

A save is written to `.tmp`, read back and checked, the previous good file becomes `.bak`, and only then does the new file take its place. If the game or the machine stops during a save, the next start uses the first usable file out of the current save, the `.tmp` and the `.bak`. A damaged file is renamed `.corrupt` and kept. When a continue could not load the save as written (a recovered backup, a damaged file or a save from a newer version), the game keeps the reason in `HllGame.load_notice`. A save from a newer version of the game is reported and never replaced.

## Back up by hand

Close the game, then copy `save_v1.json`, `save_coop_v1.json` and `player_v1.json` (and any `.bak` next to them) somewhere else. Copy them back to restore. Do this before installing a new version while the game is still a prototype.

## Restore a damaged save

1. Close the game and copy the whole `<user>` folder as it is, so nothing is lost.
2. If the title screen says the save could not be loaded, look at the files named `save_v1.json.bak` and `save_v1.json.corrupt`.
3. To go back to the previous good save, delete `save_v1.json`, rename `save_v1.json.bak` to `save_v1.json`, and start the game. The last day is lost.
4. If both are damaged, send the `.corrupt` file with your report. It is kept for that purpose, and a developer can often read it. Starting a new game does not delete it.

The same steps apply to `save_coop_v1.json`. A co-op game that was interrupted is offered as RESUME in the lobby.

## What to send with a report

- The build id: the first lines of the newest `logs/hll-errors-*.log` (`build_id: 0.1.0+...`). A build that says `unstamped` is not a release build.
- That log file, and `logs/godot.log` for a crash or a freeze.
- For a save problem, the save files and their `.bak` and `.corrupt` neighbors.
- What you did, and whether you were hosting, joining or playing alone.

The log holds engine and script error text, file names inside the game and your operating system name. It holds no name, address or save content. Check a file before you attach it if you want to be sure.

## For developers

`HllErrorReporter` (`game/runtime/diagnostics`) writes the log through a Godot `Logger`, with 200 entries and 256 KiB per run and five files kept; it never touches the network. The save code is `HllSaveStore` and `HllSaveCodec` ([foundation core](../architecture/foundation-core.md)); the corruption, truncation and interruption cases are in `tests/save` and `tests/fuzz`.
