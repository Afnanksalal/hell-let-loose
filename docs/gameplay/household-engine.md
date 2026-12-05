# Household engine

The prototype rules for daytime care, parental supervision, the crib escape, the dawn return and the powers that carry daytime behavior into battle. The code is in `game/runtime/household/` (`HllHouseholdEngine` and the classes it owns). The numbers are in `game/data/household/household_tuning.tres`. Decisions: [D050 to D059](../../decisions/register.md). Design intent: [daytime and stealth](daytime-and-stealth.md).

Every number on this page is a prototype value held in data, not a balance commitment ([D054](../../decisions/register.md)).

## Authority and determinism

The host owns one `HllHouseholdEngine`. It reads no clock and no global random source.

- Time arrives as the host's `now_msec`. The engine counts whole seconds since the phase began, so one `advance` of ten seconds gives the same household as ten of one second.
- Dice come from `HllHouseRoll.roll(seed, day, second, salt)`, a pure function. Nothing about a roll is saved, and two peers always agree.
- The same seed and the same accepted requests give the same household. `to_dict()` of two such runs is equal.
- Values are kept to six decimals (`HllHouseholdTuning.quantize`), so a save written as text restores exactly.

A client sends `{"id", "verb", "item"?, "spot"?, "target"?}` to `handle`. The host supplies the actor, the room and the distance it measured, and the clock. The engine checks shape, ids, actor, room, reach, phase, items, needs and cooldowns before it changes anything. A refused request returns a code and a sentence for the player and changes nothing. A repeated request id returns the first answer with `duplicate` set; the memory is 64 answers per baby.

| Verb | Phases | What it does |
| --- | --- | --- |
| `take`, `drop` | day, sunset, dawn | Pick up or put down an item at a spot the baby may use. |
| `eat` | day | Eat a held cookie. |
| `feed_dog` | day | Give a held cookie to the dog in the hall. |
| `feed` | day, sunset | Drink from the bottle in the kitchen. |
| `hug` | day, sunset, dawn | Hug the baby's blanket (it must be held). |
| `pet_dog` | day | Pet the dog, once it is a friend. |
| `nap` | day | Nap at the crib. |
| `break_vase` | day | Knock the vase over in the hall. |
| `climb`, `hide`, `unhide` | sunset | Climb out of the crib, hide in or leave the toy chest. |
| `assist` | sunset | A free teammate adds a climbing step for a baby in the crib. |
| `distract` | sunset, dawn | Throw a held toy to make noise in the baby's room. |
| `return_home` | dawn | Get back into the crib. |

The host also calls `enter_phase(phase, day, now_msec)` along the phase machine's edges, `report_room(actor, room)`, `report_seen(actor)` when its own vision check says a parent saw the baby, and `record_night_outcome(outcome)`.

## Items

Every household item is held by one `HllItemLedger` (`engine.ledger`) and nothing else moves it ([D051](../../decisions/register.md)). `HllHouseItems` declares the kinds, spots and starting layout: a flashlight on the nursery shelf, three cookies in the jar, a bottle at the high chair, the vase in the hall, two toys in the chest, and a blanket per baby. A baby holds two things. At each new day the jar and the chest are refilled and used-up items are dropped from the ledger so it stays small.

The house scene holds no items of its own; it asks the household for them (see "In the game" below).

## Baby needs

Three needs run from 0 (empty) to 1 (content): hunger, rest and comfort. Below 0.3 a need is low, from 0.6 it is good, and at 0.9 it is full.

| Need | Ways to meet it | Good | Low |
| --- | --- | --- | --- |
| Hunger | The bottle (+0.6, reusable, kitchen only) or a cookie (+0.35, scarce, and it earns Sugar Rush) | +6 max hp in the night's battle | Cries now and then, and -4 max hp |
| Rest | A nap at the crib (+0.5, the baby is busy for 6 seconds, the house relaxes) | Quieter at night (noise x0.75) | Clumsy and loud at night (noise x1.3) |
| Comfort | The blanket (+0.5, earns Cozy Snuggle) or petting the dog (+0.3) | Fusses less and suspicion drains faster | Whimpers now and then |

The rules that keep these choices from becoming chores:

