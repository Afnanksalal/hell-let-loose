# Story engine

The host-side layer that turns authored story into a day the party plays: it picks a storylet from the campaign state, offers it, applies the party's choice, keeps the journal, narrates, and refuses anything that would leave the story contradicting itself. It lives in `game/runtime/story/`. Nothing here reads a clock or a global random source, and nothing depends on a scene.

Authoring (storylet fields, conditions, effects, selection) is in [Story engine](../narrative/story-engine.md). Decisions: [D060](../../decisions/register.md) to [D069](../../decisions/register.md). Issues #37, #38, #39, #36 and #5.

## Parts

| Class | Job |
| --- | --- |
| `HllStorylet`, `HllClue`, `HllObjective`, `HllNarrationLine` | Authored Resources. Each has a registry kind (`storylet`, `clue`, `objective`, `narration`) and is found by id through `HllRegistry`. |
| `HllStorySelector` | Filters, ranks and picks a storylet; applies a choice's effects and logs it in the campaign journal. |
| `HllStoryEngine` | The director. Offers a phase, applies a choice (or a party vote), handles absent participants, interruption and resume. |
| `HllStoryJournal` | Objectives and clues, shared or personal, the narration already told and the storylet waiting for a choice. Saved with the campaign. |
| `HllStoryContract` | The declared qualities, rival flags, results only the game writes and the episodes that must finish. |
| `HllStoryValidator`, `HllStoryExplorer` | The static check and the day-cycle exploration run by `HllContent.check`. |
| `HllStoryVote` | Settles one choice for a party. |
| `HllNarrationPipeline` | Turns state into subtitle and voice cues with volume, mute and subtitle settings. |
| `HllNarrator` | The earlier rule-based callback lines the scene still uses. |

Content: `game/data/story/` (storylets), `game/data/story/clues/`, `game/data/story/objectives/`, `game/data/story/narration/`. File name equals id. Texts are in the base catalogue `game/data/locale/en.json` and checked against the Resources like every other kind.

## Prerequisites and outcomes

A storylet's `conditions` are its prerequisites. A choice's `effects` write campaign qualities and its `journal` entries open or close an objective or discover a clue. Both are persistent: qualities are in the campaign, the journal in the story section of the save. A choice may carry its own `conditions` and is hidden until they hold, so a party that skipped an earlier step sees only the choices that still make sense.

`@day` is a reserved quality that reads the campaign day, so an episode can start on day two without a flag.

### What the validator rejects

`HllContent.check()` (and so the `--smoke-test` run and the registry test) calls `HllStoryValidator.validate`. A shipped storylet that does any of the following is a content error with a line that names the storylet and the choice:

- reads or writes a quality `HllStoryContract` does not declare, uses a wrong value type, sets a counter outside its range or changes it by more than its whole range;
- needs a flag and forbids it, needs a counter at least 50 and at most 20, needs two different values of one quality, or needs rival flags together (`night_won` and `night_lost`);
- writes rival flags true in one choice, writes one quality two ways in one choice, completes and fails one objective in one choice, or sets a result only the game may set;
- has every choice hidden by conditions, a follow-up that loops, a follow-up in another phase, or a follow-up that needs what the choice just cleared;
- names a participant that is not declared, has participants without a fallback, or has fallbacks that never reach a storylet that needs nobody;
- discovers a clue or touches an objective that does not exist, leaves a clue nobody can discover, or leaves an objective that nobody opens or closes, or that needs more clues than point at it;
- has narration with `{choice}` and no `after_choice`, an `after_choice` that names a choice that does not exist, or empty text.

When those pass, `HllStoryExplorer` plays the day cycle over every state the story can reach. A state is one byte per flag or enum. The party starts each day with any combination of the flags the rest of the game can set (`vase_broken`, `has_flashlight`, `dog_friend`, `away_*`). A day is day, sunset, then either the bedtime escape fails (night skipped) or the night plays and the battle writes `night_won` or `night_lost`, then dawn. Counters are not in the state: a counter condition counts as met when asking whether something can happen and as unmet when asking whether something is guaranteed. The exploration reports:

- a branch that can leave rival flags true together, for example a night opened and never cleared meeting a bedtime that fails;
- a phase with nothing guaranteed to play, so a party could meet an empty phase;
- an episode that can start and then reach its closing phase with a storylet whose choice does not set the done flag and end the objective.

The exploration has a budget (20000 day states). Past it, the validator reports that the flags have multiplied beyond review.

## Participants and interruption

A storylet may list `participants` (`dog`, `mom`, `dad`) and must then name a `fallback_id` in the same phase. A participant is away while the quality `away_<id>` is set.

