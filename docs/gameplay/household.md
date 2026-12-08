# Household day and bedtime

Status: prototype. Implements D012 (readable routines, distractions, physical comedy). Numbers below are first-pass tunables, not accepted design. The rules (items, needs, suspicion, powers, the escape and the dawn) are the [household engine](household-engine.md)'s; this page describes the scene that shows them.

Code: `game/runtime/household/`. Scene: `game/scenes/house/house.tscn`.

## The house

A top-down floor plan about three screens wide: the nursery on the left, a hallway in the middle and the kitchen on the right. The camera is a smoothed `Camera2D` that follows the baby.

## Phases

`HllHousehold` shows three phases. It is given an `HllHouseLink` first; the scene opened on its own makes a one-baby household of its own.

| Call | What happens | Ends with |
| --- | --- | --- |
| `start_day()` | Warm daylight. 90 second day shown on a sun-dial clock. | `day_finished` when the timer runs out or the baby naps in the crib |
| `start_bedtime()` | Dark palette. The baby climbs out of the crib (one step a second), then sneaks to the window or the front door. | `escaped(true)` at the window or door, `escaped(false)` on the third catch |
| `start_dawn()` | Early light. The baby starts at the front door and walks back to the crib before the parent wakes. | `dawn_finished(result)` when the household decides: `clean`, `detected`, `late` or `stayed_in` |

The demo scene starts a day on its own. Press `B` for bedtime and `N` for a new day.

## Controls

| Input | Action |
| --- | --- |
| `move_*` (WASD) | Waddle. Squash and stretch, dust puffs. |
| `sneak` (Shift) | Slow, quiet crawl. Shortens how far the parent can see and leaves no dust. |
| `interact` (E) | Use the nearest highlighted object. |

## Interactables

What pressing interact asks of the household depends on the phase and on what the baby holds (`HllHouseActions`). The household answers with a sentence; a refusal changes nothing.

| Object | Day | Sunset | Dawn |
| --- | --- | --- | --- |
| Flashlight | Take it from the shelf. Lights a cone at night. | | |
| Blanket | Take it, then hug it (comfort). | Take it, hug it. | |
| Toy pile | | Take a toy and throw it (a noise that draws the parent). | |
| Vase | Slow-motion wobble, then a crash. | | |
| Dog | Feed it a cookie in hand, or pet it once it is a friend. | | |
| Cookie jar | Take a cookie, then eat it (sugar rush). | | |
| Bottle | Drink (hunger). | | |
| Toy chest | Hide in the scene only. | Hide or come out (the household's escape counts it). | |
| Crib | Nap (rest); ends the day. | Tuck the blanket in as a decoy. | Climb back in. |

## Parent and suspicion

The parent walks the room the household says it is in, at the household's speed, and sees as far as the household's watch level allows. A soft wedge shows what they can see; a small circle notices anything very close; walls block the view. A parent in the bedroom is off the floor plan and sees nobody.

- By day the parent only cares about mischief: something the baby did in the last 4 seconds (flashlight, vase, cookie).
- At bedtime any sighting of a baby that is out of the crib and not hiding counts.
- The scene reports a sighting; the household raises suspicion with its reason, and counts a catch. Day: the third catch plops the baby in the crib. Bedtime: each catch sends the baby back to the crib, the third fails the escape.
- The HUD shows suspicion, the watch level, the baby's needs and the household's latest reasons.

The vision cone and the three-strikes count are `HllHouseholdRules` and are covered by `tests/household/`. Everything else is the [household engine](household-engine.md).

## Qualities

The household mirrors its facts into the campaign after every change, for the story: `suspicion` (0 to 100), `has_flashlight`, `vase_broken`, `dog_friend` and `cookies_eaten`. A story choice that changes them is taken back into the household.

## Known gaps

- No art beyond shapes drawn in code. Workstream A supplies final characters and environments.
- No audio.
- Day mischief does not yet read `mem_<id>` qualities; sneaking reads `mem_sneak`.
