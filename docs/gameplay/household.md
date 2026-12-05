# Household day and bedtime

Status: prototype. Implements D012 (readable routines, distractions, physical comedy). Numbers below are first-pass tunables, not accepted design.

Code: `game/runtime/household/`. Scene: `game/scenes/house/house.tscn`.

## The house

A top-down floor plan about three screens wide: the nursery on the left, a hallway in the middle and the kitchen on the right. The camera is a smoothed `Camera2D` that follows the baby.

## Phases

`HllHousehold` runs two phases against a `CampaignState`.

| Call | What happens | Ends with |
| --- | --- | --- |
| `start_day(state)` | Warm daylight. 90 second day shown on a sun-dial clock. | `day_finished` when the timer runs out or the baby climbs into the crib |
| `start_bedtime(state)` | Dark palette. Reach the window or the front door without being caught. | `escaped(true)` at the window or door, `escaped(false)` on the third catch |

The demo scene starts a day on its own. Press `B` for bedtime and `N` for a new day.

## Controls

| Input | Action |
| --- | --- |
| `move_*` (WASD) | Waddle. Squash and stretch, dust puffs. |
| `sneak` (Shift) | Slow, quiet crawl. Shortens how far the parent can see and leaves no dust. |
| `interact` (E) | Use the nearest highlighted object. |

## Interactables

| Object | Effect | Qualities written |
| --- | --- | --- |
| Flashlight | Taken from the nursery shelf. Lights a cone at bedtime. | `has_flashlight` |
| Vase | Slow-motion wobble, then a crash. Parent rushes to the spot. | `vase_broken`, `suspicion` +25 |
| Dog | Needs a cookie in your pocket. Makes the dog a friend. | `dog_friend` |
| Cookie jar | Eat one, pocket one, get a short sugar-rush speed burst. | `cookies_eaten` +1 |
| Toy chest | Hide inside. A hidden baby is never seen. Interact again to climb out. | none |
| Crib | Ends the day. | none |

`cookie_pocket` and `caught_today` are household-internal qualities.

## Parent and suspicion

The parent walks a looping route between rooms and pauses in several spots. A soft wedge shows what they can see. A small circle around the parent notices anything very close.

- By day the parent only cares about mischief: anything the baby did in the last 4 seconds (flashlight, vase, cookie jar).
- At bedtime any sighting of a baby who is not hiding counts.
- A sighting adds 15 suspicion, shows a big "!" and a funny line, and counts as a catch. Vision is blocked by walls.
- Day: the third catch plops the baby back in the crib and resets the count.
- Bedtime: each catch sends the baby back to the start. The third catch fails the escape.
- Suspicion drifts down 0.6 per second after 4 calm seconds.
- At bedtime the parent walks faster as suspicion rises, up to 1.8 times normal at 100.

Vision, suspicion and catch rules are pure functions in `HllHouseholdRules` and are covered by `tests/household/`.

## Qualities

| Quality | Meaning |
| --- | --- |
| `suspicion` | 0 to 100 |
| `has_flashlight`, `vase_broken`, `dog_friend` | Booleans |
| `cookies_eaten` | Integer count |

## Known gaps

- No art beyond shapes drawn in code. Workstream A supplies final characters and environments.
- No audio.
- Nothing yet reads `mem_<id>` qualities during the day.
