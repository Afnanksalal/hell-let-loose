---
name: rhythm-battle
description: Build or change the battle system (turn-based move choice plus rhythm timing step). Use for moves, status effects, lanes, scoring and battle networking.
---

# Rhythm battle

Accepted in D010. Open: lane count, music source, 8-player turn order.

## Flow

1. Turn starts. Player picks a move from a menu (old Pokemon style).
2. A short chart plays. Notes fall in lanes (FNF style). The move sets the chart.
3. The player's hits give a timing score: miss, ok, good, perfect.
4. The host turns the score into move strength and applies status effects.
5. Next actor.

## Rules

1. Moves and status effects are Resources in `game/data/moves/`. Charts are data, not code.
2. Resolution is a pure function: `(state, move, score) -> new_state`. Test it without a scene.
3. Each client judges its own input against a host-synced clock, then sends `(turn_id, score, hit_log)`. The host checks the hit log is plausible and rejects bad ones.
4. Latency must not change score. Never judge on the host's clock.
5. A disconnected player gets an auto-score of "ok" so the battle keeps moving.
6. Draft moves and cooldowns are not requirements until accepted.
7. Do not write 8-player turn order until its decision is recorded.
