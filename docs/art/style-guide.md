# Art style guide

The game looks like a hand-drawn cartoon built from bold vector shapes. Every color comes from `Palette` (`game/ui/theme/palette.gd`). Change colors there, not in callers.

## Shape language

- Babies, parents and household objects use round, soft, oversized shapes. Heads are bigger than bodies and limbs are stubby.
- Night objects (the sock monster, the haunted mobile) use spikes, jagged mouths, uneven eyes and tilted silhouettes, so a threat reads at a glance.
- Silhouettes stay distinct at small sizes. Avoid thin detail.

## Outlines

Every shape has a thick plum outline (`Palette.INK`, never pure black). SVG art uses a 5 to 6 px stroke on its native canvas, UI uses `Palette.OUTLINE_PX`. Round joins and caps.

## Light

| Time | Palette | Mood |
| --- | --- | --- |
| Day | `DAY_*` warm oranges, creams, coral | Sunny and safe |
| Night | `NIGHT_*` violet and teal, `MOONLIGHT` | Cool and strange |
| Haunt | `NIGHT_HAUNT` neon pink, `NIGHT_GLOW` neon green | Anything supernatural glows |

## Cel shading

Three tones per object: base fill, one flat shadow tone and one highlight. No gradients inside a shape. Tintable parts (skin, onesie) are drawn in white with a light grey shadow so `modulate` with a `Palette.SKIN` or `Palette.ONESIE` color keeps the shading.

## Motion

- Squash and stretch on every landing, hit and expression change (`HllFx.squash_stretch`).
- Idle bob on characters, wobble on enemies.
- Feedback stacks: pop text, particle burst, punch scale, short screen shake, 60 ms hit-stop.

## Asset inventory

| Folder | Files |
| --- | --- |
| `assets/characters/` | `baby_body`, `baby_head`, `baby_onesie`, `baby_face_{happy,sneaky,scared,determined}`, `parent`, `dog`, `sock_monster`, `haunted_mobile` |
| `assets/environments/` | `room_day`, `room_night` (crib, rug, vase, toy chest, door, window with moon) |
| `assets/ui/` | `panel`, `button`, `speech_bubble`, `move_card`, `arrow_*`, `note_*`, `grade_{perfect,good,ok,miss}` |

Baby layers share a 256 by 256 canvas, so stacking them at the same position aligns them.

## Code

| Piece | Path |
| --- | --- |
| Feel helpers | `game/runtime/fx/hll_fx.gd` (`HllFx`) |
| Outline and rim glow shader | `game/runtime/fx/shaders/outline_glow.gdshader` |
| Night tint shader | `game/runtime/fx/shaders/night_tint.gdshader` |
| UI theme | `game/ui/theme/hll_theme.tres`, built by `HllThemeBuilder` |
| Demo | `game/scenes/art_showcase.tscn` |

Regenerate the theme after changing `HllThemeBuilder` by saving `HllThemeBuilder.build()` with `ResourceSaver` to `hll_theme.tres`.
