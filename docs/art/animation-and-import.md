# Animation and asset import conventions

How character art is produced, named, imported and animated so that any part combination moves correctly. Decisions: [D206](../../decisions/register.md) to [D209](../../decisions/register.md) (rigs), [D075](../../decisions/register.md) to [D079](../../decisions/register.md) (the legacy art). The binding art brief is [art production](../../planning/art-production.md). The engine side is in the [identity engine](../architecture/identity.md).

## Production method

Characters are **rigged raster cut-outs**. Every part (torso, head, each limb segment, hands, feet) is its own trimmed RGBA PNG hung on a bone. Faces, mouths, hands and big moves are **drawn swap frames**. Motion is **stepped on twos** (12 fps) with held poses, anticipation and smear frames, as the style guide asks. `HllRig` (`game/runtime/rig/`) loads a character's `rig.json`, builds the nodes and plays its animations.

A character folder:

```text
assets/characters/<char_id>/
  source/master.png          # the approved full-body reference (not drawn in scenes)
  parts/<part>.png           # one part per file
  swaps/<slot>/<frame>.png   # drawn alternatives for a slot (mouth, eyes, brows, hand_l, smear_arm_r, ...)
  rig.json                   # skeleton, part placement, swaps, animations
  preview.png                # rest pose assembled by tools/genai/rig_preview.py
```

Customizable babies share one base rig per age stage, `assets/characters/base_<age>/` (`baby`, `toddler`, `kid`, `teen`, `adult`). Wardrobe parts are swap frames of that rig: `assets/characters/baby_parts/<age>/<rig_slot>/<part_id>.png`, drawn aligned to the base rig's slot pivot, so any outfit, hat or hair of an age fits every baby of that age. The frame id is the identity part id (`outfit_onesie`, `hat_beanie`).

## rig.json version 1

The schema is in the art brief. The validator (`HllRigData`) refuses a rig at load with one sentence per problem, naming the file. It checks:

- version 1, lower snake case ids, one root bone, parents declared before children, no duplicate names;
- the required bones for the `kind`: `humanoid` (16 bones), `baby` (root, hips, torso, head, hands, feet, and `arm_l` or `arm_upper_l` plus `arm_lower_l`, likewise for the other limbs), `creature` and `boss` declare their own;
- every part and swap frame: a PNG inside the rig folder, under 1 MiB, at most 1024 px wide, with its `pivot` inside the image, on a bone that exists, `z` from -100 to 100, `tint` one of `none`, `skin`, `clothing`, `hair`;
- swap slots: a `default` that is one of their frames; a `mouth` slot has `closed, open, o, wide, smile, frown` for lip-sync;
- anims: `fps` 1 to 60, `length` 1 to 1200 frames, keys `[frame, rotation_degrees, [dx, dy], scale]` (scale a number or `[sx, sy]`) rising inside the length and naming real bones, swaps naming real slots and frames, events `[frame, name]` with `hit`, `step`, `interact`, `fx:<id>` or `sfx:<id>`, and an `idle` (or, for a fighter, `battle_idle`) anim. A swap frame image of 8 px or less is an empty marker and its pivot is not checked. Kinds: `humanoid`, `baby`, `creature`, `quadruped`, `boss`.

Contract gaps (a missing required anim, face slot or `special*` anim with a `smear*` swap) are listed as `gaps`. A rig that sets `"strict": true` fails on them too; set it when the character is complete.

### Transform convention

The engine and `tools/genai/rig_preview.py` use the same rule, and `tests/rig/test_rig_preview_agrees.gd` compares their bone matrices and draw order on the fixture rig.

| Rule | Value |
| --- | --- |
| Units | Pixels of the part PNGs, y down. The rig `scale` scales the whole character on screen. |
| Bone | Local transform = `translate(pos + key offset) * rotate(key degrees) * scale(key scale)`. World = `parent world * local`. |
| Rotation | Positive degrees turn clockwise on screen. |
| Part | Drawn with its `pivot` pixel on its bone's origin. |
| Draw order | `z`, then declaration order: parts in file order, then swap slots in file order. |
| Keys | Hold until the next key. Before its first key a bone holds the first key. A bone with no keys rests at `pos`. |
| Ease | `"ease": true` inbetweens with smoothstep, still one pose per anim frame. A loop eases from its last key to its first. |
| Scale keys | Squash and stretch: `[1.1, 0.9]` squashes, `[0.9, 1.1]` stretches. |

After changing either side, run `python tools/genai/make_rig_fixture.py` to rebuild the fixture and its expectations, then the rig tests.

## Playback

`HllRig` plays one body anim and one face anim at a time, each on its own clock.

- `play(anim)` starts from frame 0; playing the current anim again does nothing unless `restart`. A one-shot holds its last frame and emits `anim_finished` once.
- `on_event(event, anim)` fires once per pass of the frame that keys it. A long step fires every frame it skips (a loop at most four passes).
- Swap slots show, highest first: lip-sync (mouth), the face anim, the body anim, the slot's base frame (`set_swap`), the rig default.
- A face anim's bone keys add to the body pose (rotation and offset add, scale multiplies), so a nod plays over a walk.
- `lip_sync([[t_seconds, mouth_frame], ...])` drives the mouth from a viseme list (the voice worker writes them to `assets/audio/voice/<line>.json`) and releases it 0.1 s after the last viseme.
- `set_flip`, `set_tint(part, colour)`, `set_role_tint(role, colour)` (identity colours, `self_modulate` so drawn shading stays), `flash(seconds, colour)` (hit flash shader on the rig, every part uses the parent material).
- `bone_node(bone)` gives a node to attach props or effects to.

