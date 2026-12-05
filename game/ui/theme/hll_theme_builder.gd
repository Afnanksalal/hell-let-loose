class_name HllThemeBuilder
extends RefCounted
## Builds the shared UI Theme from Palette. hll_theme.tres is the saved result.

const FONT_SIZE := 28
const FONT_SIZE_TITLE := 44
const RADIUS := 22
const PADDING := 16
## Chunky text without a custom font: cream glyphs with a thick plum outline.
const TEXT_OUTLINE := 8


static func panel_box(fill: Color, border: Color = Palette.INK) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(int(Palette.OUTLINE_PX))
	box.set_corner_radius_all(RADIUS)
	box.set_content_margin_all(PADDING)
	box.shadow_color = Color(Palette.INK, 0.35)
	box.shadow_size = 0
	box.shadow_offset = Vector2(0, 5)
	return box


static func build() -> Theme:
	var theme: Theme = Theme.new()
	theme.default_font_size = FONT_SIZE
	theme.set_stylebox("panel", "PanelContainer", panel_box(Palette.UI_PANEL))
	theme.set_stylebox("panel", "Panel", panel_box(Palette.UI_PANEL))
	var normal: StyleBoxFlat = panel_box(Palette.UI_HIGHLIGHT)
	normal.shadow_size = 1
	var hover: StyleBoxFlat = panel_box(Palette.DAY_ACCENT)
	hover.shadow_size = 1
	var pressed: StyleBoxFlat = panel_box(Palette.DAY_SHADOW)
	pressed.shadow_offset = Vector2.ZERO
	var disabled: StyleBoxFlat = panel_box(Palette.INK_SOFT.lightened(0.5), Palette.INK_SOFT)
	theme.set_stylebox("normal", "Button", normal)
	theme.set_stylebox("hover", "Button", hover)
	theme.set_stylebox("pressed", "Button", pressed)
	theme.set_stylebox("disabled", "Button", disabled)
	theme.set_stylebox("focus", "Button", panel_box(Color(0, 0, 0, 0), Palette.NIGHT_HAUNT))
	for state: String in [
		"font_color", "font_hover_color", "font_pressed_color", "font_focus_color"
	]:
		theme.set_color(state, "Button", Palette.UI_PANEL)
	theme.set_font_size("font_size", "Button", FONT_SIZE)
	theme.set_color("font_outline_color", "Button", Palette.INK)
	theme.set_constant("outline_size", "Button", TEXT_OUTLINE)
	theme.set_color("font_color", "Label", Palette.UI_PANEL)
	theme.set_font_size("font_size", "Label", FONT_SIZE)
	theme.set_color("font_outline_color", "Label", Palette.INK)
	theme.set_constant("outline_size", "Label", TEXT_OUTLINE - 2)
	theme.set_type_variation("HeaderLabel", "Label")
	theme.set_font_size("font_size", "HeaderLabel", FONT_SIZE_TITLE)
	theme.set_color("font_outline_color", "HeaderLabel", Palette.INK)
	theme.set_color("font_color", "HeaderLabel", Palette.UI_HIGHLIGHT)
	theme.set_constant("outline_size", "HeaderLabel", int(Palette.OUTLINE_PX) * 2)
	var bar_bg: StyleBoxFlat = panel_box(Palette.UI_PANEL_NIGHT)
	bar_bg.set_content_margin_all(4)
	var bar_fill: StyleBoxFlat = panel_box(Palette.NIGHT_GLOW)
	bar_fill.set_content_margin_all(4)
	theme.set_stylebox("background", "ProgressBar", bar_bg)
	theme.set_stylebox("fill", "ProgressBar", bar_fill)
	return theme
