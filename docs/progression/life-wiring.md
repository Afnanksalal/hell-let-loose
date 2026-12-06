# Life in the live game

This page describes how the life stages (W5), the social systems (W6) and the items (W4) run in the game. The decisions are D220 to D229 in the [decision register](../../decisions/register.md). All numbers are drafts for playtest.

## Who owns what

`HllGrowthFront` owns an `HllLifeFront` on the authority (solo, or the host of a co-op game). The life front holds the stage book, the social state and the item section, and is called at fixed points:

| When | What happens |
| --- | --- |
| The host accepts a household verb | The verb counts toward the day's tally, the character's stage verbs, a first-time milestone, quests and trust |
| A night's battle ends | Tokens for a first win over a foe, trust for babies who won together, the first fight and first win milestones |
| A night is paid | Ingredients and maybe an item drop, once per reward id |
| Dawn | Stage rules start from the day's verbs, characters move up a stage, elders and mentors fade at a season's end, the social systems end their day, and the next day's rules are worked out |

## One aging path

`HllStageTransition` is the only step that moves a character to the next stage. It runs at dawn for every character and reads the signals the campaign holds: milestones, memories, story choices and mastery. Time alone never moves anyone. `HllAgeTransition` is gone.

The stage ids are baby, toddler, kid, teen and adult everywhere. Older saves that wrote another name are migrated.

## Stage rules and elders

`HllLifeEffects` turns the household rules of the scene's stage (the youngest present) and the help of present elders into a few numbers. The household reads them when suspicion rises, when a baby cries and when suspicion calms. The battle reads them at the start of every round (diaper bombs and the elders' mending) and in every hit the babies deal. The triggers and the numbers are in `game/data/aging/life_effects.json`.

## Screens

- **Crafting table:** a table in the nursery. By day it opens a panel to pick up to four ingredients and a verb, make the item, and equip up to three skills.
- **Sticker stand:** a STICKERS button on the morning card. It sells four shop cosmetics a day for the player's own stickers.
- **Mentor card:** a free GROWN-UP card in a fighter's move menu while a mentor can be called.

Each screen is reachable with the keyboard and a controller, and the UI audit covers it.

## Saves

Campaign version 5 adds the `stages`, `social` and `gear` sections, with one migration from version 4. They are replicated in the `growth` domain, so checkpoints carry them too.

## Generation change

`HllGame.finish_generation` runs the handoff. The adults become elders and mentors. Keepsakes and cosmetics carry as heirlooms. Everything else in the life sections starts fresh.

## Gaps

- No finale content calls `finish_generation` yet.
- The unlock list is kept in the campaign until the world group's `HllUnlocks` lands.
- Keepsake use and spending tokens have no screen yet. The host handles both requests (`life_social`).
