class_name Palette
extends RefCounted
## The art contract. Every system draws with these colors so day, night,
## battle and UI look like one game. Change colors here, not in callers.

# Ink: outlines are deep plum, never pure black. Thick and confident.
const INK := Color("#1d1330")
const INK_SOFT := Color("#3a2650")
const OUTLINE_PX := 4.0

# Day: warm, sunny, saturated household.
const DAY_BG := Color("#ffd8a8")
const DAY_FLOOR := Color("#f2a65a")
const DAY_WALL := Color("#ffeccc")
const DAY_ACCENT := Color("#ff6f59")
const DAY_SHADOW := Color("#c9734a")

# Night: deep violet and teal with neon accents for the supernatural.
const NIGHT_BG := Color("#1b1240")
const NIGHT_FLOOR := Color("#2c2166")
const NIGHT_WALL := Color("#3b2d7a")
const NIGHT_GLOW := Color("#5cf2c4")
const NIGHT_HAUNT := Color("#ff4fa3")
const MOONLIGHT := Color("#a9c8ff")

# Babies: skin and onesie options with strong, distinct silhouettes.
const SKIN := [Color("#ffd9b8"), Color("#e8a87c"), Color("#b5734a"), Color("#7a4a2c")]
const ONESIE := [
	Color("#4fc3ff"),
	Color("#ffd23f"),
	Color("#9b5de5"),
	Color("#3ddc84"),
	Color("#ff7aa2"),
	Color("#ff8c42"),
	Color("#00c2c7"),
	Color("#f15bb5"),
]

# Battle lanes (left, down, up, right).
const LANES := [Color("#c77dff"), Color("#4cc9f0"), Color("#80ed99"), Color("#ff5d8f")]

# Hit grades.
const PERFECT := Color("#ffe66d")
const GOOD := Color("#5cf2c4")
const OK := Color("#a9c8ff")
const MISS := Color("#ff4f6d")

# UI.
const UI_PANEL := Color("#fff4e0")
const UI_PANEL_NIGHT := Color("#2a1f5c")
const UI_TEXT := INK
const UI_TEXT_NIGHT := Color("#fff4e0")
const UI_HIGHLIGHT := Color("#ffd23f")
