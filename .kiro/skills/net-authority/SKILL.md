---
name: net-authority
description: Rules for multiplayer state in Hell Let Loose (host authority over ENet). Use when adding any networked feature, RPC or synced state.
---

# Network authority

Accepted in D015: Godot high-level multiplayer, ENet, one authoritative host.

| Owner | State |
| --- | --- |
| Host | Campaign state, story selection, combat results, memory and aging, inventory changes, NPC decisions |
| Client | Input, local presentation, rhythm judging (score sent to host) |

## Rules

1. Clients send requests. The host validates and then changes state. Clients never write shared state.
2. Use `@rpc("any_peer")` only for requests. The host checks `multiplayer.get_remote_sender_id()`.
3. State goes out as small snapshots or events with a `turn_id` or `tick`.
4. Sync important objects first. Do not simulate shared household physics yet.
5. Define what happens on client drop (auto-play, keep slot) and host loss (end session, save checkpoint) before shipping a feature.
6. No host migration or dedicated server until a requirement is recorded.
7. Test with two real peers in one process or two headless instances.
