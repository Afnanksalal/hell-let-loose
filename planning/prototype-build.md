# Prototype build plan

Goal: a playable loop that feels fun. One household, Day, Bedtime, Night battle and Morning, with day actions changing the night and the night changing the next morning. Two clients over ENet.

## Shared contract

These files exist on `feat/prototype` before any workstream starts. Workstreams read them and do not change them. Ask the integrator for a change.

| File | Contract |
| --- | --- |
| `game/runtime/core/campaign_state.gd` | `CampaignState`: qualities (`get_q`, `set_q`, `add_q`, `has_flag`), journal, seed, save dict |
| `game/runtime/core/phase.gd` | `Phase.Id` DAY, BEDTIME, NIGHT, MORNING and `Phase.next()` |
| `game/ui/theme/palette.gd` | `Palette`: every color, outline width |
| `project.godot` input map | `move_*`, `interact`, `sneak`, `confirm`, `cancel`, `lane_left/down/up/right` |

Rules: no autoloads (the integrator adds them). No edits to `project.godot`. Systems take a `CampaignState` as a parameter. Each workstream ships a demo scene that runs alone.

## Quality names used across systems

| Quality | Writer | Reader |
| --- | --- | --- |
| `suspicion` (0 to 100) | Household | Story, Bedtime |
| `has_flashlight`, `vase_broken`, `dog_friend`, `cookies_eaten` | Household | Story, Battle |
| `clue_count`, `haunt_level` | Story | Battle, Story |
| `night_won`, `night_lost` | Battle | Story, Morning |
| `mem_<id>` (0.0 to 1.0) | Memory | Battle, Household |

## Workstreams

| ID | Area | Owns |
| --- | --- | --- |
| A | Art and game feel | `assets/characters`, `assets/environments`, `assets/ui`, `game/runtime/fx/`, `game/ui/theme/` (new files only) |
| B | Story engine | `game/runtime/story/`, `game/data/story/`, `tests/story/` |
| C | Rhythm battle | `game/runtime/battle/`, `game/scenes/battle/`, `game/data/moves/`, `tests/battle/` |
| D | Household and memory | `game/runtime/household/`, `game/runtime/memory/`, `game/scenes/house/`, `game/data/aging/`, `tests/household/`, `tests/memory/` |
| E | Network and session | `game/runtime/net/`, `game/runtime/session/`, `game/scenes/lobby/`, `tests/net/` |
| F | Audio | `assets/audio/`, `game/runtime/audio/` |

## Audio contract

The battle track `battle_01` runs at 120 BPM in 4/4. Charts count in beats from 0. The day and night loops are separate files. Workstream F also writes `assets/audio/beatmap_battle_01.json`.

## After the wave

The integrator merges branches, adds autoloads and wires the phase loop into one main scene. A fun review checks the result before the PR goes up.

## Integrated state

The main scene (`game/scenes/main.tscn`, `HllGame`) runs the whole loop. Autoloads: `Audio`, `Net`, `Session`.

- Solo: title, Day with a narrator bubble, Bedtime sneak, Night battle synced to `battle_01`, Morning report, save, Day 2.
- Memory: moves and the dog and sneak habits live in `HllMemory`. Unused ones fade each day. A dog that is not fed stops being a friend.
- Co-op: the host owns the campaign, story and battle resolution. Clients send choices, house actions and hit logs as requests. Not yet run across two real machines.
- Tests: `tests/game` drives a full solo loop in code.