| Situation | Result |
| --- | --- |
| Picked storylet needs someone who is away | `FALLBACK`: the fallback plays; the original is not marked played and can return. `Offer.replaced` and `Offer.away` say why. |
| Nobody can stand in | `UNAVAILABLE`: nothing is offered and nothing is marked played. |
| Someone leaves while the storylet waits | `set_away` swaps in the fallback (or drops the storylet) and the old offer's serial goes stale. |
| The session is interrupted | `interrupt(reason)`: active objectives become `interrupted`, offers answer `INTERRUPTED`, choices are refused, the waiting storylet is kept. |
| The session resumes | `resume()`: objectives return to `active` and the same storylet is offered again. No new roll, even after a save and reload. |

## Choosing

`begin_phase(phase)` returns an `Offer`: `OFFERED`, `FALLBACK`, `RESUMED`, `NOTHING`, `UNAVAILABLE` or `INTERRUPTED`, the storylet, the indexes of the choices on offer and a serial. `choose(index, characters, serial)` returns an `Outcome`:

| Status | Meaning | State changed |
| --- | --- | --- |
| `APPLIED` | Effects, journal entries and the log entry were applied; `follow_up` and its `offer` are set when a follow-up begins. | yes |
| `NO_STORYLET`, `INTERRUPTED`, `STALE`, `NOT_AVAILABLE` | Nothing waiting, session frozen, an old offer's serial, or an index that is out of range or hidden. | no |
| `CONTRADICTION` | The choice would add a broken rule (`HllStoryContract.state_problems`). Problems are listed. | no |
| `INVALID_CONTENT` | The choice names a journal id that does not exist. | no |

The engine applies a choice to a trial copy first and compares its problems with the problems the state already had, so an old problem cannot block every later choice. A choice taken twice applies once.

The pick is seeded from `rng_seed`, the day, the phase and the journal length, as before, so the same seed, state and choices always tell the same story.

### Party choices

`choose_by_vote(votes)` settles a choice for a party. `votes` maps a character id to a choice index. The most votes win; a tie goes to a seeded roll (the same votes and seed always give the same winner, whatever the seat order); a vote for a hidden or non-existent choice, or of the wrong type, is ignored; no valid vote at all takes the first choice on offer, so an idle party still moves on. The characters who voted for the winner are the supporters: each finds a personal clue the choice discovers, and a shared clue is credited to the first. A host that wants a leader's choice to decide calls `choose` directly.

## Journal and clues

| | Shared clue | Personal clue |
| --- | --- | --- |
| Stored | once for the party | once per character who found it |
| Shown to | every character, including one who joins late or missed the moment | only the finder |
| Gates the story | yes, through the `clue_<id>` flag the engine sets in the campaign | no, it never changes what the party is offered |

An objective is `active`, then `done` or `failed`, or `interrupted` while the session is frozen. `HllObjective.clues_needed` is how many different clues of that objective solve it, so no single clue blocks the story. A `complete` entry only completes when the party holds that many; otherwise the objective ends as `failed`, so the journal never claims what the party did not learn.

`HllStoryJournal.view(registry, character)` returns every opened objective with the clues that character can see. It leaves out undiscovered clues, objectives that never opened, and the number of clues that remain.

A party that missed the first clue still has a way to learn it: a later storylet offers a choice that is visible only while the clue flag is missing (the sunset choice in the first episode), and the objective can be solved from the other clues.

## Saving

The campaign save is version 3. The payload gains a required `story` section:

```text
{"version": 1,
 "objectives": {"<id>": {"state": "active|done|failed|interrupted", "day": n}},
 "clues": [{"id": "<id>", "day": n, "by": "<character>", "scope": 0|1}],
 "narrated": ["<line id>"],
 "pending": {"storylet": "<id>", "phase": 0..4}}
```

`HllStoryJournal.schema()` is the `HllSchema` spec the codec uses, with caps of 64 objectives, 512 clues and 512 narrated lines. `HllSave.save_game(..., items, story)` writes it and `HllSave.load_game` returns it as `"story"`. A version 2 save upgrades with an empty journal; a version 1 save upgrades through both steps. Restoring a damaged journal changes nothing and returns the problem; a damaged section makes the save `INVALID` like any other damaged section. `pending` lets a reload or a reconnect offer the storylet that was waiting.

## Narration

`HllNarrationPipeline.plan(phase, state, journal)` lists the cues that would play now; `play` also marks the lines as told and delivers each cue to `cue_ready` and to the optional `sink` Callable.

- A line speaks only in its phase, only once per campaign, and only when its conditions hold, its `after_clue` clue has been discovered and its `after_choice` choice was really made (the latest time the party took that storylet).
- At most two lines per phase, highest priority first, so narration marks discoveries and consequences and not every action.
- `{choice}` becomes the label of the option the party took. `{quality}` placeholders read the campaign.
- Text and the quoted label come from the catalogue by key (`narration.<id>.text`, `storylet.<id>.choice_<n>_label`) through `HllLocale`, falling back to the authored text. A missing translation never silences a line.
- Settings: `volume` (0 to 1, non-finite values ignored), `muted` and `subtitles`, each with a `settings_changed` signal and `settings_to_dict` and `apply_settings` for saving (untrusted input is checked). A cue carries `voice_gain` (zero when muted or when the line has no voice), `show_subtitle` and `seconds` (reading time, clamped from 2 to 12).

