class_name HllFxPlayer
extends Sprite2D
## Plays one HllFxSheet: stepped frames at the sheet's fps, pixel-crisp, anchored on its
## position. A one-shot hides itself and goes back to HllFx's pool when it ends; a loop
## runs until stopped. Get one from HllFx.play or HllFx.attach, never with new().

signal finished

## How many times a loop sheet plays when started as a one-shot.
const LOOP_PASSES := 2

static var _add_material: CanvasItemMaterial = null

var sheet: HllFxSheet = null
var elapsed: float = 0.0
## Repeats until stopped (attach). Off, the effect plays once (a loop sheet LOOP_PASSES times).
var looping: bool = false
var playing: bool = false
## When above zero, the effect ends this many seconds after it started, looping or not.
var stop_after: float = 0.0


func _init() -> void:
	centered = false
	region_enabled = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 90
	visible = false
	set_process(false)


## Starts `fx` from its first frame.
func start(fx: HllFxSheet, loop_it: bool) -> void:
	sheet = fx
	looping = loop_it
	z_index = 90
	stop_after = 0.0
	modulate = Color.WHITE
	rotation = 0.0
	flip_h = false
	elapsed = 0.0
	texture = fx.texture
	offset = -fx.anchor
	material = _add() if fx.blend == "add" else null
	region_rect = fx.region(0)
	playing = true
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	set_process(true)


## Moves the effect on by `delta` seconds; the scene tree calls it every frame.
func advance(delta: float) -> void:
	if not playing:
		return
	elapsed += delta
	var index := _frame()
	if index < 0:
		stop()
		return
	region_rect = sheet.region(index)


## Ends the effect now and hands it back to the pool.
func stop() -> void:
	if not playing:
		return
	playing = false
	visible = false
	set_process(false)
	finished.emit()
	HllFx.release(self)


func _frame() -> int:
	if stop_after > 0.0 and elapsed >= stop_after:
		return -1
	var index := int(floor(elapsed * sheet.fps + 0.0001))
	if looping:
		return index % sheet.frames
	# A loop sheet played as a one-shot runs LOOP_PASSES passes, then ends.
	var passes := LOOP_PASSES if sheet.loop else 1
	return index % sheet.frames if index < sheet.frames * passes else -1


func _process(delta: float) -> void:
	advance(delta)


static func _add() -> CanvasItemMaterial:
	if _add_material == null:
		_add_material = CanvasItemMaterial.new()
		_add_material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _add_material


## Drops what the class caches, so no resource is still held when the game quits.
static func release_material() -> void:
	_add_material = null
