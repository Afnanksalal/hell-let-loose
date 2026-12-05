class_name HllSubtitleStyle
extends RefCounted
## How subtitles (the narration text in the story bubble) look for the player's settings:
## the size steps, and the colors for the normal and the high-contrast style. Contrast is
## the WCAG 2.x ratio of text luminance to background luminance; normal text needs 4.5 and
## the high-contrast style is built to reach 7 (the AAA level).

## Size multipliers the player can choose, smallest first.
const SCALES: Array[float] = [1.0, 1.25, 1.5, 2.0]
const BASE_FONT_SIZE: int = 24
const BASE_ITALIC_SIZE: int = 20
const MIN_RATIO_NORMAL: float = 4.5
const MIN_RATIO_HIGH: float = 7.0
const HIGH_TEXT: Color = Color("#ffffff")
const HIGH_BACKGROUND: Color = Color("#000000")


## The scale nearest to `value` (a value from a damaged settings file lands on a step).
static func nearest_scale(value: float) -> float:
	if not is_finite(value):
		return SCALES[0]
	var best := SCALES[0]
	for step in SCALES:
		if absf(step - value) < absf(best - value):
			best = step
	return best


static func scale_index(value: float) -> int:
	return SCALES.find(nearest_scale(value))


static func font_size(base: int, scale: float) -> int:
	return roundi(base * nearest_scale(scale))


## Text color of the bubble.
static func text_color(night: bool, high_contrast: bool) -> Color:
	if high_contrast:
		return HIGH_TEXT
	return Palette.UI_TEXT_NIGHT if night else Palette.UI_TEXT


## The color behind the text. The normal style is the bubble's own art (a flat color near
## what the art shows); the high-contrast style draws this color as the whole background.
static func background_color(night: bool, high_contrast: bool) -> Color:
	if high_contrast:
		return HIGH_BACKGROUND
	return Palette.UI_PANEL_NIGHT if night else Palette.UI_PANEL


## The bubble's background for the high-contrast style: a solid box with a light outline.
static func high_contrast_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = HIGH_BACKGROUND
	box.border_color = HIGH_TEXT
	box.set_border_width_all(3)
	box.set_corner_radius_all(14)
	box.set_content_margin_all(24.0)
	box.content_margin_bottom = 30.0
	return box


## WCAG relative luminance of a color.
static func luminance(color: Color) -> float:
	return 0.2126 * _linear(color.r) + 0.7152 * _linear(color.g) + 0.0722 * _linear(color.b)


## WCAG contrast ratio, 1.0 (none) to 21.0 (black on white).
static func contrast_ratio(a: Color, b: Color) -> float:
	var la := luminance(a)
	var lb := luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


static func _linear(channel: float) -> float:
	if channel <= 0.04045:
		return channel / 12.92
	return pow((channel + 0.055) / 1.055, 2.4)
