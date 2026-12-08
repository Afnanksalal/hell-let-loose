# Networking and session flow

Accepted direction is D015: Godot high-level multiplayer over ENet with one authoritative host. D031 to D033 set the trust rules, the replication model and the recovery rules described here. The code is in `game/runtime/net/` and `game/runtime/session/`.

## Pieces

| Class | Role |
| --- | --- |
| `HllNet` (`Net` autoload) | Connection, lobby, request channel, event channel, replication wiring |
| `HllSession` (`Session` autoload) | Phase loop through `HllPhaseMachine`, ready tracking, rhythm score intake, phase domain |
| `HllLobby` scene | Name and looks, host, join, ready, start, resume |
| `HllRoster` | The host's players by stable player id, with the secret token and the grace timer |
| `HllActionRouter`, `HllActionSpec` | The table of client requests and the checks each kind needs |
| `HllRequestBook` | The request ids a player already sent, so a repeat never runs twice |
| `HllRateLimiter` | Token bucket per peer |
| `HllNetCodec` | Schemas for every message, event limits, digests |
| `HllReplicaHost`, `HllReplicaClient`, `HllNetReplication` | Domain replication, divergence detection and recovery |
| `HllNetBattle` | Host-run battle over the network, hit logs verified by the host |
| `HllNetItems` | Item ledger over the network |
| `HllCheckpoint` | The agreed progress written to disk when the host is lost |

Node names and tree positions must match on every peer, because Godot resolves RPCs by node path. Both nodes use their own `multiplayer` object, so tests give each side its own `SceneMultiplayer` on a subtree and run host and clients in one process. `SceneMultiplayer.allow_object_decoding` and `server_relay` are off, so a peer cannot send objects or talk to another client.

## Players and the lobby

The host is peer 1 and player 1. A client sends `_srv_hello(name, look, token, version)`. The host:

- refuses a different `PROTOCOL_VERSION`, a started game (unless `allow_late_join`), and a full lobby, and tells the client why before it closes the connection (`join_refused`);
- trims the name to 16 printable characters and checks the look against its own registry (`HllLookGate`, see [identity engine](identity.md)). A look with an unknown part id, parts that do not fit or a wrong shape is refused with a reason and the player does not join. An older client's `{"onesie", "skin"}` is read as the default parts in those colours;
- gives the player a stable player id (`pid`, from 2 upward) and a random token. `peers` is keyed by peer id and each entry carries the `pid`:

```text
peers = { peer_id: { "name", "color", "ready", "pid", "look" } }
```

`color` is the colour slot the host assigned. It is the clothing colour the player asked for when no connected player has it, otherwise the lowest free slot. `look` is the wire form of the look the host kept (part ids and colour indices); every peer draws the player from it. `PROTOCOL_VERSION` is 3. While the lobby is open a player can change its look with the `look` action (`HllNet.LOOK_KIND`), which the host checks the same way and answers with `action_rejected(look, reason)` on refusal.

Personal data stays on the player's machine. The lobby loads `HllPlayerData` from its own file, sends the name and looks, and never sends unlocks. The host's campaign save and the players' files are different files.

### Lobby state and ready flags

`lobby_state` is `OPEN` or `STARTED` and is replicated. A move that is not valid is refused with a reason, and nothing changes:

| Request | Refused when |
| --- | --- |
| ready flag | not a boolean; the sender is not in the lobby (the flag is idempotent otherwise) |
| start (`can_begin`) | sender is not the host; the game already started; a player other than the host is not ready |
| `set_started(true)` | not the host; already started |
| `set_started(false)` (reopen) | not the host; already open. Players who are away lose their slot |

`HllSession.start` marks the lobby started, clears every ready flag and begins DAY of day 0. While the lobby is open a player who leaves loses its slot at once. Once started, a player who leaves keeps the slot for `RECONNECT_GRACE_MSEC` (90 s).

## Client requests

A client calls `request_action(kind, payload)`. The call is an RPC `_srv_request(kind, payload, request_id)`, and the client numbers its requests. The host runs these checks in order and stops at the first that fails. The client then gets `action_rejected(kind, reason)`.

