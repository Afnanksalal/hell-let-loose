# Voice cast

Every voice is a Google Cloud Text-to-Speech Chirp 3 HD voice, picked for character and then shaped with ffmpeg in `assets/audio/source/voice_build.py`. The table in that file (`CAST`, `BABIES`) is the source of truth; this page explains the choices. Decisions D280 to D289 in `decisions/register.md` record the rules.

| Cast id | Voice | Rate | Processing | Character |
| --- | --- | --- | --- | --- |
| `narrator` | en-GB-Chirp3-HD-Sadaltager | 0.96 | none | Theatrical, warm and dry-sarcastic storyteller. Reads every storylet, narration cue, ending, epilogue, clue, boss intro and effect narration. |
| `mum` | en-US-Chirp3-HD-Sulafat | 1.02 | none | Warm, quick, over-tired, sees everything. Owns the laundry gag. |
| `dad` | en-US-Chirp3-HD-Umbriel | 0.98 | none | Easy-going, sleepy, coffee-powered. Owns the coffee gag. |
| `neighbour_a` | en-GB-Chirp3-HD-Gacrux | 1.00 | none | Mrs. Hedge: nosy, mature, gossipy. |
| `neighbour_b` | en-US-Chirp3-HD-Orus | 0.98 | none | Mr. Gnome: firm, prickly, a hedge-war veteran. |
| `elder_gran` | en-GB-Chirp3-HD-Vindemiatrix | 0.90 | none | Gentle, slow, sweet. |
| `elder_gramps` | en-GB-Chirp3-HD-Schedar | 0.88 | none | Even, low, kind. |
| `mentor_grumpy_grandpa` | en-GB-Chirp3-HD-Algenib | 0.90 | none | Gravelly. |
| `mentor_sneaky_aunt` | en-US-Chirp3-HD-Despina | 1.04 | none | Smooth and conspiratorial. |
| `mentor_dog_whisperer` | en-US-Chirp3-HD-Achird | 1.00 | none | Friendly. |
| `mentor_drill_nanny` | en-GB-Chirp3-HD-Kore | 1.06 | none | Firm and clipped. |
| `mentor_gossip_granny` | en-US-Chirp3-HD-Pulcherrima | 1.08 | none | Forward, a fast talker. |
| `boss_generic` | en-US-Chirp3-HD-Alnilam | 0.92 | pitch x0.8, echo | Any monster speaking in a story aside, and generated bosses. |
| `boss_bathtime_kraken` | en-US-Chirp3-HD-Charon | 0.95 | pitch x0.78, chorus, short echo | Gurgling and bubbly. |
| `boss_lullaby_banshee` | en-GB-Chirp3-HD-Leda | 0.92 | pitch x1.12, vibrato, long echo | Wavering and haunted. |
| `boss_dust_bunny_queen` | en-GB-Chirp3-HD-Aoede | 1.00 | pitch x1.2, slap echo | Regal and squeaky. |
| `boss_mirror_baby` | en-US-Chirp3-HD-Puck | 1.05 | pitch x1.3, wide chorus, phaser | Doubled and glassy. |
| `boss_dentist_phantom` | en-GB-Chirp3-HD-Iapetus | 0.94 | pitch x0.9, high-pass, cave echo | Thin, cold, cavernous. |
| `boss_broccoli_lich` | en-GB-Chirp3-HD-Enceladus | 0.86 | pitch x0.74, low-pass, double echo | Breathy and ancient. |
| `boss_vacuum_wraith` | en-US-Chirp3-HD-Fenrir | 1.02 | pitch x0.85, flanger, fast tremolo | Whirring. |
| `boss_mismatched_sock_monster` | en-US-Chirp3-HD-Zubenelgenubi | 0.92 | pitch x0.7, low-pass | Lumpy and low. |

## Babies

Babies never speak words. Each baby voice reads nonsense syllables ("Ba ba! Dada goo!"), then `rubberband` raises the pitch with the formants shifted so it sounds small, not chipmunked. The three takes of each emotion differ in pitch (about 4 percent apart) and tempo (about 6 percent apart), so repeats do not sound copied.

| Baby voice | Source voice | Pitch | Tempo |
| --- | --- | --- | --- |
| `baby_a` | en-US-Chirp3-HD-Leda | x1.55 | x1.08 |
| `baby_b` | en-US-Chirp3-HD-Zephyr | x1.45 | x1.00 |
| `baby_c` | en-US-Chirp3-HD-Puck | x1.75 | x1.10 |
| `baby_d` | en-US-Chirp3-HD-Fenrir | x1.68 | x0.96 |

Emotions, with 3 takes each per baby: `happy`, `sneaky`, `scared`, `battle_cry`, `hurt`, `victory`, `giggle`, `cry`. `HllVoice.baby_voice_for(seed)` gives a baby a stable voice from any seed (look seed, seat, name hash).

## Barks

Every grown-up and boss has short barks in four situations: `reaction`, `greeting`, `alarm` and `laugh`, with 2 to 4 takes each. A bark plays when a line was built by the variety grammar and the recordings cover less than half of it; the subtitle carries the words. The dog has no voice: dog lines play the round-robin `dog_bark` sound effect.

## Loudness and format

Dialogue is trimmed of silence, coloured by the cast processing, measured (EBU R128) and set to -16 LUFS integrated with a static gain and a true-peak limiter at about -1.5 dBTP. A clip the limiter pulls down is measured again and pushed up, up to three passes. `python assets/audio/source/audio_check.py voice` checks every clip is within 3 LU of target (all 1205 measure between -17.6 and -15.7 LUFS). Files are OGG Vorbis q5, mono, 44.1 kHz.

## Cost

The whole cast, 1205 takes and about 41,000 characters, cost $1.24 of worker V's $15 share. Raw takes are cached outside the repository in `D:\hll-genai\voice-raw`, keyed by voice, rate and text, so rebuilding never pays twice.
