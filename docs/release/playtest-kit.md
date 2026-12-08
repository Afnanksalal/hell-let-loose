# Playtest kit

How to run and record an external playtest of the vertical slice so that every observation ties to one build. Groundwork for [#48](https://github.com/Afnanksalal/hell-let-loose/issues/48) and [#8](https://github.com/Afnanksalal/hell-let-loose/issues/8). No playtest has been run; this page does not claim one.

## Before the session

1. Take the build from the `Reproducible exports` job of the commit under test. Download `exports-<commit>` and check `SHA256SUMS` ([builds](builds.md)). Do not hand out a build made on a developer machine.
2. Write down the commit, the Godot version (4.7.2) and the artifact's run link in the session record below.
3. Give each participant a clean user folder: the game's per-user folder ([save and recovery](save-recovery.md)) must hold no `save_*.json`, so the first minutes are a real first run. Keep the logs folder.
4. Check the machine against the [reference hardware](performance.md#reference-hardware). A participant machine that is slower is still useful; note its CPU, GPU and RAM.
5. For co-op, decide who hosts and whether the players share a network. Note the connection type (same room, same city, other country) and, if known, the round-trip time.
6. Do not coach. Say only what a player who found the game would know.

## Capturing the build id

The build id is `<version>+<commit>`, for example `0.1.0+3e58442aa`. It is the `build_id:` line at the top of every `logs/hll-errors-*.log`; the participant's newest log names the build they ran. Copy the log files after each session, even when nothing went wrong, and file them with the observation sheet. A log that says `unstamped` means the build did not come from the export job; discard that session's evidence.

## Target session

A complete session is the loop the game has now, played start to finish: a day in the house, bedtime, the night battle, the morning report, then the next day, until about 20 to 30 minutes have passed or the group stops. Co-op sessions use two to four players. A solo participant plays at least one full day and night.

## Measure during the session

| What | How |
| --- | --- |
| Onboarding | Minutes until the player first does something on purpose in the house, and whether they needed to be told |
| Waiting | Every stretch where a player had nothing to do (waiting for a vote, a phase, others), with seconds and the cause |
| Daytime enjoyment | The player's own words after the day, and what they chose to do |
| Story comprehension | After the morning report, ask what happened to the sock and why; note what they got right |
| Battle | Whether the move menu, the lanes and the intent text were understood; hit rate by feel |
| Technical | Stutter, disconnects, a stuck screen, anything in the log, and the fixed 60 frames a second feel |
| Access | Which input device was used, any control they could not reach, text they could not read ([accessibility](accessibility.md)) |

The acceptance targets for the slice are an open decision for the owner ([#8](https://github.com/Afnanksalal/hell-let-loose/issues/8)); until they exist, record the observations and do not state that targets were met.

## Observation template

Copy this block once per participant or group and fill it in. Keep the build id on every sheet.

```text
Session
  Date:
  Facilitator:
  Commit:                       Build id (from the log):
  Artifact run link:            SHA-256 of the build file checked: yes / no
  Platform and machine (CPU, GPU, RAM):
  Mode: solo / co-op (players: )   Host:   Connection:
  Input devices:
  Length played (minutes):      Days completed:

Participant (no names; use P1, P2)
  Experience with games like this:
  Built or worked on the game: no   (required for an external playtest)

Observations (time, what happened, what the player said)
  Onboarding:
  Waiting time:
  Daytime enjoyment:
  Story comprehension:
  Battle:
  Technical problems (and the log entry, if any):
  Access problems:

Issues to file
  Title / severity (blocker, major, minor) / steps / build id / link when filed

Verdict (facilitator's words, with the evidence above)
  Did a complete session finish:   Were the agreed targets met: not decided / yes / no
```

## After the session

1. Copy `logs/` and, if a save problem happened, the save files with their `.bak` and `.corrupt` neighbors.
2. File every defect as an issue with the build id and the observation it came from. Link the issues from the sheet.
3. Attach the sheets and the build's `SHA256SUMS` to issue #48. A checklist item is complete only when someone can inspect what supports it ([acceptance and evidence](../process/definition-of-done.md)).
4. Repeat the performance run on the participant's machine if they report stutter: `tests/release/benchmark.tscn` ([performance](performance.md#run-it)) records the machine and the build id in its report.