1. The peer passes its rate limit (30 requests burst, 15 per second; a peer refused 120 times is dropped).
2. The request id was not seen before. A repeat gets the stored verdict and the handler does not run (`requests_replayed`). An id the memory already dropped (the last 128 per player are kept) is stale and refused.
3. The kind is lower snake case and registered, and the payload is a dictionary of at most 64 keys.
4. The payload fits the spec's HllSchema schema and 8 KiB. The default spec accepts plain data of bounded depth, size and string length.
5. `host_only`, `require_running` and `phases` (the session phase, read from `HllSession`).
6. Ownership: `owner_field` and `owner_check(pid, value)`. Handlers never take an actor from the payload; the player id comes from the sender.
7. `min_interval_msec` since the last accepted request of that kind from the player.
8. The handler runs. It returns true, false, or a text giving its reason.

An accepted request is broadcast to everyone as `state_event`. `register_handler(kind, handler)` registers a kind with the default spec; `register_action(kind, spec, handler)` takes a spec.

Every other client RPC (`hello`, `ready`, `repl`, the session's `score`) starts with `admit`, the same rate limit.

## What clients check

Nothing the host sends is used before it passes a schema: the welcome, the peer list, each event (depth 10, 8192 nodes, text of 2048 characters, value types only), each request answer and each replication message. A message that fails is dropped and changes nothing. The fuzz suite sends damaged versions of every one of these messages.

## Replication

State travels in named domains, each a dictionary with text keys. Every peer declares the same domains with `replication.declare(name, validator, provider)`; a domain that a client did not declare is ignored.

| Domain | Content | Owner |
| --- | --- | --- |
| `lobby` | `{state}` | `HllNet` |
| `campaign` | day index, seed | `HllNet` |
| `flags` | the campaign qualities | `HllNet` (host `CampaignState`) |
| `journal` | the journal, one key per entry | `HllNet` |
| `phase` | phase, day, running, interrupted | `HllSession` |
| `items` | the item ledger (`to_dict()["items"]`) | `HllNetItems` |
| `battle` | round, fighters, intent, seats, the last events, log digest | `HllNetBattle` |

The host gives each domain a revision. A change goes out as a delta (`set` and `del` keys, the revision it builds on, and the digest of the result). When most of a domain changed it goes out as a full copy. Every second the host sends a beat with the revision and digest of every domain. A new or returning peer gets a full copy of everything first.

The client accepts a delta only when it builds on the revision it holds and the digest of the result matches. It handles the failures like this:

| What happened | What the client does |
| --- | --- |
| Duplicate or old delta | Ignores it (`duplicates`). |
| Delta ahead of the held revision (an earlier one is late or lost) | Keeps up to 32 and applies them in order when the gap closes. After 400 ms it asks for a full copy. |
| Delta whose result does not match its digest | Records a divergence (`delta_digest`), keeps its state, asks for a full copy. |
| Beat behind the held revision for more than 400 ms | Asks for a full copy. |
| Beat with another digest at the same revision | Records a divergence (`state_mismatch`) and asks for a full copy. |
| Beat with a lower revision than held | Records `ahead_of_host` and asks for a full copy. |
| A request that gets no answer | Asks again after 1.5 s. |
| A full copy with a new host epoch | Replaces everything it held. A message from the old epoch is stale and ignored. |

`HllReplicaClient.divergence_log` keeps the last 64 divergences with the time they were seen and the time the copy healed them. The host's `HllReplicaHost` counts deltas, fulls, beats and the resyncs it served.

The tests in `tests/net/test_replica_wire.gd` run both halves over `HllFakeTransport` with delay, jitter, drops, duplicates, reordering, a partition and damaged client state. They end in agreement in every case, including five seeds of a link that drops 15 percent, duplicates 15 percent and reorders 30 percent for 30 seconds of simulated time.

The phase also still travels as a direct `_cl_phase` push, so a client moves at once. The `phase` domain is the safety net: a client that missed the push catches up from the copy.

## Phases

`HllSession.start()` (host) enters DAY of day 0. The host moves to the next `Phase.Id` when every peer in `Net.peers` is ready, when `advance()` is called, or when `phase_time_limit` seconds pass (0 turns the timer off). The move goes through `Session.machine`, an `HllPhaseMachine`, which checks it; a timer or request made for a phase that has already ended does nothing. Each change clears all ready flags, increments `day_index` when RESULT wraps to DAY, and is replicated. See [foundation core](foundation-core.md).

## Rhythm scores

Each client judges its own input and reports it as a hit log; the host does not trust a number. The session no longer scores turns ([D103](../../decisions/register.md)): the battle takes the logs through `HllNetBattle`, below. `HllSession.accuracy_of` and `perfect_ratio` are the shared log helpers.

## Game requests

Every request the game sends has its own `HllActionSpec`:

| Kind | Sent by | Schema | Phases | Owner |
| --- | --- | --- | --- | --- |
| `story_choice` | a baby's player | `index`, `serial` | day to dawn | the vote counts for the sender's baby; a helper is refused |
| `house_act` | a baby's player | `actor`, `id`, `verb`, `x`, `y`, optional `kind`, `at`, `spot`, `target` | day, sunset, dawn | `actor` is the sender's baby; 60 ms apart |
| `house_pos` | a baby's player | `actor`, `x`, `y` | day, sunset, dawn | the sender's baby; 200 ms apart |
| `house_seen` | a baby's player | `actor`, `bedtime`, `x`, `y` | day, sunset | the sender's baby; 1.5 s apart |
| `bedtime_result` | a baby's player | `actor`, `escaped`, `x`, `y` | sunset | the sender's baby, once |
| `battle_act`, `battle_bottle`, `battle_cheer` | players | see below | night | the seat comes from the player id |
| `item_act` | players | see Items | any | the actor comes from the player id |
| `progress_buy` | a baby's player | `request_id`, `kind` (`buy_upgrade`), `id` | day, sunset, result | the buyer is the sender's baby; a helper is refused; 250 ms apart, and `HllProgressHost` checks the request id and rate again |

The host answers a house request to everyone as an event that carries the sender's peer id and the household's answer, and sends each baby's view of the household twice a second (`house_view`). When a night ends the host pays it once and broadcasts `reward_notices`; each peer applies only the notice for its own baby, to its own files. The campaign's balances, upgrades, aging stages and chronicle are replicated in the `growth` domain ([D105](../../decisions/register.md)).

## Battle

`HllNetBattle` runs one `HllBattleEngine` on the host. A client sends `battle_act` with the round, the move, the target and a hit log (and optionally a defense log). The schema is strict: an `accuracy` is allowed only as a claim to check, and a `crit` or an actor field is refused.

The host:

- takes the seat from the sender's player id;
- checks the hit log against the move's chart: one entry per note, times strictly rising, no hit earlier than its note could be played (`beat * 0.5 s - 0.14 s`), no hit later than the host clock allows;
- refuses a claimed accuracy that the log does not back within 0.05;
- computes the accuracy from the log, derives the crit (no miss, accuracy at least 0.85, at least 75 percent perfect), and calls `HllBattleEngine.submit` with the host clock;
- uses the idle defense of the engine when there is no defense log.

A helper (a player without a seat) plays the round's defense chart and sends it as `battle_cheer`; its share of perfect notes lifts each fighter's accuracy for that round through `HllLoopRules.apply_cheer` before the engine sees it. `battle_bottle` asks to wake a downed friend with the seat's warm bottle; it is a free action, refused once the seat has acted that round.

When the battle ends, `take_outcome_state()` is applied through `CampaignState.set_q` once, and `battle_rewarded_<id>` is set. A second pass, a retry, or a new engine for the same id does not reward again. The defense log is not tied to a chart yet because the battle engine defines none; the host checks its weights and size only.

A player who drops keeps its seat, and the host marks the seat away at once, so the round does not wait for it. When the player returns inside the grace period the next action is accepted and the engine logs `returned`.

## Items

`HllNetItems` makes each player an actor `p<pid>` in the host's `HllItemLedger`. A request is `item_act` with `id`, `verb`, `item` and optional `spot` and `to`; the host adds the actor, the distance (from `distance_of`, otherwise in reach) and the phase. A use returns its effects through `effects_ready` once; a repeated request id or ledger id gives no second effect. The ledger is replicated in the `items` domain, and a client restores it into its own ledger. A player who loses its slot puts what it held down at `drop_spot`.

## Disconnects, reconnects and host loss

| Event | Behaviour |
| --- | --- |
| Client drops, lobby open | The slot is removed at once. |
| Client drops, game started | The host keeps the slot, its items and its seat for 90 s and auto-scores its open turns. |
| Client returns in time | `reconnect()` joins again with the token. The host gives back the same player id, sends a full copy of every domain, and the client sends again every request the host never answered, with the same ids. The host runs each id once. |
| Grace period over | The slot is forfeited (`player_forfeited`); its items are put down. The token no longer works and the game is closed to new players. |
| Host lost | The client closes the connection, writes a checkpoint to `Net.checkpoint_path` and emits `host_lost` and `returned_to_lobby`. There is no host migration. |
| Join refused | `join_refused(reason)` and `connection_failed`; the lobby shows the reason. |

A checkpoint (`HllCheckpoint`) holds the campaign state (flags, journal, day, seed), the phase machine's state, the item ledger, the babies' memory and habit tables and the player names. It holds no personal data. The host replicates the tables in the `memory` domain so a client can write them; a checkpoint written before the tables existed loads with empty ones ([D104](../../decisions/register.md)). It also holds the `growth` domain (progression, legacy, chronicle); a checkpoint without it resumes as a first generation. It uses the save codec: version marker, 4 MiB cap, schema validation, atomic write with backup, and a status for damaged or newer files. The lobby offers RESUME when the file exists: the player hosts a new game, `apply_to_host` restores the flags, phase and items (what absent players held is put down at the drop spot), the game takes the memories from `HllCheckpoint.memories_of` and the growth from `HllCheckpoint.growth_of`, and other players join with `allow_late_join` on. A checkpoint that fails validation changes nothing.

## Tests

`tests/net/` runs on loopback sockets and on the fake transport:

| Suite | Covers |
| --- | --- |
| `test_net_protocol.gd` | schema, size, phase, ownership, rate limit, duplicates, stale ids, reconnect, grace, late join, version, looks |
| `test_replica_wire.gd` | delay, drop, duplicate, reorder, partition, damaged state, damaged messages, epochs |
| `test_net_codec.gd`, `test_net_guards.gd` | codec, limiter, request memory, roster, router |
| `test_net_battle.gd` | hit-log verification, forged logs, seats, retries, outcome applied once |
| `test_net_items.gd` | races, repeated uses, phase, distance, forfeit |
| `test_checkpoint.gd` | capture, file round trip, host loss, resume, invalid checkpoints, phase heal, memory tables (carried, missing in an old file, damaged) |
| `test_lobby.gd` | two lobby scenes, personal data, refusal messages, resume |
| `test_two_process.gd` | two Godot processes, forged log refused, reconnect |
| `tests/fuzz/test_fuzz_net.gd` | damaged messages in both directions |

## Two-process check

`tests/net/test_two_process.gd` starts a host and a client as separate Godot processes on 127.0.0.1 (script `tests/net/two_process_peer.gd`) and reads the `N2P` lines each prints. It runs in the normal suite and takes about 11 seconds. The processes play one battle round, the client's forged log is refused, the client drops and returns with its token, and both end with the same replicated digests.

To play a whole day with the autoplayer instead, run from the project root in PowerShell. Set `$g` to the Godot console executable.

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

Both logs should contain `COOP done day=2` and no `ERROR` line, with the same `COOP story id=` lines and the same `COOP final` hash. The same run is a suite test, `tests/game/test_coop_two_process.gd`, which plays one whole co-op day (about four minutes). A `COOP action_rejected` line for `house_act` (too soon) or `story_choice` (nothing to choose) on the client is expected: the driver presses faster than the request spacing allows, and votes once more after the choice settled. Options are listed at the top of `hll_autoplay.gd`.

## Known limits

- The defense log of a fighter has no chart of its own yet; its weights and size are checked. A helper's cheer is checked against the defense chart.
- A household that loses step with the game (a game resumed from a checkpoint mid-day) starts again as a new household of that day; needs, powers and the escape of the old one are not in a checkpoint.
