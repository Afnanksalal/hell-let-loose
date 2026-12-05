---
name: story-engine
description: Design and build the player-driven plot system (no fixed storyline). Use when adding story content, campaign state or event selection.
---

# Story engine

The plot is not written as a line. It is a pool of small authored pieces (storylets). Player actions change campaign state. State decides which pieces can fire next.

## Parts

| Part | Job |
| --- | --- |
| Quality | A named number or flag in campaign state (`suspicion`, `dog_friend`, `vase_broken`) |
| Storylet | A `Resource` with `id`, conditions on qualities, text, choices, and effects on qualities |
| Selector | Runs on the host. Filters eligible storylets, weights them, picks one |
| Journal | Log of fired storylets and choices. Enables callbacks in narration |

## Rules

1. Every player action writes qualities. No action is cosmetic by accident.
2. Storylets are data in `game/data/story/`. Code has no story text.
3. The host runs the selector. Clients only show the result.
4. Selection uses a seeded RNG stored in the save, so a run can be replayed in a test.
5. Each storylet has a test: given state X, it is eligible; after choice Y, quality Z changes.
6. Chain depth and mystery arcs come from qualities (`clue_count >= 3`), not from a fixed order.
7. Check `decisions/register.md` D004 and D011 before changing the model.
