# Keepsakes, mentors, trust and story tokens

Decisions D160 to D164. All numbers are drafts in `game/data/social/*.json`; code is in `game/runtime/progression/social/`.

## Shape

`HllSocialState` is the `social` campaign section. It owns `HllKeepsakes`, `HllTrust`, `HllMentors`, `HllStoryTokens` and the memory of shown lines (`HllSocialLines`). `HllSocialHost` is the only door for clients.

- A client may ask to use a keepsake, spend story tokens or ask a mentor. Requests have five fields, are checked for shape, sender, party membership, phase and rate, and are answered once per request id (the `HllRequestBook` is keyed by player id).
- Events (a won fight, a friendship, a secret, a trust cause) come only from what the host observes: `observe` and `apply_trust`.
- Every refusal changes nothing and carries a funny line. Every action counts once per event id.

## Keepsakes

A memory in `HllMemoryBook` makes one keepsake for good (`made`). Its kind is the memory's anchor, else the first kind that lists the memory's kind. Uses: `restore_memory` (its own memory, through the book's own recovery rules), `unlock_callback` (a scene the kind and memory kind fit, once per generation, unlock id `callback_<scene>`), `boost_bond` (trust between two characters, one of them the sender).

Limits: charges per kind, a cooldown per kind, three uses a day household-wide, 24 held. Heirlooms: see D160.

## Trust

Types come from the two roles. Causes list their relationship types, their size and a daily cap per relationship. `explain` gives the tier, why each gate is open or closed and the latest reasons, newest first. Gate unlock ids are `gate_<gate>`; the first opening of a gate earns a token.

## Mentors

`adopt(actor, from_generation, bond, ...)` is called at a generation change for the characters who became adults (`HllSocialState.next_generation` does it and takes each bond from the best trust that character had). `end_season` fades mentors. Lessons set the quality `lesson_<id>_<pupil>` to the level.

## Story tokens

Earn rules, spends and their stated uses are in `tokens.json`. `force_storylet` and `reroll` leave a directive for the story selector (`peek_directive`, `take_directive`); an untaken directive lapses the next day. A forced storylet must pass `HllSocialLinks.can_force`.

## Hooks for the integrator

- Save: add the `social` section (`HllSocialState.to_dict`, `empty_dict`, `problem_with`, `from_dict`) and bump `CURRENT_VERSION` with a migration that adds `empty_dict()`.
- Host day loop: call `observe` for each host-observed event, `end_day` once a day after the memory tables' own end of day, and `end_season` when a season ends.
- Generation change: call `next_generation(book, adults, new_generation, state)` before the memory book is reset.
- Story selector: read `tokens.peek_directive()`, act on it, then `take_directive()`.
- Unlocks: set `HllSocialLinks.grant_unlock` and `unlocked_check` to `HllUnlocks.grant` and `is_unlocked`, and `storylet_ok` to the selector's eligibility check.
- Locale: `HllContent.check` and `base_catalogue_json` include `HllSocialData.catalogue()`.