### Rights and localization

No recorded voice ships. `voice_id` is reserved for an audio asset id, and every shipped line is subtitle-only. Before any voice, translation or audio is added, record who made it, the license and the source in [THIRD_PARTY](../../THIRD_PARTY.md). Localization needs: the base catalogue stays `en`; another language is a catalogue of the same keys (`HllLocale`), checked by `HllRegistry.check_locale`; sentences keep `{choice}` and `{quality}` placeholders intact; narration lines are written so that the quoted option can sit inside a sentence in any word order.

## The first episode: the missing sock

Written content, one episode, drafted jokes: [D068](../../decisions/register.md).

| Phase | Storylet | What it does |
| --- | --- | --- |
| Day (from day two) | `ep1_day_sock_trail` | A warm sock and a fluff trail. Follow it (shared clue), let the dog sniff (personal clue, needs the dog), or ignore it and nap. Opens the objective. With the dog away, `ep1_day_sock_trail_alone`. |
| Sunset | `ep1_sunset_laundry_chat` | Mom counts socks. Listen (shared clue), hide the sock, hand it back, or, only for a party that missed the trail, ask what it missed (shared clue). |
| Sunset | `ep1_sunset_lights_out` | Only when suspicion is 60 or more: Mom counts again. |
| Night | `ep1_night_sock_monster` | The sock monster. Square up, toss the hidden sock, or peek into the basket (follow-up `ep1_night_basket`, shared clue). Opens the night battle. |
| Dawn | `ep1_dawn_triumph`, `ep1_dawn_defeat`, `ep1_dawn_caught`, `ep1_dawn_slept` | Four endings. Each sets `ep1_done`, `ep1_outcome` and `ep1_aftermath`, ends the objective and clears the night flags. |
| Next day | `ep1_day_after_proud`, `_wary`, `_sleepy` | The household's mood changes what the next day offers. |

Failure paths: the bedtime escape fails (the night is skipped, outcome `caught`), the battle is lost (`defeat`), or the night passes with no battle (`slept`). Each ends with a `wary` or `sleepy` aftermath and a cost, never a dead end.

Party choice: every storylet takes its choice through `choose` (one character) or `choose_by_vote` (the party).

### Observed in the headless playthrough

`tests/story/test_episode_playthrough.gd` plays every branch (suspicion calm or high, dog present or away, every choice, bedtime caught or not, battle won, lost or skipped): 198 branches, each four to six storylets long.

| Observation | Number | Note |
| --- | --- | --- |
| Outcomes | triumph 76, defeat 46, caught 38, slept 38 | All four reachable. |
| Objective | done in 20 branches, failed in 178 | Pacing problem: two clues are needed and a branch usually finds one or none. A win at night still ends `failed` without them. Tuning options: one clue needed, or a second clue at sunset. |
| Party that ignored the trail | 38 branches, 2 solve the case | Possible, but narrow: it needs the listen choice at sunset and the basket at night. |
| Narration | 372 cues over 198 branches | About two per branch. Every line is heard on some branch. |
| Length | 4 steps in 38, 5 in 139, 6 in 21 | Day, sunset, night (and a follow-up), dawn, next morning. |

## Integration

`HllGame` runs the story through `HllStoryFront` ([D102](../../decisions/register.md)), which holds the host's `HllStoryEngine` and `HllNarrationPipeline`:

1. A new or loaded game calls `begin(campaign, journal)`; the journal comes from `HllSave.load_game(path)["story"]`.
2. Each phase calls `offer(phase)`: the engine's `begin_phase`, then `HllNarrationPipeline.play`. The offer goes to every peer as plain data (`id`, `serial`, `choices`, `cues`); the bubble shows only the choices on offer and the narration lines.
3. Each present baby votes (`story_choice` with the choice index and the offer's serial). The host settles with `choose_by_vote` when everyone voted or after 45 seconds, and sends the outcome with the follow-up offer.
4. A player who leaves is marked away (`set_away`); when that swaps the waiting storylet for its fallback, the new offer goes out at once.
5. The household takes in what a choice changed (`HllHomeFront.adopt_story`).
6. The journal is saved with the campaign (`HllSave.save_game(..., household, journal)`).

The story bubble still adds the older rule-based callbacks of `HllNarrator` when a phase has no narration line.

## Tests

`tests/story/` covers the validator (each rule fires, shipped content is clean), the engine (offers, fallbacks, interruption, refusals that change nothing, contradiction guard, votes), the journal and its save (round trip, upgrade from versions 1 and 2, damage), narration (callbacks, localization, mute, volume, told once), the episode (every branch) and a seeded random-play property test (`HLL_FUZZ_SEED`, `HLL_FUZZ_ITERATIONS`) that checks for contradictory state, soft locks, refused requests that change something, saves that change the story and a journal that shows what it should not.
