class_name HllSkinBox
extends StyleBox
## A nine-slice frame cut from one of the UI SVGs. The SVG is authored at twice its
## in-game size, so it is rasterised at that density and drawn at half size: corners
## and lines stay sharp on a 1080p window, which a StyleBoxTexture cannot do.

## In-game pixels per SVG pixel.
const ART_SCALE: float = 0.5

## Path of the SVG, e.g. res://assets/ui/button.svg.
@export var path: String = ""
## Nine-slice margins in SVG pixels: left, top, right, bottom.
@export var margins: Vector4 = Vector4(48, 48, 48, 48)
@export var tint: Color = Color.WHITE
@export var draw_center: bool = true


## A frame with content margins set from the slice margins plus `pad`.
static func make(
	svg: String, slice: Vector4 = Vector4(48, 48, 48, 48), pad: Vector4 = Vector4.ZERO
) -> HllSkinBox:
	var box := HllSkinBox.new()
	box.path = svg
	box.margins = slice
	box.content_margin_left = slice.x * ART_SCALE + pad.x
	box.content_margin_top = slice.y * ART_SCALE + pad.y
	box.content_margin_right = slice.z * ART_SCALE + pad.z
	box.content_margin_bottom = slice.w * ART_SCALE + pad.w
	return box


func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if path == "" or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var tex: Texture2D = HllHouseArt.texture(path, ART_SCALE)
	var density: float = tex.get_width() / HllHouseArt.natural(path).x
	var ink := Vector2(margins.x + margins.z, margins.y + margins.w)
	# Squeeze the corners when the box is smaller than both of them together.
	var fit := Vector2(
		minf(1.0, rect.size.x / (ink.x * ART_SCALE)), minf(1.0, rect.size.y / (ink.y * ART_SCALE))
	)
	var dest_x: Array[float] = [
		rect.position.x,
		rect.position.x + margins.x * ART_SCALE * fit.x,
		rect.end.x - margins.z * ART_SCALE * fit.x,
		rect.end.x
	]
	var dest_y: Array[float] = [
		rect.position.y,
		rect.position.y + margins.y * ART_SCALE * fit.y,
		rect.end.y - margins.w * ART_SCALE * fit.y,
		rect.end.y
	]
	var size := tex.get_size()
	var src_x: Array[float] = [0.0, margins.x * density, size.x - margins.z * density, size.x]
	var src_y: Array[float] = [0.0, margins.y * density, size.y - margins.w * density, size.y]
	for row in 3:
		for col in 3:
			if row == 1 and col == 1 and not draw_center:
				continue
			var dest := Rect2(
				dest_x[col],
				dest_y[row],
				dest_x[col + 1] - dest_x[col],
				dest_y[row + 1] - dest_y[row]
			)
			if dest.size.x <= 0.0 or dest.size.y <= 0.0:
				continue
			var src := Rect2(
				src_x[col], src_y[row], src_x[col + 1] - src_x[col], src_y[row + 1] - src_y[row]
			)
			RenderingServer.canvas_item_add_texture_rect_region(
				to_canvas_item, dest, tex.get_rid(), src, tint
			)
