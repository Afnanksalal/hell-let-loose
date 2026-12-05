class_name HllThemeBuilder
extends RefCounted
## Builds the shared UI Theme from Palette. hll_theme.tres is the saved result.

const FONT_SIZE := 30
const FONT_SIZE_TITLE := 44
const RADIUS := 22
const PADDING := 16
## Chunky text without a custom font: cream glyphs with a thick plum outline.
const TEXT_OUTLINE := 10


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


static func _skin(art: String, pad: Vector4) -> HllSkinBox:
	var slice := HllUi.PANEL_SLICE if art.begins_with("panel") else Vector4(48, 48, 48, 48)
	return HllSkinBox.make("res://assets/ui/%s.svg" % art, slice, pad)


static func build() -> Theme:
	var theme: Theme = Theme.new()
	theme.default_font_size = FONT_SIZE
	theme.set_stylebox("panel", "PanelContainer", panel_box(Palette.UI_PANEL))
	theme.set_stylebox("panel", "Panel", panel_box(Palette.UI_PANEL))
	var pad := Vector4(10, -10, 10, -10)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var art := "button" if state == "normal" else "button_" + state
		theme.set_stylebox(state, "Button", _skin(art, pad))
	theme.set_stylebox("focus", "Button", _skin("button_hover", pad))
	theme.set_type_variation("SkinPanel", "PanelContainer")
	theme.set_stylebox("panel", "SkinPanel", _skin("panel", Vector4.ONE * 10.0))
	theme.set_type_variation("NightPanel", "PanelContainer")
	theme.set_stylebox("panel", "NightPanel", _skin("panel_night", Vector4.ONE * 10.0))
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
