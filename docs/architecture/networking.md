# Networking and session flow

Accepted direction is D015: Godot high-level multiplayer over ENet with one authoritative host. This page describes the prototype implementation in `game/runtime/net/` and `game/runtime/session/`.

## Pieces

| Class | Node name | Role |
| --- | --- | --- |
| `HllNet` | `Net` (future autoload) | Connection, peer list, request and event channel, campaign replication |
| `HllSession` | `Session` | Phase loop (through `HllPhaseMachine`), ready tracking, rhythm score intake |
| `HllLobby` | `Lobby` scene | Name, host, join, ready, start |

Node names and tree positions must match on every peer, because Godot resolves RPCs by node path. Both classes use the node's own `multiplayer` object, so tests can give each side of a connection its own `SceneMultiplayer` on a subtree and run host and clients in one process.

The default port is 24565 and can be changed in `host(port)` and `join(address, port)`. `HllNet.bind_address` is `"*"` by default. Tests set it to `127.0.0.1`. `SceneMultiplayer.allow_object_decoding` is off and `server_relay` is off, so clients cannot send objects or talk to each other directly.

## Connection and peers

`host(port, max_peers = 8)` opens a server; `max_peers` counts the host. `join(address, port)` connects. `leave()` closes. A client sends its name after connecting. The host trims it to 16 printable characters, assigns the lowest free colour index into `Palette.ONESIE`, and broadcasts the whole `peers` dictionary:

```text
peers = { peer_id: { "name": String, "color": int, "ready": bool } }
```

A connection that never sends its name is dropped after five seconds.

Signals: `peer_joined(id)`, `peer_left(id)`, `peers_changed`, `connection_failed`, `host_lost`. On a client, `peer_joined` also fires once for each peer already present on the first update, including the client itself.

## Authority

Clients never write shared state.

1. A client calls `request_action(kind, payload)`. That becomes an RPC to peer 1.
2. The host looks up the handler registered with `register_handler(kind, callable)`. A handler is `func(sender: int, payload: Dictionary) -> bool`. Unknown kinds, oversized payloads (more than 64 keys), malformed arguments and handlers that return false are refused. The sender receives `action_rejected(kind, reason)`.
3. When a handler accepts, the host broadcasts `state_event(kind, payload)` to everyone, itself included. The handler may edit the payload before it goes out.

The host owns a `CampaignState`. `set_campaign(state)` swaps it in, and every `quality_changed` on the host is sent to clients as a single key and value. Clients apply it to `Net.state`, a read-only mirror. A peer that joins late receives the full `to_dict()` snapshot straight after its name arrives, then follows the diffs.

## Phases

`HllSession.start()` (host) enters DAY of day 0. The host moves to the next `Phase.Id` (day, sunset, night, dawn, result) when every peer in `Net.peers` is ready, when `advance()` is called, or when `phase_time_limit` seconds pass (0 turns the timer off). The move goes through `Session.machine`, an `HllPhaseMachine`, which checks it; a timer or request made for a phase that has already ended does nothing. Each change clears all ready flags, increments `day_index` when RESULT wraps to DAY, and goes to clients as `(phase, day_index)`. Clients validate it and apply it with `sync`; everyone emits `phase_changed(phase)` once per change. A late joiner is sent the current phase, and a client that connects again starts from a fresh machine. See [foundation core](foundation-core.md).

## Rhythm scores

Each client judges its own input and reports it. The host does not trust the number.

1. The host calls `begin_turn(turn_id, note_count)`. Clients get `turn_started`.
2. A client calls `submit_score(turn_id, accuracy, hit_log)`. `hit_log` has one entry per note in order: `{"t": seconds, "w": weight 0..1}`. Accuracy is the mean weight.
3. The host accepts the score only when the log length equals the note count, every time is non-negative and strictly greater than the one before, every weight is in 0..1, and the host's recomputed mean is within 0.05 of the claimed accuracy. It stores the recomputed mean. A refused client gets `score_rejected` and may send an honest log again.
4. When every peer present at `begin_turn` has a score, the turn resolves and everyone receives `turn_resolved(turn_id, scores)`.

`end_turn(turn_id)` closes a turn on a timeout and gives every silent peer 0.6.

## Failure handling

| Event | Behaviour |
| --- | --- |
| Client drops | The host removes the peer, broadcasts the new list, and auto-scores 0.6 for that peer on every open turn it had not answered. Its slot is not kept. |
| Host lost | Each client closes the connection, empties its peer list, resets the session and emits `Net.host_lost` and `Session.returned_to_lobby(message)`. The lobby shows the message. There is no host migration. |
| Join fails | `connection_failed` fires and the lobby shows a message. |

Saving a checkpoint on host loss is not implemented. The host's `CampaignState` is the only copy, and clients hold a mirror they could write out later.

## Tests

`tests/net/` runs a host and clients in one process on 127.0.0.1. It covers joining, refused requests, quality replication with a late joiner, phase advance on all-ready, score checks, client drop, host loss, and two lobby scenes connecting.

## Two-process check

This runs a host and a client as two separate Godot processes on 127.0.0.1 and plays a whole day with `HllAutoplay` (`game/runtime/game/hll_autoplay.gd`). Run it from the project root in PowerShell. Set `$g` to the Godot console executable.

```powershell
$g = "D:\Development Tools\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe"
$d = "$env:TEMP\hll"; New-Item -ItemType Directory -Force $d | Out-Null
$h = Start-Process $g -PassThru -NoNewWindow -RedirectStandardOutput "$d\host.log" -RedirectStandardError "$d\host.err" -ArgumentList '--headless','--path','.','--','--auto-host','--port=24650','--autoplay'
Start-Sleep 2
$c = Start-Process $g -PassThru -NoNewWindow -RedirectStandardOutput "$d\client.log" -RedirectStandardError "$d\client.err" -ArgumentList '--headless','--path','.','--','--auto-join=127.0.0.1','--port=24650','--autoplay'
Wait-Process -Id $h.Id,$c.Id -Timeout 300
foreach ($p in $h, $c) { if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force } }
Select-String -Path "$d\host.log","$d\client.log" -Pattern 'COOP|ERROR'
```

Both processes exit by themselves after day 2 begins. The host binds 127.0.0.1 only and saves to `user://autoplay_coop_save.json`, so a real save is untouched. The options are listed at the top of `hll_autoplay.gd`.

Pass when:

- Both logs contain `COOP done day=2` and no `ERROR` line.
- Both logs list the same `COOP story id=` lines.
- The `COOP final day=1 ... qhash=` line is identical in both logs.
- The host log has a `COOP score turn=N peer=P` line for the host and the client on every turn, and no `score_rejected`.

A `COOP action_rejected kind=story_choice` line on the client is expected. Both players answer the same storylet and the host keeps the first answer.

Failure runs use the same commands with extra arguments:

- Client drops mid-battle: add `--drop-at-night=5` to the client. The host log continues to day 2 and the missing peer scores 0.6.
- Host quits: add `--quit-at-night=5` to the host and `--expect-host-loss` to the client. The client log ends with `COOP lobby message=The host left the game. Back to the lobby.`