- A need at or above the full line refuses its action (`NOT_NEEDED`), and each action has a 15 second cooldown, so there is nothing to top up.
- The drain is slow enough that one action per need carries a whole day with no cry. The tests check this for 40 seeds.
- An unattended day is bounded: at most two cries per baby per day, a quiet cry that nobody hears costs nothing, and a cry a parent hears is answered by the parent, who soothes the lowest need.
- A low need is readable. `needs_report` gives the level, the state, a label ("Hungry"), the consequence and a hint for what helps. Any one action recovers it and the report changes at once.

## Parent routine and suspicion

The parent follows a repeating routine by day (cooking in the kitchen, tidying the hall, checking the nursery, washing up). At sunset the supervision tier decides where they are. Rooms are a graph: the nursery and kitchen and bedroom all open on the hall. A noise is heard when the parent is within a number of rooms of it that depends on how loud it is (one room for a quiet noise, two for a loud one). From the alert tier the monitor hears every noise in the nursery at sunset. A heard noise sends the parent to investigate for 8 seconds. Missing objects (the flashlight, a cookie) are noticed when the parent is in the room they belong to, once each.

Suspicion is one number from 0 to 100 that changes only through a cause. Every change is logged with the cause, the size, the value after it and a sentence for the player:

| Cause | Change | Reason shown |
| --- | --- | --- |
| `noise_crash` | +25 | The vase crashed and a parent heard it. |
| `noise_cry` | +8 | The baby cried and a parent heard it. |
| `noise_climb`, `noise_toy` | +4, +3 | Scrabbling or a thrown toy was heard. |
| `seen_mischief` | +15 | A parent saw you up to mischief. |
| `missing_item` | +10 | A parent noticed something was missing. |
| `put_back` | -8 | You put back what a parent had missed. |
| `nap_relief` | -4 | A quiet nap put the house at ease. |
| `calm_decay` | -0.6 a second after 4 calm seconds | Things stayed quiet, so the worry faded. |
| `day_carry` | half is kept | A new day: part of yesterday's worry is forgotten. |
| `seen_escaping`, `empty_crib` | +12, +20 | A parent caught the baby out of the crib, or found an empty crib. |
| `late_return`, `detected_return` | +10, +15 | Back too late, or caught getting back in. |
| `clean_return` | -15 | Back in the crib unseen. |

A noise nobody heard changes nothing, and the noise event says so. Putting something back only helps when the parent had already noticed it was gone, so taking and returning an item does not farm relief. `explain()` returns the tier's summary and the latest real causes in plain sentences; `supervision()` returns the tier, the parent's room and activity, the monitor, the check interval and the parent's speed and view for the scene.

Tiers start at 25, 50 and 75: relaxed (a sleeping parent, no checks), watchful (television in the hall, a nursery check every 30 seconds), alert (monitor on, every 20 seconds) and suspicious (every 12 seconds). Suspicion carries unchanged from day into sunset, night and dawn, and half of it carries into the next day.

## Powers

A power is earned by a behavior and used in the night's battle. Rules, all from the tuning:

- **Discovery.** A power is unknown until its behavior is done once. Until then `hints()` shows only a hint. Doing the behavior emits `power_discovered` and `power_gained`.
- **Duration.** A power lasts a number of nights. A night counts only when the night phase is played, and only for powers in the night's loadout. A sunset that ends in bed (sunset straight to dawn) spends nothing.
- **Stacking.** Repeating a behavior refreshes the power, extends it up to a cap, or does nothing, as its definition says. Different powers never merge.
- **Slots.** Two powers go into the night. With more earned, the baby picks with `set_loadout`, and the choice locks when the night starts.
- **Reset.** A power lists events that end it at once. Powers keep their remaining nights across the sunset transition and across saves.

| Power | Earned by | Battle effect | Cost |
| --- | --- | --- | --- |
| Sugar Rush | Eating a cookie | Adds Teething Chomp (26 power) to the moves | -6 max hp, one night, ended if caught at sunset |
| Biscuit's Pal | Giving the dog a cookie | +14 max hp | Costs a cookie, two nights, extends to five |
| Cozy Snuggle | Hugging the blanket | Adds Cuddle Heal to the moves | Two nights, ended by a detected return, and the blanket is also the best decoy |

## Battle link

