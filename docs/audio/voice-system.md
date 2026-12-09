# Voice and sound effects

How spoken lines, barks, babble and sound effects reach the player. The cast is described in [voice-cast.md](voice-cast.md).

## Build

| Step | Command (repository root) | Cost |
| --- | --- | --- |
| Script: collect every line the game can show | `python assets/audio/source/voice_build.py script` | none |
| Price what is missing | `python assets/audio/source/voice_build.py cost` | none |
| Record missing takes (cached) | `python assets/audio/source/voice_build.py synth` with `HLL_WORKER` and `HLL_WORKER_CAP_USD` set | TTS, through `tools/genai/genai.py` |
| Clean, FX, -16 LUFS, OGG, visemes | `python assets/audio/source/voice_build.py process` | none |
| Manifest | `python assets/audio/source/voice_build.py manifest` | none |
| Sound effects | `python assets/audio/source/sfx_build.py` | none |
| Check loudness and decoding | `python assets/audio/source/audio_check.py voice` and `... sfx` | none |

After a build, run a headless import so Godot writes the `.import` files.

### What is voiced

Line ids are the localization keys in `game/data/locale/en.json`, with `@<cast id>` added when two cast members record the same line.

| Content | Key pattern | Speaker |
| --- | --- | --- |
| Storylets, narration cues, epilogue beats, clues | `storylet.*.text`, `narration.*.text`, `epilogue_beat.*.text`, `clue.*.text` | narrator |
| Ending titles and cores | `ending.*.title`, `ending.*.core_a/b/c` | narrator |
| Boss intros and phase lines, enemy flavour | `boss.*.flavor`, `boss.*.phase_N_line`, `enemy.*.flavor` | narrator |
| Boss barks and move quips | `boss.*.bark_*`, `boss.*.phase_N_move_M_flavor` | that boss |
| Effect narration | `effect_grammar.narration.*` | narrator |
| Line-pack fragments (open, core, close) | `linepack.narrator.*`, `linepack.parents.*@mum/@dad`, `linepack.neighbours.*@neighbour_a/b`, `linepack.bosses.*` | as named |
| Mentor quotes | `social.mentor.*.quote` | that mentor |
| Elder openers and closers | `elder.voice.*.opener_N/closer_N@elder_gran/@elder_gramps` | elders |
| Household "caught you" lines | `household.seen_N@mum/@dad` (`HllHousehold.SEEN_LINES`) | parents |

A line with no placeholder is one take. A line with placeholders (`{name}`, `{item}`, `%s`) is split into sentences and only the sentences without a placeholder are recorded; the filled-in sentences stay subtitle-only. Labels, menus and rule texts are not voiced. The game has no tutorial text yet, so there is no tutorial voice-over (see the gaps in the V report).

## Runtime: `HllVoice` (autoload `Voice`)

`game/runtime/audio/hll_voice.gd` loads `assets/audio/voice/manifest.json` and plays one clip at a time on its own `Voice` bus.

Lines are matched by text, not by id: `HllVoice.normalize` (lower case, letters, digits and spaces) is the same rule as `voice_build.norm`, and recorded segments are found inside the shown text, longest first, on word boundaries. So a narration cue sent over the network, a storylet the variety engine re-rendered, or an open + core + close fragment chain all find their recordings without new plumbing. If recordings cover at least half of the line, they play in reading order. Otherwise one bark plays (grown-ups, bosses), babble plays (babies) or `dog_bark` plays (dog).

| Call | Use |
| --- | --- |
| `speak_text(text, speaker, tone, prefer, interrupt)` | Say any shown text. `speaker` is a pack id (`narrator`, `parents`, `neighbours`, `bosses`, `babies`, `dog`), a cast id or `boss_<id>`. `tone` (HllLinePack tone) picks the bark situation or babble emotion. `prefer` picks `mum` or `dad`. |
| `speak_plan(parts)` | Several parts in order, each `{text, speaker, tone?, prefer?}`. At most one stand-in bark, and only when nothing in the plan is recorded. |
| `speak_line(line_id)` | Play a manifest line by id. |
| `bark(speaker, situation)` | `reaction`, `greeting`, `alarm` or `laugh`, round-robin takes. |
| `babble(baby, emotion)` | `baby_a` to `baby_d`; `happy`, `sneaky`, `scared`, `battle_cry`, `hurt`, `victory`, `giggle`, `cry`. |
| `stop()`, `is_speaking()` | Cut off and query. |
| `HllVoice.get_voice()` | The autoload, or null without a tree. |
| `HllVoice.clips_for_text(text, speaker, prefer)` | The match alone, for tests and tools. |

`active` is false in a headless run, so simulations and CI batch campaigns never queue audio; tests that check playback set it true.

