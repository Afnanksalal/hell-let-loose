# Identity engine

How a character is described, drawn, saved, sent over the network and customized. The code is in `game/runtime/identity/`, the data in `game/data/identity/` and the screen in `game/scenes/customize/`. Decisions: [D070](../../decisions/register.md) to [D079](../../decisions/register.md). Issues #35, #32, #34 and #3.

A character is a set of stable part ids and three colour indices. Nothing else describes how it looks, so art can be replaced without touching a save, a message or a rule.

## Pieces

| Class | Role |
| --- | --- |
| `HllPart`, `HllPartLayer` | A part and the layers it draws (registry kind `part`) |
| `HllPose`, `HllPoseKey` | An animation as data (registry kind `pose`) |
| `HllLook` | The ids-only description of a character, its wire form and the old onesie and skin form |
| `HllLookColors` | Skin, clothing and hair palettes by index |
| `HllComposer` | Checks a look, builds a draw plan, repairs a look that cannot be drawn, answers the picker |
| `HllCharacterPlan` | The ordered layers to draw, with final positions and colours, no nodes |
| `HllCharacterView` | Draws a plan with sprites and moves the torso and head groups with a pose |
| `HllIdentityCatalog` | Declares the kinds for `HllContent` and validates the content |
| `HllLookGate` | The host's check of a look a player presents |
| `HllCustomize` scene | Preview, choices, reasons and focus |

## Parts

A part is a Resource with a stable `id` equal to its file name in `game/data/identity/parts/`. The registry finds it by `(part, id)` like every other kind ([foundation core](foundation-core.md)).

| Field | Meaning |
| --- | --- |
| `slot` | `body`, `face`, `outfit`, `hair` or `headwear`. One part per slot. `body`, `face` and `outfit` are required |
| `layers` | One to eight `HllPartLayer`: `art` (an art id), `z`, `attach`, `offset`, `scale`, `tint`, `group` |
| `tags` | Free words other parts can refer to |
| `blocks_tags` | Refuses any other equipped part that has one of these tags, from either side |
| `requires_tags` | Needs every listed tag on some other equipped part |
| `conflict_note`, `requires_note` | The sentence shown to the player when the rule refuses something |
| `anchors` | Bodies only: a position for each of `origin`, `head`, `face` and `crown` |
| `sort_order` | Order in the picker |

Layer rules:

- **Order**: layers are drawn from low `z` to high `z`. Equal values keep slot order, then layer order, so the picture never depends on file order. Shipped bands: body 10, outfit 20, head 30, shading 40, face 50, hair 60, headwear 70.
- **Attachment**: a layer sits at its `attach` anchor on the body, plus its `offset`. A wider body moves the anchors, so hair and hats follow the head without new art.
- **Colour**: `tint` is `none`, `skin`, `clothing` or `hair`. Tinted art is drawn in white with a grey shadow so the palette colour keeps the shading ([style guide](../art/style-guide.md)).
- **Group**: `torso` or `head`. A pose moves a group, so any part animates.
- **Art id**: the name of a layer of the legacy layered view (`assets/characters/<art>.png`). The id is the file name, never a path. The game draws parts from the base rigs, where the part id is the swap frame id (D316).

### Shipped parts

| Slot | Parts | Rules |
| --- | --- | --- |
| body | `body_baby` (tag `slim`), `body_chunky` (tag `wide`) | Chunky draws the body wider and moves the head anchors down |
| face | `face_happy`, `face_sneaky`, `face_scared`, `face_determined` | |
| outfit | `outfit_onesie`, `outfit_pajamas` | Pajamas block `wide` bodies |
| hair | `hair_tuft_1`, `hair_tuft_2`, `hair_tuft_3` | The third has the tag `hair_tall` |
| headwear | `hat_beanie`, `hat_bow`, `hat_dino` | Beanie blocks `hair_tall`, the bow needs `hair`, the dino hood blocks every `hair` |

Colours: four skin tones, eight clothing colours and five hair colours. Shapes and names are placeholders ([customization](../gameplay/customization.md) lists what the final wardrobe may hold).

### Content checks

`HllIdentityCatalog.validate` runs inside `HllContent.check`, so the `--smoke-test` fails on any of these:

- a part with a bad slot, no layers, a bad layer value, a bad tag, anchors on a non-body or a body missing an anchor;
- an art id with no file;
- a rule that names a tag no part has;
- a slot that is required and empty, a default part that is missing or in the wrong slot, a default look that is not allowed;
- a part that cannot be worn in any allowed character (a bounded search finds one or reports it);
- a pose outside its limits, a pose that does not start at time 0 and end at time 1, a loop that does not end where it starts, a required pose that is missing;
- the usual registry problems: duplicate ids (every claimant is dropped), wrong class, id not matching the file name, and localization keys (`part.<id>.name`, `pose.<id>.name`).

## Looks

```text
{"v": 1, "parts": {"body": "body_baby", "face": "face_happy", "outfit": "outfit_onesie"},
 "colors": {"skin": 0, "clothing": 0, "hair": 0}}
```

`HllLook.parse` checks untrusted data against `HllSchema`: version, at most 8 parts, slot names, id pattern and colour indices inside their palettes. `HllLook.restore` is the forgiving reader for saved data: it drops slots it does not know and wraps colours, so a file from another build still gives the player a character. `signature()` is a text that is equal for equal looks.

## Composing

`HllComposer` knows the registry and nothing about scenes.

