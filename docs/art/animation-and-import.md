# Animation and asset import conventions

How character art is produced, named, imported and animated so that any part combination moves correctly. Decisions: [D075](../../decisions/register.md) to [D079](../../decisions/register.md). Issue #34. The engine side is in the [identity engine](../architecture/identity.md).

## Production method

Characters are **rigged cut-outs**: each part is static layered art, and an animation is data that moves two groups, the torso and the head. Frame-by-frame was the other option. It needs a drawn frame for every part combination and every pose, so the wardrobe would grow as the product of its parts. With groups, a new part needs one file and works in every pose.

The representative test is `tests/identity/test_poses_and_view.gd`. It builds seeded random allowed characters, samples idle, move, interact and attack across each pose and checks that no layer leaves the canvas and the head never leaves the torso by more than the limit. It also checks that the attack is larger than the idle and the move, so the poses are readable beside each other.

Expressions are parts (the `face` slot), not frames. An expression change swaps one layer.

## Poses as data

A pose is `game/data/identity/poses/<id>.tres` (`HllPose`). Keys run from time 0 to time 1; each key sets offset, rotation and scale for the `torso` and `head` groups, relative to rest.

| Pose | Loop | Duration | Shape |
| --- | --- | --- | --- |
| `idle` | yes | 2.0 s | A 3 px rise and fall, a slight head tilt |
| `move` | yes | 0.6 s | Two hops with a head counter-tilt |
| `interact` | no | 0.8 s | Lean toward the object, head leads |
| `attack` | no | 0.5 s | Wind up back, lunge forward and return |

Limits (checked at load): head offset from the torso at most 24 px, rotation at most 20 degrees, scale 0.6 to 1.5, 2 to 16 keys, duration 0.2 to 4 s, a loop ends where it starts. Rotation turns around the centre of the layer's art, so art that must hinge elsewhere is drawn with that point at its centre.

Adding a pose: create the `.tres` with a stable id, add its `pose.<id>.name` to `game/data/locale/en.json` (regenerate with `HllContent.base_catalogue_json`), and add its id to `HllPose.REQUIRED` only if every character must have it.

## Files and naming

| Rule | Value |
| --- | --- |
| Location | `assets/characters/<art_id>.svg` |
| Art id | Lower snake case, at most 64 characters, equal to the file stem, `^[a-z][a-z0-9_]{0,63}$` |
| Canvas | 256 by 256 units, origin at the centre, every layer of a character drawn in that frame |
| Prefix | `baby_` for body, head and clothing, `face` art as `baby_face_<name>`, `hair_`, `hat_` for accessories |
| Tintable art | White fill with a light grey shadow so `modulate` keeps the shading |
| Outline | Ink colour `#1d1330`, 6 unit stroke on the outer shape, 4 on inner details |
| Part data | `game/data/identity/parts/<part_id>.tres`, id equal to the file name, slot as a prefix (`body_`, `face_`, `outfit_`, `hair_`, `hat_`) |

A part names its art by id only. Replacing an SVG with new art of the same id changes no data. Replacing it with different art means a new art id in the part file.

## Sources, exports and import

The SVG is both the editable source and the shipped file. It is text, small and diffable, so no separate export step exists. If production moves to a raster or a rigged tool, keep the editable file under `assets/characters/source/<art_id>.<ext>` and export a PNG next to the other art; the part data then names the exported id and nothing else changes.

Import settings (the Godot defaults for an SVG, checked into each `.svg.import`):

- Importer `texture`, lossless compression, no mipmaps, `fix_alpha_border` on.
- The game rasterises SVGs at the size it draws them (`HllHouseArt.texture`, at twice the on-screen size) so characters stay sharp at any scale. The imported texture is the fallback when the raw file is not shipped.
- Do not change an import setting for one asset. A setting that all character art needs is changed for all of it in one commit.

Missing art does not stop the game: `HllCharacterView` draws a plain placeholder block for an art id with no file, and the catalogue check fails the smoke test so the gap cannot ship.

## Git LFS

**Decision: LFS is not used now.** Character art is SVG text, and no binary larger than 1 MiB has been added for identity.

LFS is required, from the first commit that adds one, for:

- any file over 1 MiB;
- raster sheets and atlases (`.png` over 1 MiB, `.psd`, `.kra`, `.aseprite`), rigged animation projects (`.spine`, `.blend`) and uncompressed audio sources.

The same pull request that adds the first LFS file must also:

1. Add the pattern to `.gitattributes` and run `git lfs track` locally.
2. Set `lfs: true` on the checkout steps of the workflows that need the files.
3. Record the clone path in [CONTRIBUTING](../../CONTRIBUTING.md): `git lfs install` once, then a normal clone.
4. Verify it on a fresh clone in a scratch folder (the file is a real file, not a pointer, and the headless import passes) and note the result in the pull request.
5. Check the hosting plan's LFS storage and bandwidth against the file sizes.

The audio files already in `assets/audio/` (about 33 MiB of WAV) predate this rule and stay as they are. Moving them is a separate decision that needs the same verification.
