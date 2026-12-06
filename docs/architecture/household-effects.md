# Household effects

Daily activity becomes body states at sunset, and body states become temporary battle skills and household modifiers (decisions D130 to D139).

## Flow

1. The household counts activities during the day and sunset: household verbs through `record_verb`, other systems through `HllEffects.record`.
2. When the sunset starts, `HllEffects.settle(seed, day)` reads each baby's tally. Rules fire by threshold, seeded chance and counterplay, and pick a weighted outcome. A state arrives with a narrated line.
3. Held states lend battle skills (one move per state, by level tier, at most two) and change the baby's hp. Two held parts form a combo state with its own skill.
4. States change noise, a parent's worry, crying and need drain while held.
5. A played night spends one night of every state at dawn. Cures, household events and expiry end states.

## Content

All content is data under `game/data/effects`: `activities`, `rules`, `states`, `grammar`, and the lent `moves`, `statuses` and team `combos`. `HllEffectsValidator` runs in `HllContent.check`. Regenerate `game/data/locale/en.json` with `HllContent.base_catalogue_json` after a change.

## Wiring

The live game wires this as described in [battle-wiring.md](battle-wiring.md) (D201, D203, D204): `HllHomeFront` turns body states on for every household and restores the `effects` section, every battle engine uses the tables of `HllEffectsBattle`, and scenes count the activities no verb counts.
