# Networking and session flow

Accepted direction is D015: Godot high-level multiplayer over ENet with one authoritative host. This page describes the prototype implementation in `game/runtime/net/` and `game/runtime/session/`.

## Pieces

| Class | Node name | Role |
| --- | --- | --- |
| `HllNet` | `Net` (future autoload) | Connection, peer list, request and event channel, campaign replication |
| `HllSession` | `Session` | Phase loop, ready tracking, rhythm score intake |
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

`HllSession.start()` (host) enters DAY of day 0. The host moves to the next `Phase.Id` when every peer in `Net.peers` is ready, when `advance()` is called, or when `phase_time_limit` seconds pass (0 turns the timer off). Each change clears all ready flags, increments `day_index` on the DAY wrap, and goes to clients as `(phase, day_index)`. Everyone emits `phase_changed(phase)`. A late joiner is sent the current phase.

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
