---
name: memory-aging
description: Build the aging and memory-fade system. Use when adding age, memory strength, forgetting, or the next-generation handoff.
---

# Memory and aging

Accepted in D016. Open: age bands, ending, next-generation placement.

## Model

Each character holds a set of memories (skills, friends, places, habits). Each memory has `strength` from 0.0 to 1.0.

| Event | Effect on strength |
| --- | --- |
| Memory is used in play | Raises it. Gains shrink as it nears 1.0 |
| Time passes (per session) | Lowers it. Rate grows as the character ages |
| Strong memory | Fades slower |
| Reaches 0 | Forgotten. Skill or friend no longer works |

## Rules

1. Fade is progressive, never a single cliff.
2. Reinforcement is use in play, not a menu button.
3. Pure function: `update(memory, used: bool, age: float) -> memory`. Unit test it.
4. All numbers live in a Resource (`game/data/aging/`), not in code, so they can be tuned.
5. The host owns memory state. It is part of the save with a version.
6. Show fading in play: slower response, missing options, narrator callbacks. Do not just show a number.
