class_name HllRigActor
extends Node2D
## A character rig standing in a scene: the node origin is the feet (the root bone), the rig
## is scaled so the figure is `height` pixels tall, and it can lip-sync to the Voice autoload.
##
## Used for everyone who is not a customizable baby: parents, the dog, neighbours, visitors,
## mentors, elders, bosses and minions. `create` returns null when the character has no valid
## rig, so a caller can keep a safety fallback.

signal event(ev: StringName, anim: StringName)
signal anim_finished(anim: StringName)

var char_id: StringName = &""
var rig: HllRig = null
## The on-screen height the figure was fitted to (0 = the rig's own scale).
var height: float = 0.0
var lip_sync: HllLipSync = null


## A fitted actor for `id`, or null when the character has no valid rig.
static func create(
	id: StringName,
	p_height: float = 0.0,
	voice_ids: Array[StringName] = [],
	root: String = HllRigLibrary.CHAR_DIR
) -> HllRigActor:
	var data := HllRigLibrary.rig(id, root)
	if data == null:
		return null
	var actor := HllRigActor.new()
	actor.name = String(id)
	actor.setup(id, data, p_height, voice_ids)
	return actor


func setup(
	id: StringName, data: HllRigData, p_height: float = 0.0, voice_ids: Array[StringName] = []
) -> void:
	char_id = id
	rig = HllRig.new()
	rig.name = "Rig"
	add_child(rig)
	rig.setup(data)
	rig.on_event.connect(_on_rig_event)
	rig.anim_finished.connect(_on_rig_anim_finished)
	fit(p_height)
	if not voice_ids.is_empty() and data.slots.has(&"mouth"):
		lip_sync = HllLipSync.attach(self, rig, voice_ids)


## Scales the rig so the figure is `p_height` pixels tall (0 keeps the rig's own scale).
func fit(p_height: float) -> void:
	height = p_height
	rig.scale = Vector2.ONE
	var box := bounds()
	if p_height > 0.0 and box.size.y > 0.0:
		rig.scale = Vector2.ONE * (p_height / box.size.y)


## The rect every part covers in the current pose, in this node's units (feet at 0, 0).
func bounds() -> Rect2:
	var out := Rect2()
	var first := true
	var body := rig.get_child(0) as Node2D
	for piece in rig.data.draw_order:
		if piece.is_slot:
			continue
		var sprite := rig.part_sprite(piece.id)
		if sprite == null or sprite.texture == null:
			continue
		var xf := rig.transform * body.transform * sprite.transform
		var local := Rect2(sprite.offset, sprite.texture.get_size())
		for corner in [
			local.position,
			local.position + Vector2(local.size.x, 0.0),
			local.position + Vector2(0.0, local.size.y),
			local.end
		]:
			var p: Vector2 = xf * corner
			if first:
				out = Rect2(p, Vector2.ZERO)
				first = false
			else:
				out = out.expand(p)
	return out


## Plays the first anim of `names` the rig has. Returns false when it has none of them.
func play_first(names: Array, restart: bool = false) -> bool:
	for n: Variant in names:
		if rig.play(StringName(str(n)), restart):
			return true
	return false


## Plays `clip`, or the idle when the rig lacks it.
func play(clip: StringName, restart: bool = false) -> bool:
	return play_first([clip, &"idle", &"battle_idle"], restart)


## Shows an expression: the face anim `face_<emotion>` when the rig has it, else none.
func show_face(emotion: StringName) -> void:
	var clip := StringName("face_%s" % emotion)
	rig.play_face(clip if rig.has_anim(clip) else &"")


func set_flip(on: bool) -> void:
	rig.set_flip(on)


func flash(seconds: float = 0.12, color: Color = Color.WHITE) -> void:
	rig.flash(seconds, color)


func has_anim(clip: StringName) -> bool:
	return rig.has_anim(clip)


func _on_rig_event(ev: StringName, anim: StringName) -> void:
	event.emit(ev, anim)


func _on_rig_anim_finished(anim: StringName) -> void:
	anim_finished.emit(anim)
