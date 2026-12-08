# Art and audio production

Replaces every code-drawn SVG and synthesized track with premium generated art and audio. Owner direction (2026-12-09):

- Art is **bold cartoon** (FNF / Newgrounds energy, Spider-Verse graphic punch). Not pixel art, not clip-art SVG, not corporate flat, not over-rendered.
- **Pixel art is for effects only** (hits, sparks, smoke, splats, UI bursts).
- Motion feels like Spider-Verse: **stepped animation on twos (12 fps)**, held poses, smear frames, snappy anticipation.
- **Every part is separate and animatable.** Proper skeletal rigs plus drawn swap frames for faces, mouths, hands and big moves.
- Music: Lyria clips built into loops. No generic background beats. Voices: narrator and grown-ups speak, babies babble.
- Premium feel. No stubs, no placeholders left in shipped scenes.

## Generation pipeline

Code lives in `tools/genai/` (ignored by Godot).

| File | Job |
| --- | --- |
| `genai.py` | Vertex AI / Cloud TTS client. **Every paid call reserves its cost in the shared ledger first** (`D:\hll-genai\spend-ledger.jsonl`, file-locked). |
| `style.py` | The art bible as prompt blocks: `STYLE`, `KEY_BG`, `PART_RULES`, `FX_STYLE`. Every prompt starts from them. |
| `cutout.py` | Chroma-key cut-out (`cut`), pixel snap for effects (`pixelize`). |

Models (all on project `project-f262e754-ce96-4f0c-b24`, billed to credits):

| Use | Model | Price used by the ledger |
| --- | --- | --- |
| Character masters, hero parts, bosses, backgrounds | `gemini-3-pro-image` (global) | $0.14 |
| Bulk parts, icons, variants, effects | `gemini-2.5-flash-image` | $0.04 |
| Music | `lyria-002` (30 s instrumental, 48 kHz WAV) | $0.06 |
| Voice | Cloud TTS Chirp 3 HD voices | $30 / 1M chars |

### Spend rules

- Global cap **$450** (`HLL_GENAI_CAP_USD`). Each worker sets `HLL_WORKER=<id>` and keeps to its share below. Check with `python tools/genai/genai.py`.
- On `BudgetExceeded`, stop generating, commit what exists, report.
- Never enable billing on another project, never change billing, never call a model not listed here without recording it in this file.
- Iterate cheaply: draft with flash, finalize with pro. Do not regenerate an accepted asset.

| Worker | Share |
| --- | --- |
| A1 babies | $95 |
| A2 grown-ups and animals | $50 |
| A3 bosses and minions | $95 |
| A4 environments | $55 |
| A5 UI and item icons | $40 |
| FX pixel effects | $20 |
| M music | $30 |
| V voice and SFX | $15 |
| Reserve (integration fixes) | $50 |

### Prompting lessons from the pilot

- The model draws whole heads when asked for a sheet of mouths. **One part per call.**
- Ask for parts with the character master as a reference image, every call.
- Pro returns a truly flat `#00FF00`; flash returns a duller green. `cut` keys on the measured border colour, so both work, and flood-fill from the border keeps green inside the character (hoods, slime) as long as an outline separates it.
- Blank-face heads work: eyes, brows and mouth are drawn as their own parts.

## Asset contract (shared by all art workers and the rig engine)

Every rigged character lives in `assets/characters/<char_id>/`:

```text
assets/characters/<char_id>/
  source/master.png          # the approved full-body reference (kept, not shipped in scenes)
  parts/<part>.png           # trimmed RGBA, one part per file
  swaps/<slot>/<frame>.png   # drawn alternatives for a slot (mouth, eyes, brows, hand_l, smear_arm_r, ...)
  rig.json                   # skeleton, part placement, swaps, animations
  preview.png                # rig assembled in rest pose by tools/genai/rig_preview.py
```

`rig.json` (version 1):

```json
{
  "version": 1,
  "id": "baby_dino",
  "scale": 0.5,
  "bones": [
    {"name": "root", "parent": "", "pos": [0, 0]},
    {"name": "hips", "parent": "root", "pos": [0, -120]},
    {"name": "torso", "parent": "hips", "pos": [0, -60]},
    {"name": "head", "parent": "torso", "pos": [0, -150]}
  ],
  "parts": [
    {"id": "torso", "bone": "torso", "file": "parts/torso.png", "pivot": [210, 330], "z": 0}
  ],
  "swaps": {"mouth": {"bone": "head", "pivot": [60, 40], "z": 6, "default": "grin",
             "frames": {"grin": "swaps/mouth/grin.png"}}},
  "anims": {
    "idle": {"fps": 12, "loop": true, "length": 24,
              "keys": {"torso": [[0, 0, [0, 0], 1.0], [12, 2, [0, -4], 1.0]]},
              "swaps": {"mouth": [[0, "grin"]]}}
  }
}
```

