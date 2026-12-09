class_name HllThemeBuilder
extends RefCounted
## Builds the shared UI Theme from Palette, the nine-patch art in assets/ui/nine and the
## OFL fonts in assets/fonts. hll_theme.tres is the saved result; project.godot applies it
## to every Control (gui/theme/custom), so no screen has to set it.

const FONT_SIZE := 28
const FONT_SIZE_TITLE := 44
const RADIUS := 22
const PADDING := 16
## Cream glyphs with a plum outline keep text readable on every panel colour.
const TEXT_OUTLINE := 8
const HEADING_FONT := "res://assets/fonts/LilitaOne-Regular.ttf"
const BODY_FONT := "res://assets/fonts/Nunito.ttf"
const BAR_BACKGROUND_SLICE := Vector4(14, 8, 14, 8)
const BAR_FILL_SLICE := Vector4(10, 6, 10, 6)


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


## The chunky display font for headings and buttons.
static func heading_font() -> Font:
	return load(HEADING_FONT)


## The readable body font: Nunito at a bold weight.
static func body_font() -> Font:
	var font := FontVariation.new()
	font.base_font = load(BODY_FONT)
	font.variation_opentype = {&"wght": 700}
	return font


static func _skin(art: String, slice: Vector4, pad: Vector4 = Vector4.ZERO) -> StyleBoxTexture:
	return HllUi.skin(art, slice, pad)


static func build() -> Theme:
	var theme: Theme = Theme.new()
	var heading := heading_font()
	var body := body_font()
	theme.default_font = body
	theme.default_font_size = FONT_SIZE
	var panel := _skin("panel_day", HllUi.PANEL_SLICE, Vector4.ONE * 10.0)
	theme.set_stylebox("panel", "PanelContainer", panel)
	theme.set_stylebox("panel", "Panel", panel)
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		theme.set_stylebox(state, "Button", HllUi.button_box(state))
	theme.set_type_variation("SkinPanel", "PanelContainer")
	theme.set_stylebox("panel", "SkinPanel", panel)
	theme.set_type_variation("NightPanel", "PanelContainer")
	theme.set_stylebox(
		"panel", "NightPanel", _skin("panel_night", HllUi.PANEL_SLICE, Vector4.ONE * 10.0)
	)
	for state: String in [
		"font_color", "font_hover_color", "font_pressed_color", "font_focus_color"
	]:
		theme.set_color(state, "Button", Palette.UI_PANEL)
	theme.set_color("font_disabled_color", "Button", Color(Palette.UI_PANEL, 0.75))
	theme.set_font("font", "Button", heading)
	theme.set_font_size("font_size", "Button", FONT_SIZE)
	theme.set_color("font_outline_color", "Button", Palette.INK)
	theme.set_constant("outline_size", "Button", TEXT_OUTLINE)
	theme.set_color("font_color", "Label", Palette.UI_PANEL)
	theme.set_font_size("font_size", "Label", FONT_SIZE)
	theme.set_color("font_outline_color", "Label", Palette.INK)
	theme.set_constant("outline_size", "Label", TEXT_OUTLINE - 2)
	theme.set_type_variation("HeaderLabel", "Label")
	theme.set_font("font", "HeaderLabel", heading)
	theme.set_font_size("font_size", "HeaderLabel", FONT_SIZE_TITLE)
	theme.set_color("font_outline_color", "HeaderLabel", Palette.INK)
	theme.set_color("font_color", "HeaderLabel", Palette.UI_HIGHLIGHT)
	theme.set_constant("outline_size", "HeaderLabel", int(Palette.OUTLINE_PX) * 2)
	theme.set_stylebox("background", "ProgressBar", _skin("bar_background", BAR_BACKGROUND_SLICE))
	theme.set_stylebox("fill", "ProgressBar", _skin("bar_fill", BAR_FILL_SLICE))
	theme.set_font_size("font_size", "ProgressBar", 18)
	theme.set_color("font_color", "ProgressBar", Palette.UI_PANEL)
	theme.set_color("font_outline_color", "ProgressBar", Palette.INK)
	theme.set_constant("outline_size", "ProgressBar", 6)
	return theme