### Wired today

| Where | What plays |
| --- | --- |
| `HllGame._show_offer` (story bubble) | `HllStoryText.compose` returns `voice`: storylet text, the narrator's echo, and the aside with its speaker and tone. Choosing stops the voice. Skipped when `instant`. |
| `HllEpilogueCard` | The ending title and every epilogue line, read by the narrator; Continue stops it. |
| `HllBossBattle.say` | Every boss bark, in that boss's voice. |
| `HllHousehold._on_caught` | The parent's "I SAW that!" line plus a scared babble from the caught baby. |
| Pause menu | A **Voices** slider (`HllSettings.voice_volume`, saved as `audio/voice`); 0 mutes voices, subtitles always show. Releasing the slider plays a narrator bark. |

### Ducking

While anything is queued or playing, `HllVoice` calls `Audio.duck_music(-10 dB, 0.2 s)`, and `Audio.unduck_music(0.5 s)` when the queue empties or `stop()` runs. The duck is an offset on the Music bus (`HllAudio.music_duck_db`), so it never overwrites the player's music volume.

### Lip-sync contract (for `HllRig`, worker R)

Every clip has `assets/audio/voice/<clip>.json`:

```json
{"fps": 24.0, "length": 1.569, "frames": [[0.0, "closed"], [0.042, "wide"], [0.083, "open"], [1.417, "closed"]]}
```

- `frames` is `[t_seconds, mouth_frame]`, sorted, starting at 0.0 and ending on `closed`. A frame holds until the next one (stepped, like the rig).
- `mouth_frame` is one of `closed`, `open`, `o`, `wide`, `smile`, `frown`: the required mouth swap slots in `planning/art-production.md`.
- Silence closes the mouth; loud peaks open it `wide`; voiced frames follow the vowels of the text in order (`a` open, `e` smile, `i`/`y` wide, `o`/`u` o, `m`/`b`/`p` closed). Babble for `cry`, `hurt` and `scared` uses `frown`.

Signals on the `Voice` autoload:

| Signal | When | Rig use |
| --- | --- | --- |
| `line_started(speaker: StringName, clip: String, visemes: Array)` | A clip starts. `visemes` is the `frames` list above. | `rig.lip_sync(visemes)` for the character whose cast id is `speaker`. |
| `mouth_changed(speaker: StringName, mouth: StringName)` | Live, as playback crosses each frame; `closed` at the end. | Alternative to playing the list yourself. |
| `line_finished(speaker, clip)` | A clip ended or was stopped. | Return to the face anim. |
| `queue_finished` | Nothing left to say. | |

`speaker` is a cast id (`narrator`, `mum`, `dad`, `neighbour_a`, `boss_bathtime_kraken`, `baby_c`, ...). `HllVoice.visemes_for(clip)` reads a list without playing it.

## Sound effects

`assets/audio/source/sfx_build.py` builds 49 effects (105 files) as OGG Vorbis q6 stereo. Each is layered: a transient (click, crack, slap), a body (thump, tone, buzz) and a tail (room, sparkle, drips). Frequent sounds ship as round-robin sets, `<id>_1.ogg` to `<id>_N.ogg`, counted in `assets/audio/sfx/sfx.json`. `HllAudio.play_sfx` never plays the same take twice in a row and still nudges the pitch on every play.

| Group | Ids (takes) |
| --- | --- |
| UI | `ui_click` (3), `ui_confirm`, `unlock` |
| Rhythm notes | `note_hit_perfect` (5, pentatonic), `note_hit_good` (5), `note_hit_ok` (3), `note_miss` (3) |
| Battle | `hit_light` (4), `hit_heavy` (3), `crit`, `heal`, `status_apply`, `victory_sting`, `defeat_sting` |
| Boss moves | `boss_telegraph`, `boss_surge`, `boss_phase`, `boss_weak_open`, `boss_defeat` |
| Fight types | `fight_<kind>_start` and `fight_<kind>_hit` (3) for `rhythm`, `chord`, `crawl`, `dodge`, `mash`, `needle`, `simon`, `throw` |
| House | `footstep_soft` (4), `vase_wobble` (2), `vase_crash`, `cookie_crunch` (3), `dog_bark` (3), `parent_alert`, `phase_whoosh` |
| Babies | `baby_giggle` (4), `baby_cry` (4), cut from the babble recordings |
| Gross-out | `diaper_splat` (3), `toot` (4) |
| Crafting | `craft_hammer` (3), `craft_success`, `craft_fail` |

The new ids (fight types, boss moves, crafting, diaper, toot, unlock) are available through `Audio.play_sfx(id)`; the systems that own those moments call them.
