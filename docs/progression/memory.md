# Memory and aging

Status: prototype of D016. Age bands, the ending and next-generation placement remain open.

Code: `game/runtime/memory/`. Tunables: `game/data/aging/default_aging.tres`. Debug scene: `game/scenes/house/memory_debug.tscn`.

## Model

A memory is `{id, strength 0..1, last_used_day}`. Strength drives play: a memory at 0 is forgotten and the skill or friend no longer works.

| Event | Effect |
| --- | --- |
| Use in play | Strength rises by `gain_base * (1 - strength)`, so gains shrink near 1.0 |
| A day without use | Strength falls by `fade_base * (1 + age_days * age_fade_per_day) * (1 - strength_resist * strength)` |
| Strength at or below `forget_below` | Set to 0. The memory stays forgotten |

The fade is progressive: older characters lose more each day, strong memories lose less, and a memory slides down over many days instead of dropping at once.

## API

`HllMemory.update(memory, used, age_days, config, day)` is the pure rule and returns a new entry. An instance wraps a set of entries.

| Method | Use |
| --- | --- |
| `learn(id, state, strength)` | Add a memory |
| `use(id, state)` | Reinforce. Returns false if unknown or forgotten |
| `end_day(state)` | Fade every memory not used today, then add one to `age_days` |
| `is_remembered(id)`, `strength_of(id)` | Read |
| `to_dict()`, `from_dict()` | Save with a `version` |

Each change writes the `mem_<id>` quality (0.0 to 1.0) and `end_day` advances the `age_days` quality. The host owns this state.

## Tunables

| Field | Default | Meaning |
| --- | --- | --- |
| `gain_base` | 0.3 | Share of missing strength added per use |
| `fade_base` | 0.04 | Daily loss at age 0 with no resistance |
| `age_fade_per_day` | 0.05 | Extra fade multiplier per day of age |
| `strength_resist` | 0.7 | How much strength slows its own fade |
| `forget_below` | 0.02 | Forgetting threshold |
| `start_strength` | 0.5 | Strength of a new memory |

## Debug scene

`memory_debug.tscn` simulates 30 days for three habits (used daily, used every 4 days, never used) and plots the curves. Left and Right change the starting age in steps of 10 days.

## Showing the fade in play

Rule 6 of the memory skill asks for visible effects such as slower response and missing options. This prototype only produces the `mem_<id>` values. Consumers (battle moves, household options, narrator callbacks) are not wired yet.

## Events, kinds and recovery

The memory book (D082, D083) turns real events into memories, scales the fade by kind from data and brings a forgotten memory back through a keepsake. See [Rewards, memory, aging and generations](generations-design.md).