`engine.battle_participant(seat, known_moves)` returns a new `HllBattleParticipant` with the baby's powers and its needs preparation applied: max hp changed (never below 1 or above the battle engine's limit) and granted moves added when the engine knows them. The battle engine is used only through its public API (`HllBattleParticipant.make`, `HllBattleEngine.create_default`, `legal_moves`, `submit`). The tests show that a baby with Sugar Rush may submit Teething Chomp and one without is refused with `illegal_move`, that Biscuit's Pal keeps a baby fighting longer over 40 seeded battles, and that Sugar Rush deals more damage over 40 seeded battles despite the lost hp.

## Crib escape and dawn return

At sunset each baby is in one stage: in the crib, climbing (three steps, one per second), on the floor, hiding in the toy chest, out of the nursery, and at dawn returning, home clean or home detected.

- The parent checks the nursery on the tier's schedule. A check finds a baby climbing or on the floor and puts it back in the crib. A hiding baby is missed. A crib that is empty and has no decoy (the baby's blanket put down in it) alarms the parent for that baby.
- A free teammate (out of the crib, in the nursery, within reach) can add a climbing step for a baby still in the crib, with a 4 second rest between helps.
- A thrown toy makes noise in the thrower's room. The parent goes to investigate, and a nursery check that comes due is delayed until they are done.
- At dawn every baby that was out must return to its crib before the parent wakes at 30 seconds (8 seconds earlier for each alarmed baby). Back in time and never alarmed is a clean return. Later, or already alarmed, is a detected return. A baby still out when the dawn ends is found.
- The return does not depend on the night: the dawn is played the same whether the night was won, lost or abandoned.

Next-day consequences, applied when the day starts and explained to the player:

| Return | Suspicion | Next day |
| --- | --- | --- |
| Clean | -15 | Rest starts at 0.95, no extra watch |
| Detected | +15, +10 more if late | One tier closer watch for 45 seconds, the cookie jar is out of reach for 40 seconds, rest starts at 0.35, and a power that lists `detected_return` ends |
| Nobody left | none | A normal day |

## Saving

The household is saved in the campaign payload under `household`, with the items in `items` (the household's ledger), in save version 3. `HllSave.payload_of(..., household)` and `HllSave.save_game(..., household)` write it. `restore(data, items)` validates the whole thing against `save_schema()` on a scratch household first and changes nothing when anything is wrong. A save from version 2 upgrades with the household of a game that has not started; the game starts a new household when `restore` refuses it. See [foundation core](../architecture/foundation-core.md).

## In the game

`HllGame` owns one `HllHomeFront` ([D100, D101](../../decisions/register.md)). On the authority it holds an `HllHouseHost`, which owns the engine and measures what the engine asks the host for. Each house scene talks to the household only through an `HllHouseLink`.

| Part | Job |
| --- | --- |
| `HllHouseholdState` | What the household is, what may be read of it, its saved form and invariants. |
| `HllHouseholdEngine` | Extends it: setup, phases, time and requests. |
| `HllHouseHost` | The host's measurements: each baby's position (clamped to a walk of 420 px/s plus 48 px), its room on the floor plan, the reach to the thing it names, the item of the kind it names, whether the parent could have seen it (only in the parent's room), the three-strikes count and whether a baby really got out at bedtime. |
| `HllHouseLink` | The scene's only door: `request(verb, fields, pos, then)`, `report_position`, `claim_seen`, and the answers, events and view that come back. |
| `HllLocalHouse` | Joins the authority's own scene to the host directly. |
| `HllHouseActions` | What pressing interact at a thing asks, by phase and by what the baby holds. |
| `HllHomeFront` | Starts and saves the household with the campaign, follows the phase machine, mirrors the household into the campaign for the story, takes in the story's changes (`story_choice` cause), carries the requests over the network (`house_act`, `house_pos`, `house_seen`, `bedtime_result`, each with its own spec) and sends each baby its view. |

The scene keeps the parts that are only seen: the parent's vision cone (`HllHouseholdRules.parent_sees`), the camera and the feel. The parent walks the room the household says it is in, at the household's speed and view. Bedtime starts in the crib: the scene climbs one step a second and the baby can move once the household says it is on the floor. Dawn is played: the baby walks home to the crib, and the household decides clean, detected or late. At night every baby leaves what it carries at home, so the battle bottle is the only thing in its hands. A baby holds two household things plus the bottle.

## Not done here

- Playtest observations for the needs (interruption frequency, how daytime feels) have not been collected; the values are starting points (issue #24).
- Power definitions, text and the three battle effects are drafts. A fourth need (hygiene) and a babysitter or dog complication at sunset are not in the engine.
