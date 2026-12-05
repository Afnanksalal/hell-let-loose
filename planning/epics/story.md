# Neighborhood story and narration

Deliver one authored incident across day, night and the next morning, with meaningful branches and narration.

[Epic #16](https://github.com/Afnanksalal/hell-let-loose/issues/16) · [Design](../../docs/narrative/story-director.md)

## Work items

### Outline the first connected story episode

[Issue #5](https://github.com/Afnanksalal/hell-let-loose/issues/5) · P1 · G1

- [x] Connect a daytime choice, sunset complication, battle and next-day consequence.
- [x] Place narration and alternate outcomes around player choices.
- [x] Settle the episode scope and identify any unresolved setting details. Scope is D068; the jokes, names and the sock monster stay drafts.

### Implement authored event prerequisites and persistent outcomes

[Issue #37](https://github.com/Afnanksalal/hell-let-loose/issues/37) · P1 · G1

- [x] Load an authored event with participants, prerequisites and outcome effects.
- [x] Prevent incompatible event branches from creating contradictory state.
- [x] Handle an unavailable participant or interrupted objective explicitly.
- [x] Show a story flag affecting later phase eligibility.

Depends on: [#22](https://github.com/Afnanksalal/hell-let-loose/issues/22), [#21](https://github.com/Afnanksalal/hell-let-loose/issues/21).

### Build the first branching day-to-night episode

[Issue #36](https://github.com/Afnanksalal/hell-let-loose/issues/36) · P1 · G2

- [x] Select and implement one episode rather than treating all story studies as committed content.
- [x] Support a meaningful daytime branch, nighttime resolution and next-day consequence.
- [x] Document party-choice handling and a failure path.
- [x] Run a complete session and attach the observed narrative and pacing problems. The headless playthrough of every branch and its findings are in the [story engine](../../docs/architecture/story-engine.md#observed-in-the-headless-playthrough); a session in the live scene waits for the scene wiring (D069).

Depends on: [#5](https://github.com/Afnanksalal/hell-let-loose/issues/5), [#37](https://github.com/Afnanksalal/hell-let-loose/issues/37), [#29](https://github.com/Afnanksalal/hell-let-loose/issues/29), [#26](https://github.com/Afnanksalal/hell-let-loose/issues/26).

### Integrate narration, subtitles and story callbacks

[Issue #39](https://github.com/Afnanksalal/hell-let-loose/issues/39) · P1 · G2

- [x] Place narration at selected discoveries and consequences rather than every action.
- [x] Provide readable subtitles and volume/mute controls. The pipeline carries them in every cue; the settings screen and story bubble use them once wired (D069).
- [x] Demonstrate a callback that uses a real prior session choice.
- [x] Record voice, text and audio rights; identify localization requirements. See D067 and the rights section of the story engine page.

Depends on: [#36](https://github.com/Afnanksalal/hell-let-loose/issues/36).

### Add the story journal and clue persistence

[Issue #38](https://github.com/Afnanksalal/hell-let-loose/issues/38) · P2 · G2

- [x] Show current objectives and discovered clues without exposing undiscovered branches.
- [x] Restore journal state after save/load and reconnect. Save and load are tested; a reconnecting character reads the same journal through `view` (D069 for the network wiring).
- [x] Define what is shared with the party and what is character-specific.
- [x] Test an episode with a player who missed its initial clue.

Depends on: [#37](https://github.com/Afnanksalal/hell-let-loose/issues/37), [#43](https://github.com/Afnanksalal/hell-let-loose/issues/43).
