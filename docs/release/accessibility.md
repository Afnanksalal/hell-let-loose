# Accessibility and input

What was reviewed, what was fixed, what is automated and what remains. Issue [#49](https://github.com/Afnanksalal/hell-let-loose/issues/49). The review covers keyboard and controller reach, focus, subtitle size and contrast, and play without a microphone. It is a developer review of the build in the repository, not a test with players who use assistive technology; that test is still to do.

## Findings and fixes

| Finding | Before | Now |
| --- | --- | --- |
| Buttons took no focus (`HllUi.button` set `FOCUS_NONE`) | Title, pause menu, lobby, story choices and the morning card could only be used with a mouse; story choices also took the keys 1 to 9 | Every button takes focus and shows a distinct focus state (the hover art plus the hover bounce). Enter, Space or the controller's accept press the focused button |
| Screens opened with nothing focused | Even where focus worked, a keyboard player had to guess | Title (first choice), lobby (Host), pause menu (Resume, and the Music slider when Settings opens), story bubble (first choice when choices appear) and morning card (Next day) focus a control themselves |
| No controller bindings | Every input action had a keyboard binding only | Left stick and D-pad move, A interacts and confirms, Start cancels (pause), the D-pad and the face buttons play the four note lanes, the left shoulder sneaks |
| Subtitle size and contrast could not be changed | Narration text was one fixed size on art whose contrast was never measured | Pause menu, Settings: four sizes (100%, 125%, 150%, 200%) and a high-contrast style (white on solid black, 21:1). Both are saved with the settings and applied to the story bubble, with a live sample line |

Measured contrast of the normal style: dark text on the day bubble 16.2:1 and light text on the night bubble 13.3:1 (WCAG 2 ratios of the palette colors, which the bubble art is drawn in). Both exceed the 4.5:1 target for normal text. The high-contrast style is built to 7:1 and measures 21:1.

## Without a microphone

The game has no voice chat. Essential coordination goes through requests the host validates (story votes, house requests, battle moves and the cheer), which are visible on every screen. Nothing needs a microphone. The narration has no recorded voice yet ([D067](../../decisions/register.md)); every line is a subtitle, so there is no spoken-only information.

## What is automated

`tests/release/test_ui_audit.gd` runs in the normal suite. It builds every scene file under `game/scenes` and each overlay (pause menu in both states, story bubble, morning card, title with a save, house by day, battle round) and checks, with `tests/release/hll_ui_audit.gd`:

- every visible, enabled button, check box, slider and text field takes focus;
- a button's focus state differs from its resting art;
- a screen opens with a control focused, and moving focus from there reaches every control;
- every visible text is a locale catalogue entry (with its placeholders filled in), apart from the texts recorded in `tests/release/ui_text_baseline.json`;
- every input action has a keyboard and a controller binding;
- the subtitle colors meet their contrast targets, and the saved settings survive damaged values.

The baseline of texts that are not catalogue entries is a ratchet. A new unkeyed text on a screen fails the test, and so does a baseline entry that no longer appears. To update it after moving texts into `game/data/locale/en.json` and `HllContent.UI_TEXTS`, run the test with `HLL_UI_AUDIT_OUT=tests/release/ui_text_baseline.json` set and commit the result.

## Remaining limitations

- **Hard-coded text.** The title, lobby, pause menu, morning card and story-bubble speaker names are English strings in the code (about 30 strings in the baseline). Only the new settings rows use catalogue keys. No second language can be shipped until they move. Text drawn with `draw_string` (the house HUD, the battle stage, the note highway, the move menu) is not visible to the audit and is also English in code.
- **Focus in play.** The house, the note lanes and the move menu are driven by input actions, not by focus. They work with a keyboard or a controller through the actions above, but they have no on-screen focus state and no mouse or touch alternative for the lanes.
- **Rhythm without timing pressure.** Battle moves are played by hitting notes in time. There is no way yet to lengthen the timing window, hold instead of tap, or skip the chart. This is the biggest barrier left for players who cannot play to a beat.
- **Settings reachable only in game.** The subtitle and volume settings are in the pause menu; the title screen has no Settings button.
- **Subtitles cannot be turned off** and have no background option other than the two styles. The narration pipeline has `subtitles`, `volume` and `muted` settings, but there is no voice to control, so no narration volume control is shown.
- **Text size** is changed for subtitles only. Menu and HUD text stay at their drawn sizes (the smallest is 16 px on a 960x540 canvas, which is small in a 1080p window).
- **Color.** Hit grades, lane colors and the memory bars use color as the main signal. No colorblind check was done.
- **Screen reader.** Godot's Compatibility build exposes no accessible names; none are set. Screen readers cannot use the game.
- **Not tested with people.** No keyboard-only, controller-only or low-vision session was run with a player. Do that in the external playtest ([playtest kit](playtest-kit.md)).