## Identity on the rig

`HllCharacterView` and `HllBabySprite` draw with the age's base rig when it ships and with the legacy art when it does not (D207, D208):

- a rig slot belongs to the identity slot its name starts with (`outfit_torso` is the outfit; `eyes` and `smear_arm_r` are rig-only);
- the look's part id picks the frame; an empty optional slot shows the slot's `none` frame (or hides it); a part with no drawing for the age yet shows the slot's default frame;
- the face part plays the face anim of the same id (`face_happy`), so expressions are drawn eyes, brows and mouth frames;
- poses map to anims: `idle`, `move` to `walk`, `interact`, `attack`;
- the rig root (the feet) stands 108 px below the centre of the old 256 px canvas (`HllRigLibrary.CANVAS_FEET_Y`), where the old baby art has its feet, so the rig drops into every place that drew the old art.

## Rigs in the live game

Decisions: [D308](../../decisions/register.md) to [D314](../../decisions/register.md).

| Where | Class | What it does |
| --- | --- | --- |
| Any non-baby character | `HllRigActor` | Feet at the origin, fitted to a height, plays the first anim it has, lip-syncs. |
| Who is who | `HllCast` | Mom by day and dad at night, visitors, elders by personality trait, mentors, the dog. |
| Minions | `HllMinionRig` | Five part ids pick frames of the shared minion rig and `body_anchors` place its bones. |
| Voice to mouth | `HllLipSync` | Hands `Voice.line_started` visemes to the rig of the speaker. |
| Dialogue faces | `HllPortraits` | PNG portraits by character and mood, babies by age stage. |
| Battle | `HllBattleStage` | Boss and minion rigs, party babies on the base rig of their age, mentor guests. |

The battle enemy plays `battle_idle` (`battle_idle_p2` and `_p3` by phase), `telegraph` while a surge is announced, `weak_open` while the weak point is open, `phase_2` and `phase_3` once on entering a phase, `attack_<move id>` (else `attack`), `hurt`, `ko` and `victory`.

## Legacy art (until every age has a rig)

The SVG layers under `assets/characters/<art_id>.svg` and the two-group poses (`game/data/identity/poses/<id>.tres`, `HllPose`) still draw any character without a rig. Their rules are unchanged: a 256 by 256 canvas with the origin at the centre, white tintable fills with a light grey shadow, the ink outline `#1d1330`, and pose limits checked at load (head within 24 px of the torso, rotation within 20 degrees, scale 0.6 to 1.5). Do not add new SVG character art; new characters are rigs. `HllPose` is removed when every age ships a base rig.

## PNG rules and import

| Rule | Value |
| --- | --- |
| Format | PNG, RGBA, sRGB, trimmed to the art with a few pixels of clear border |
| Size | Each file under **1 MiB** (quantize with Pillow if needed, keep alpha); no part wider than 1024 px |
| Names | Lower snake case, `^[a-z][a-z0-9_]{0,63}$` for part, slot, frame and anim ids |
| Edges | `fix_alpha_border` on (the Godot default for PNG), so scaled edges do not show a dark fringe |
| Import | Godot defaults for 2D PNG (lossless, no mipmaps), checked into each `.png.import`. Change a setting for all character art in one commit, never for one asset. |

`tests/rig/test_rig_perf_and_assets.gd` fails when any PNG under `assets/` is 1 MiB or larger. The validator refuses a rig file of that size too, and the smoke test refuses a shipped rig that does not validate.

## Git LFS

**Decision: LFS is not used now.** Every PNG under `assets/` is under 1 MiB and a test keeps it that way.

LFS is required, from the first commit that adds one, for:

- any file over 1 MiB;
- raster sheets and atlases over 1 MiB, layered sources (`.psd`, `.kra`, `.aseprite`), rigged animation projects (`.spine`, `.blend`) and uncompressed audio sources.

The same pull request that adds the first LFS file must also:

1. Add the pattern to `.gitattributes` and run `git lfs track` locally.
2. Set `lfs: true` on the checkout steps of the workflows that need the files.
3. Record the clone path in [CONTRIBUTING](../../CONTRIBUTING.md): `git lfs install` once, then a normal clone.
4. Verify it on a fresh clone in a scratch folder (the file is a real file, not a pointer, and the headless import passes) and note the result in the pull request.
5. Check the hosting plan's LFS storage and bandwidth against the file sizes.

The audio files already in `assets/audio/` (about 33 MiB of WAV) predate this rule and stay as they are. Moving them is a separate decision that needs the same verification.

## Tests

`tests/rig/` uses the fixture rig `tests/fixtures/rig/chars/base_baby` (made by `tools/genai/make_rig_fixture.py` from the approved pilot head and flat shapes, no paid calls). It covers each class of bad rig, held and eased keys, loops and one-shots, events once per pass, swaps, the face layer, lip-sync, flip, tint, hit flash, preview agreement, the identity view and baby sprite on the rig, the shipped-rig check, the PNG size rule and the frame budget for 100 rigs.