| Call | Result |
| --- | --- |
| `check(look)` | Every reason the look is refused, each with a code (`UNKNOWN_SLOT`, `UNKNOWN_PART`, `WRONG_SLOT`, `MISSING_SLOT`, `BLOCKED`, `MISSING_REQUIREMENT`, `BAD_COLOR`), the slot, the part ids and a sentence for the player |
| `build(look)` | A plan for an allowed look, or no plan and the reasons |
| `build_safe(look)` | A plan for any look. Missing required parts become the default part (or the first part of the slot), missing optional parts are left off, parts that do not fit are taken off (an optional part first, never the body), bad colours become the first. Each repair is listed and written to the log once per message. With no content at all it draws nothing and does not crash |
| `options(look, slot)` | Every choice of a slot with `available`, `selected` and the reason it is not available. Optional slots start with a "none" choice |
| `check_equip(look, slot, id)` | What equipping one part would break |
| `random_look(rng)` | An allowed look from a seeded generator |
| `complete(seed_look)` | An allowed look that contains the given parts, or null |

`build_safe` never edits the look it was given. A repaired look is drawn, not saved: the player's file keeps what the player chose until the player saves again.

## Poses

A pose is a list of keys from time 0 to time 1 that move two groups, `torso` and `head`: offset in art pixels, rotation in degrees, scale. `idle`, `move`, `interact` and `attack` ship in `game/data/identity/poses/`. Limits keep every pose readable on every body: the head may leave the torso by at most 24 px, nothing rotates more than 20 degrees and scale stays between 0.6 and 1.5. A loop ends where it starts, a one-shot holds its last key. `HllCharacterView.advance(delta)` takes the time from the caller, so tests step it with fixed values.

When the age stage ships a base rig (`assets/characters/base_<age>/rig.json`), the view draws the look with `HllRig` instead: part ids pick swap frames, colour roles tint the rig, the face part plays its face anim and the poses play the rig anims `idle`, `walk`, `interact` and `attack`. The two-group poses above are the fallback for ages without a rig ([D207](../../decisions/register.md), [D208](../../decisions/register.md)). The rig format, its transform convention and the identity mapping are in [animation and import](../art/animation-and-import.md).

## Customization screen

`HllCustomize` (`game/scenes/customize/customize.tscn`) opens from the lobby with DRESS UP.

- The preview is an `HllCharacterView`. Pose buttons show idle, move, interact and attack.
- One row of choices per slot, then one row of swatches per colour role, then DONE, SURPRISE ME, RESET and BACK.
- A choice that does not fit is dimmed, keeps its focus and its tooltip, and the message line gives the reason as soon as it is focused or pressed. The character stays as it was.
- Keyboard and controller: every control takes focus. Left and right walk along a row and wrap, up and down move to the same position in the next row and wrap. The first focus is the chosen body. `ui_accept` chooses and `ui_cancel` leaves without saving.
- A saved character that names parts this build lacks opens repaired, and the screen says so.
- DONE saves to the player's file and reports `finished`. A write that fails keeps the screen open and says why.

## Saving

The look is part of the player's file (`player` kind), never the host campaign.

| Version | Player payload |
| --- | --- |
| 3 | `name`, `onesie`, `skin`, `unlocked` |
| 4 | `name`, `look`, `unlocked` |

`HllSaveCodec.PLAYER_VERSION` is the player file's own version line. `CURRENT_VERSION` (the campaign) did not change. A version 3 file is checked against its old schema and then migrated: the default parts, the onesie as the clothing colour and the skin as the skin tone, each wrapped into its palette as the old art did. A damaged version 3 file is refused, not turned into a default look. The version 3 file is kept as the backup when the game writes version 4. A file of the other kind is reported as such before its version is compared.

## Network

See also [networking](networking.md). `PROTOCOL_VERSION` is 3.

- `_srv_hello(name, look, token, version)`: `look` is the wire form. The host runs `HllLookGate.admit`. A look with an unknown part id, parts that do not fit, a wrong shape or an out-of-range colour is refused with a reason (`join_refused`) and the player does not join. An older client that sends `{"onesie", "skin"}` is read as the default parts in those colours, with a bad number counting as 0.
- `peers[peer_id]` carries `look` (the wire form the host kept) in place of `onesie` and `skin`. The lobby and the game draw each player from it with the client's own registry; an id the client lacks is repaired for drawing and nothing else.
- The `look` action (`HllNet.LOOK_KIND`) changes the look while the lobby is open. It uses the request channel, so it has a request id, the rate limit and an acknowledgement. A refusal arrives as `action_rejected(look, reason)` and the old look stays. After the game starts the host answers "The game has already started."
- A returning player keeps the look the host kept.
- The co-op party (`HllLoopRules.party_coop`) gets `look` for drawing and `onesie` and `skin` indices from the look for the battle art, which still tints by index.

## Tests

`tests/identity/` holds the suites; the network, save and fuzz suites that touch looks were updated for the new contract.

| Suite | Covers |
| --- | --- |
| `test_identity_content` | Shipped content, every kind of content problem |
| `test_look` | Wire form, hostile data, the old form, restore |
| `test_composer`, `test_composer_repair`, `test_composer_picker` | Strict builds and reasons, repair and logging, picker answers, seeded properties over random looks |
| `test_poses_and_view` | Pose sampling and limits, every pose on every random character, the view and missing art |
| `test_look_gate`, `test_look_net` | Admission, joining, changing, rejection and recovery over loopback sockets |
| `test_player_look`, `fixtures/` | Version 4 round trip, version 3 migration from fixture files, recovery, versions apart |
| `test_customize`, `test_customize_focus` | Choices, refusals, focus order, saving, missing content |
| `test_lobby_looks` | Lobby tiles, DRESS UP, telling teammates apart |
