# Endings and reputation

A campaign ending is earned from what the party did. Nothing is picked from a menu. The household, battles and the story report deeds as triggers, the deeds move reputation axes, and at the end of a generation the judge picks the ending those axes and the campaign facts qualify for. The epilogue is then composed from parts, and the ending starts the generation handoff. Decisions D170 to D179.

Code lives in `game/runtime/story/endings/`, content in `game/data/story/endings/` and tests in `tests/story/endings/`.

## Parts

| Part | File | Job |
| --- | --- | --- |
| Axis | `hll_reputation_axis.gd`, `axes/*.tres` | One reputation axis with a word for each end (chaos: gentle or chaotic). |
| Action | `hll_reputation_action.gd`, `actions/*.tres` | A deed: the triggers that report it, the axis changes, tags, a daily cap and a memory name for epilogues. |
| Ending | `hll_ending.gd`, `cores/*.tres` | Requirements, affinity weights, priority, a fallback flag and three core text variants. |
| Beat | `hll_epilogue_beat.gd`, `beats/*.tres` | One epilogue line about one subject, with optional conditions and an optional list of endings it belongs to. |
| Rules | `hll_ending_rules.gd` | The condition language and the limits. |
| Reputation | `hll_reputation.gd` | The event API and the `reputation` campaign section. |
| Judge | `hll_ending_judge.gd` | Picks the earned ending. |
| Composer | `hll_ending_composer.gd` | Builds the epilogue. |
| Cast | `hll_ending_cast.gd` | The names the epilogue talks about, checked. |
| Novelty | `hll_ending_novelty.gd` | The novelty interface, with a local history until the shared `HllNovelty` exists. |
| Transition | `hll_ending_transition.gd` | The adapter to `HllGenerationTransition.begin`. |
| Handoff | `hll_ending_handoff.gd` | Ends the generation with the earned ending. |
| Validator | `hll_ending_validator.gd` | Checks the content inside `HllContent.check`, so inside the smoke test. |

## Reputation

There are six axes: chaos, kindness, sneakiness, bravery, mischief and family bond. Each runs from -1000 to 1000 and starts at 0.

Each baby has its own axes, tag counts and deed counts. The party's value on an axis or tag is the average over the party, rounded, so one baby and six babies face the same thresholds. The party size is the `babies` fact when it is given, and never less than the number of babies who acted. Deeds the whole party shares, such as a won night or a defeated boss, are reported once for each baby who took part.

### Reporting a deed

The host calls `observe(trigger, actor, day, key)`. `observe_any` takes a list of triggers, most specific first, and reports the first one an action owns. A client request goes through `handle_request`, which checks the shape (`trigger`, `actor`, `day`, optional `key`, nothing else) before reading it.

A report is refused, and changes nothing, when:

| Status | Cause |
| --- | --- |
| `UNKNOWN_TRIGGER`, `UNKNOWN_ACTION` | No action owns the trigger or id. |
| `BAD_ACTOR` | The actor is not a lower snake case id. |
| `TOO_MANY_ACTORS` | A ninth actor. |
| `BAD_DAY`, `STALE_DAY` | The day is outside 0..100000 or before the last reported day. |
| `DAILY_CAP` | The actor already did this action `daily_cap` times that day. |
| `BAD_KEY`, `DUPLICATE` | The source key is malformed or was already counted (the last 256 keys are kept). |
| `INVALID` | A client request with the wrong shape. |
| `CLOSED` | The generation has ended. |

Triggers are dotted names. The shipped content uses `household.<verb>` and `household.<verb>.<kind>` for house verbs, `household.dawn.clean|detected` for the dawn result, `household.effect.<effect>` for body-state moves, `household.neighbour.*` and `household.secret.found`, `battle.night.won|lost`, `battle.combo.landed`, `battle.downed.rescue`, `battle.cheer.perfect`, `battle.boss.defeated|spared`, `battle.move.<move>`, and `story.<storylet>.<choice index>` for story choices.

## Choosing the ending

1. An ending qualifies when every requirement holds. A requirement names one axis, tag or fact and a min, a max or both, inclusive.
2. Among the qualifying endings (the fallback never counts here), the highest score wins. The score is the sum of each affinity weight times the party's value on that axis, plus 50 for each requirement.
3. Equal scores go to the higher priority, then to the lower id. No roll is used.
4. When nothing qualifies, the fallback wins.

The facts an ending may read are `bosses_defeated`, `secrets_found`, `days_played`, `neighbours_met`, `suspicion_peak` and `babies`. Unknown facts and values outside 0..100000 are refused.

The validator proves, before content ships, that there are at least ten endings, exactly one fallback with no requirements, and that every other ending wins at the state where its requirements sit exactly on their bounds. A seeded property test then checks that any state gets exactly one valid ending, that the same state always gets the same one, and that its requirements hold.

## The epilogue

The epilogue is read in this order: the ending core, the parents, each baby, the dog, the neighbours, each defeated boss (up to three), what each baby grows up into, and a closing line.

Each slot keeps the beats whose conditions hold (a baby's own axes for baby and legacy beats, the party's for the rest), that belong to the ending or to any ending, and that this epilogue has not used yet. Of those, only the ones the novelty source scores freshest take part, and one is picked by weight from a roll seeded by the caller. A piece plays again only once every fitting piece has been seen. The core variant is chosen the same way.

Texts use tokens. Every text may use `{party}`, `{parents}`, `{parent}`, `{dog}`, `{neighbour}`, `{memory}`, `{generation}`, `{next_generation}`, `{days}` and `{bosses}`. Baby and legacy beats also have `{baby}` and `{trait}`, and their `{memory}` is that baby's most frequent deed. Boss beats also have `{boss}`. The validator refuses a token a text may not use and a memory name that holds braces. Names in the cast are checked: 1 to 24 characters with no braces, brackets, percent signs or control characters.

The validator also proves that every subject has at least five beats and, for every ending, a beat with no conditions, so an epilogue can always be composed. A property test composes 200 seeded campaigns and finds 200 different texts.

## Generation handoff

`HllEndingHandoff.finish(path, payload, reputation, verdict, epilogue, generation, transition)` checks that the verdict is valid and the epilogue belongs to it, records `{ending, generation, lines}` in the reputation's `final` record, writes the `reputation` section into a copy of the payload and calls `transition.begin(path, payload, ending)`. A refused handoff takes the `final` record back. After a handoff begins, the reputation answers every report with `CLOSED`.

`HllEndingTransition.bridge(HllGenerationTransition.new(store))` wraps the host API. An adapter with nothing wired refuses every handoff.

## Save section

The `reputation` section holds the day, each actor's axes, tags and deed counts, today's counts, the recent source keys, the number of recorded deeds and the `final` record. `HllReputation.schema()` describes it, `default_dict()` is the value for a save that has none, and `restore` refuses data that does not fit and changes nothing. The save version is not changed here.

## In the live game

The ending is played (D211). At dawn, once a character has spent `HllWorldFront.ADULT_DAYS` days in the final aging stage, `HllGame.finish_generation()` judges, composes and hands off through `HllEndingTransition.bridge(HllGenerationTransition)`. The epilogue card is shown on every peer, and its button starts the next generation. The composer's novelty is the campaign's shared `HllNovelty` (D212). The deeds reported from the game are listed in D215, and the facts come from the campaign and the world. The `reputation` section is in campaign save version 5.