- Coordinates are pixels in the part's own PNG. `pivot` is the joint point in that PNG. Bone `pos` is relative to the parent bone, y down.
- A key is `[frame, rotation_degrees, [dx, dy], scale]`. Keys **hold** until the next key (stepped). No tweening between keys unless an anim sets `"ease": true`.
- Required bones for humanoids: `root, hips, torso, head, arm_upper_l, arm_lower_l, hand_l, arm_upper_r, arm_lower_r, hand_r, leg_upper_l, leg_lower_l, foot_l, leg_upper_r, leg_lower_r, foot_r`. Short-limbed babies may merge `*_upper`/`*_lower` into one `arm_l` etc. Non-humanoids (bosses, dog) declare their own bones.
- Required swap slots for speaking characters: `eyes`, `brows`, `mouth`. Mouth needs at least `closed, open, o, wide, smile, frown` (lip-sync and expressions).
- Required anims: overworld `idle, walk, interact, sneak, alert` and battle `battle_idle, attack, hurt, ko, victory`, plus at least one `special` with a smear swap. Bosses add `phase_2`, `phase_3`, `telegraph`.
- PNG rules: each file under **1 MiB** (quantize with Pillow if needed, keep alpha), no part wider than 1024 px, sRGB, premultiplied edges handled by `fix_alpha_border`.

Customization (identity engine) parts become per-age swap sets: `assets/characters/baby_parts/<age>/<slot>/<part_id>.png` aligned to the shared base rig of that age, so any outfit, hat or hair fits any baby of that age.

## Rig engine (worker R)

`HllRig` (new, `game/runtime/rig/`): loads `rig.json`, builds a `Skeleton2D`-free node tree (`Node2D` per bone, `Sprite2D` per part and swap slot), plays stepped animations at the anim fps, swaps frames, supports mixing a face anim over a body anim, lip-sync from a viseme list, flip, tint per part (identity colours), hit flash, and an `on_event` signal for keyed events (`hit`, `step`, `fx:<id>`). It replaces `HllCharacterView`'s two-group pose system; existing `HllPose` data is migrated or removed. Validator rejects a bad `rig.json` at load (missing bones, pivots outside the PNG, unknown swap frames) and the smoke test fails if any shipped character's rig is invalid.

## Effects (worker FX)

Pixel sprite sheets in `assets/fx/<id>/sheet.png` + `fx.json` (`frame_size`, `frames`, `fps`, `anchor`, `blend`), played by `HllFx`. Drawn on a 4 px grid with a limited palette (`cutout.pixelize`). Set: hit light/heavy/crit, note perfect/good/miss bursts, dust puff, sweat drops, stars KO, heal sparkle, status icons pops, diaper splat, toot cloud, ghost poof, boss telegraph flash, confetti, sneak exclamation, footsteps puff, level-up burst, at least 30.

## Audio (workers M and V)

- Music: per screen and per boss. Day theme per age stage, night ambience, each of the 8 bosses, minion battle x3, menu, workshop/shop, ending, epilogue, generation handoff. Build each track from 2-4 Lyria clips of the same prompt and BPM; trim to bar boundaries, crossfade, export **OGG Vorbis q6** with a loop point. Rhythm battles need a **beatmap per battle track** generated from the actual audio (onset/beat detection), validated by the existing beatmap loader. Record BPM and loop points in `assets/audio/music/tracks.json`.
- Voice: narrator (one distinctive Chirp 3 HD voice), mum, dad, neighbor, mentors, elders. Voice the fixed lines (narration beats, episode lines, endings, tutorial). Combinatorial generated lines get short voiced **barks** plus babble. Babies babble: generated per baby from TTS gibberish syllables, pitch-shifted with ffmpeg, a set per emotion. Lip-sync viseme timing per voiced line in `assets/audio/voice/<line>.json`.
- SFX: no Google SFX model. Upgrade `assets/audio/source/synth.py` sounds where they are weak, and derive foley-like layers from Lyria percussion stems where useful. All OGG.

## Process rules for every worker

- Branch `art/<worker>` from `art/main`, own worktree `D:\hll-worktrees\art-<worker>`. Touch only your owned folders plus the data files named in your brief.
- Record every asset in `assets/provenance.md` (creator: "Hell Let Loose project (AI-assisted, Google <model>)").
- Commit and push after each finished batch. A crash must lose at most one batch.
- Godot tests: run per folder under a hard timeout on your own process tree, never kill other Godot processes. Do not weaken tests.
- Look at what you generate. Reject off-model, off-style, cropped, text-bearing or badly keyed images and regenerate (within your share).
