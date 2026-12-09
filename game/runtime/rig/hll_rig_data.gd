class_name HllRigData
extends RefCounted
## A character rig read from `rig.json` (version 1, the contract in
## planning/art-production.md and docs/art/animation-and-import.md), checked and turned
## into typed data. `parse` never throws: every problem is a sentence in `problems`, and
## a rig with any problem is not used (HllRigLibrary falls back to the old art).
##
## Conventions (shared with tools/genai/rig_preview.py, which must agree):
## - Pixels, y down. A bone's `pos` is relative to its parent bone.
## - A bone's local transform is translate(pos + key offset) * rotate(key rotation,
##   clockwise on screen for positive degrees) * scale(key scale). World = parent * local.
## - A part or swap PNG is drawn with its `pivot` pixel on the bone origin.
## - Draw order is `z`, then declaration order (parts in file order, then swap slots in
##   file order).
## - Keys hold until the next key. With `"ease": true` the frames between keys are
##   inbetweened with smoothstep, still sampled once per anim frame.

const VERSION: int = 1
const ID_PATTERN: String = "^[a-z][a-z0-9_]{0,63}$"
const EVENT_PATTERN: String = "^(hit|step|interact|(fx|sfx):[a-z0-9_]{1,63})$"
const MAX_BONES: int = 128
const MAX_PARTS: int = 256
const MAX_FPS: int = 60
const MAX_LENGTH: int = 1200
const MAX_PART_WIDTH: int = 1024
const MAX_FILE_BYTES: int = 1048576
const MIN_Z: int = -100
const MAX_Z: int = 100
const TINTS: Array[StringName] = [&"none", &"skin", &"clothing", &"hair"]
## Kinds that bring required bones (see `required_bones`). Absent means "creature":
## the rig declares its own bones.
const KINDS: Array[StringName] = [&"humanoid", &"baby", &"creature", &"quadruped", &"boss"]
## A frame image no larger than this is an empty marker ("none", "off", "closed" for a slot
## that can show nothing); its pivot is not checked against its size.
const EMPTY_FRAME_PX: int = 8
const HUMANOID_BONES: Array[StringName] = [
	&"root",
	&"hips",
	&"torso",
	&"head",
	&"arm_upper_l",
	&"arm_lower_l",
	&"hand_l",
	&"arm_upper_r",
	&"arm_lower_r",
	&"hand_r",
	&"leg_upper_l",
	&"leg_lower_l",
	&"foot_l",
	&"leg_upper_r",
	&"leg_lower_r",
	&"foot_r",
]
## Babies may merge upper and lower limbs into arm_l, arm_r, leg_l, leg_r.
const BABY_BONES: Array[StringName] = [
	&"root", &"hips", &"torso", &"head", &"hand_l", &"hand_r", &"foot_l", &"foot_r"
]
const FACE_SLOTS: Array[StringName] = [&"eyes", &"brows", &"mouth"]
const MOUTH_FRAMES: Array[StringName] = [&"closed", &"open", &"o", &"wide", &"smile", &"frown"]
const OVERWORLD_ANIMS: Array[StringName] = [&"idle", &"walk", &"interact", &"sneak", &"alert"]
const BATTLE_ANIMS: Array[StringName] = [&"battle_idle", &"attack", &"hurt", &"ko", &"victory"]
const BOSS_ANIMS: Array[StringName] = [&"phase_2", &"phase_3", &"telegraph"]


class Bone:
	extends RefCounted
	var name: StringName
	var parent: StringName
	## Index of the parent in `bones`, -1 for the root.
	var parent_index: int = -1
	var pos: Vector2


## A part or a swap slot: something drawn on a bone.
class Piece:
	extends RefCounted
	var id: StringName
	var bone: StringName
	var pivot: Vector2
	var z: int = 0
	var tint: StringName = &"none"
	## Draw rank across the whole rig: z, then declaration order. Unique.
	var order: int = 0
	## Parts: the one file. Swap slots: empty.
	var file: String = ""
	## Swap slots only.
	var is_slot: bool = false
	var default_frame: StringName = &""
	## frame id -> absolute res:// path.
	var frames: Dictionary = {}


class KeyFrame:
	extends RefCounted
	var frame: int
	var rotation: float
	var offset: Vector2
	var scale: Vector2


class Anim:
	extends RefCounted
	var name: StringName
	var fps: int = 12
	var loop: bool = true
	var length: int = 1
	var eased: bool = false
	## bone -> Array[KeyFrame], sorted by frame.
	var keys: Dictionary = {}
	## slot -> Array of [frame:int, frame_id:StringName], sorted.
	var swaps: Dictionary = {}
	## Array of [frame:int, event:StringName], sorted.
	var events: Array = []

	func seconds() -> float:
		return float(length) / float(fps)


var id: StringName = &""
var kind: StringName = &"creature"
var scale: float = 1.0
var dir: String = ""
var bones: Array[Bone] = []
var bone_index: Dictionary = {}
var parts: Array[Piece] = []
## slot name -> Piece.
var slots: Dictionary = {}
## Parts and slots in draw order.
var draw_order: Array[Piece] = []
var anims: Dictionary = {}
var problems: Array[String] = []
## Contract gaps that do not stop the rig from drawing (missing required anims and
## so on). The shipped-content check reports them as problems for `strict` rigs.
var gaps: Array[String] = []


func ok() -> bool:
	return problems.is_empty()


func has_bone(bone: StringName) -> bool:
	return bone_index.has(bone)


## Reads and checks `<dir>/rig.json`. `extra_frames` adds swap frames found outside the
## file: slot -> {frame_id: res path} (the identity swap sets).
static func load_file(path: String, extra_frames: Dictionary = {}) -> HllRigData:
	var out := HllRigData.new()
	out.dir = path.get_base_dir()
	if not FileAccess.file_exists(path):
		out.problems.append("%s: file not found" % path)
		return out
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		out.problems.append(
			(
				"%s: not valid JSON (line %d: %s)"
				% [path, json.get_error_line(), json.get_error_message()]
			)
		)
		return out
	out._parse(json.data, extra_frames)
	for i in out.problems.size():
		out.problems[i] = "%s: %s" % [path, out.problems[i]]
	return out


## Checks an already parsed dictionary whose files are relative to `base_dir`.
static func parse(raw: Variant, base_dir: String, extra_frames: Dictionary = {}) -> HllRigData:
	var out := HllRigData.new()
	out.dir = base_dir
	out._parse(raw, extra_frames)
	return out


func _parse(raw: Variant, extra_frames: Dictionary) -> void:
	if not raw is Dictionary:
		problems.append("the rig is not a JSON object")
		return
	var d: Dictionary = raw
	if not _is_int(d.get("version")) or int(d["version"]) != VERSION:
		problems.append("version must be %d" % VERSION)
		return
	id = StringName(str(d.get("id", "")))
	if not _id_ok(String(id)):
		problems.append("id '%s' is not lower snake case" % id)
	var raw_kind: Variant = d.get("kind", "creature")
	kind = StringName(str(raw_kind))
	if not KINDS.has(kind):
		problems.append("kind '%s' is not one of %s" % [kind, KINDS])
	var raw_scale: Variant = d.get("scale", 1.0)
	if not _is_num(raw_scale) or float(raw_scale) <= 0.0 or float(raw_scale) > 8.0:
		problems.append("scale must be a number above 0 and at most 8")
	else:
		scale = float(raw_scale)
	_parse_bones(d.get("bones"))
	_parse_parts(d.get("parts"))
	_parse_swaps(d.get("swaps", {}), extra_frames)
	if parts.is_empty() and slots.is_empty():
		problems.append("the rig draws nothing: no parts and no swap slots")
	_sort_draw_order()
	_parse_anims(d.get("anims"))
	_check_contract()


func _parse_bones(raw: Variant) -> void:
	if not raw is Array or (raw as Array).is_empty():
		problems.append("bones must be a non-empty list")
		return
	var list: Array = raw
	if list.size() > MAX_BONES:
		problems.append("more than %d bones" % MAX_BONES)
		return
	var roots := 0
	for i in list.size():
		var b: Variant = list[i]
		if not b is Dictionary:
			problems.append("bone %d is not an object" % i)
			continue
		var bone := Bone.new()
		bone.name = StringName(str(b.get("name", "")))
		bone.parent = StringName(str(b.get("parent", "")))
		if not _id_ok(String(bone.name)):
			problems.append("bone %d: name '%s' is not lower snake case" % [i, bone.name])
			continue
		if bone_index.has(bone.name):
			problems.append("bone '%s' is declared twice" % bone.name)
			continue
		var p: Variant = _vec(b.get("pos"))
		if p == null:
			problems.append("bone '%s': pos must be [x, y]" % bone.name)
			continue
		bone.pos = p
		if bone.parent == &"":
			roots += 1
		elif not bone_index.has(bone.parent):
			problems.append(
				"bone '%s': parent '%s' is not a bone declared before it" % [bone.name, bone.parent]
			)
			continue
		else:
			bone.parent_index = int(bone_index[bone.parent])
		bone_index[bone.name] = bones.size()
		bones.append(bone)
	if roots != 1:
		problems.append('needs exactly one root bone (parent ""), found %d' % roots)


func _parse_parts(raw: Variant) -> void:
	if raw == null:
		return
	if not raw is Array:
		problems.append("parts must be a list")
		return
	if (raw as Array).size() > MAX_PARTS:
		problems.append("more than %d parts" % MAX_PARTS)
		return
	var seen: Dictionary = {}
	for i in (raw as Array).size():
		var p: Variant = raw[i]
		if not p is Dictionary:
			problems.append("part %d is not an object" % i)
			continue
		var piece := Piece.new()
		piece.id = StringName(str(p.get("id", "")))
		var where := "part '%s'" % piece.id
		if not _id_ok(String(piece.id)):
			problems.append("part %d: id '%s' is not lower snake case" % [i, piece.id])
			continue
		if seen.has(piece.id):
			problems.append("%s is declared twice" % where)
			continue
		seen[piece.id] = true
		if not _piece_common(piece, p, where):
			continue
		var rel := str(p.get("file", ""))
		var path := _resolve(rel)
		if path == "":
			problems.append(
				"%s: file '%s' must be a relative path inside the rig folder" % [where, rel]
			)
			continue
		piece.file = path
		if not _image_ok(path, piece.pivot, where):
			continue
		parts.append(piece)


func _parse_swaps(raw: Variant, extra_frames: Dictionary) -> void:
	if not raw is Dictionary:
		problems.append("swaps must be an object")
		return
	for key: Variant in raw as Dictionary:
		var s: Variant = raw[key]
		var piece := Piece.new()
		piece.is_slot = true
		piece.id = StringName(str(key))
		var where := "swap slot '%s'" % piece.id
		if not _id_ok(String(piece.id)):
			problems.append("%s: name is not lower snake case" % where)
			continue
		if not s is Dictionary:
			problems.append("%s is not an object" % where)
			continue
		if not _piece_common(piece, s, where):
			continue
		var frames: Variant = s.get("frames")
		if not frames is Dictionary:
			problems.append("%s: frames must be an object" % where)
			continue
		var good := true
		for f: Variant in frames as Dictionary:
			var fid := StringName(str(f))
			if not _id_ok(String(fid)):
				problems.append("%s: frame '%s' is not lower snake case" % [where, fid])
				good = false
				continue
			var path := _resolve(str(frames[f]))
			if path == "":
				problems.append(
					(
						"%s: frame '%s' file must be a relative path inside the rig folder"
						% [where, fid]
					)
				)
				good = false
				continue
			if not _image_ok(path, piece.pivot, "%s frame '%s'" % [where, fid]):
				good = false
				continue
			piece.frames[fid] = path
		var extra: Dictionary = extra_frames.get(piece.id, {})
		for f: Variant in extra:
			var fid := StringName(str(f))
			if piece.frames.has(fid):
				continue
			if _image_ok(str(extra[f]), piece.pivot, "%s frame '%s'" % [where, fid]):
				piece.frames[fid] = str(extra[f])
			else:
				good = false
		piece.default_frame = StringName(str(s.get("default", "")))
		if piece.frames.is_empty():
			problems.append("%s has no frames" % where)
			good = false
		elif not piece.frames.has(piece.default_frame):
			problems.append(
				"%s: default '%s' is not one of its frames" % [where, piece.default_frame]
			)
			good = false
		if good:
			slots[piece.id] = piece


func _piece_common(piece: Piece, d: Dictionary, where: String) -> bool:
	piece.bone = StringName(str(d.get("bone", "")))
	if not bone_index.has(piece.bone):
		problems.append("%s: bone '%s' is not a bone" % [where, piece.bone])
		return false
	var pv: Variant = _vec(d.get("pivot"))
	if pv == null:
		problems.append("%s: pivot must be [x, y]" % where)
		return false
	piece.pivot = pv
	var z: Variant = d.get("z", 0)
	if not _is_int(z) or int(z) < MIN_Z or int(z) > MAX_Z:
		problems.append("%s: z must be a whole number from %d to %d" % [where, MIN_Z, MAX_Z])
		return false
	piece.z = int(z)
	piece.tint = StringName(str(d.get("tint", "none")))
	if not TINTS.has(piece.tint):
		problems.append("%s: tint '%s' is not one of %s" % [where, piece.tint, TINTS])
		return false
	return true


func _sort_draw_order() -> void:
	var all: Array[Piece] = []
	all.append_array(parts)
	for s: StringName in slots:
		all.append(slots[s])
	var decl: Dictionary = {}
	for i in all.size():
		decl[all[i]] = i
	all.sort_custom(
		func(a: Piece, b: Piece) -> bool:
			return a.z < b.z if a.z != b.z else int(decl[a]) < int(decl[b])
	)
	for i in all.size():
		all[i].order = i
	draw_order = all


func _parse_anims(raw: Variant) -> void:
	if not raw is Dictionary:
		problems.append("anims must be an object")
		return
	for key: Variant in raw as Dictionary:
		var a: Variant = raw[key]
		var anim := Anim.new()
		anim.name = StringName(str(key))
		var where := "anim '%s'" % anim.name
		if not _id_ok(String(anim.name)):
			problems.append("%s: name is not lower snake case" % where)
			continue
		if not a is Dictionary:
			problems.append("%s is not an object" % where)
			continue
		var fps: Variant = a.get("fps", 12)
		var length: Variant = a.get("length")
		if not _is_int(fps) or int(fps) < 1 or int(fps) > MAX_FPS:
			problems.append("%s: fps must be a whole number from 1 to %d" % [where, MAX_FPS])
			continue
		if not _is_int(length) or int(length) < 1 or int(length) > MAX_LENGTH:
			problems.append(
				"%s: length must be a whole number of frames from 1 to %d" % [where, MAX_LENGTH]
			)
			continue
		anim.fps = int(fps)
		anim.length = int(length)
		if not a.get("loop", true) is bool or not a.get("ease", false) is bool:
			problems.append("%s: loop and ease must be true or false" % where)
			continue
		anim.loop = bool(a.get("loop", true))
		anim.eased = bool(a.get("ease", false))
		var before := problems.size()
		_parse_keys(anim, a.get("keys", {}), where)
		_parse_anim_swaps(anim, a.get("swaps", {}), where)
		_parse_events(anim, a.get("events", []), where)
		if problems.size() == before:
			anims[anim.name] = anim


func _parse_keys(anim: Anim, raw: Variant, where: String) -> void:
	if not raw is Dictionary:
		problems.append("%s: keys must be an object of bone -> key list" % where)
		return
	for b: Variant in raw as Dictionary:
		var bone := StringName(str(b))
		if not bone_index.has(bone):
			problems.append("%s: keys name '%s', which is not a bone" % [where, bone])
			continue
		var list: Variant = raw[b]
		if not list is Array or (list as Array).is_empty():
			problems.append("%s: keys of '%s' must be a non-empty list" % [where, bone])
			continue
		var keys: Array[KeyFrame] = []
		var last := -1
		for k: Variant in list:
			var key := _key(k)
			if key == null:
				problems.append(
					"%s: a key of '%s' is not [frame, rotation, [dx, dy], scale]" % [where, bone]
				)
				keys.clear()
				break
			if key.frame < 0 or key.frame >= anim.length:
				problems.append(
					(
						"%s: key frame %d of '%s' is outside 0 to %d"
						% [where, key.frame, bone, anim.length - 1]
					)
				)
				keys.clear()
				break
			if key.frame <= last:
				problems.append("%s: key frames of '%s' must rise" % [where, bone])
				keys.clear()
				break
			last = key.frame
			keys.append(key)
		if not keys.is_empty():
			anim.keys[bone] = keys


func _key(k: Variant) -> KeyFrame:
	if not k is Array or (k as Array).size() != 4:
		return null
	if not _is_int(k[0]) or not _is_num(k[1]):
		return null
	var off: Variant = _vec(k[2])
	if off == null:
		return null
	var s: Variant = k[3]
	var sc := Vector2.ONE
	if _is_num(s):
		sc = Vector2(float(s), float(s))
	else:
		var v: Variant = _vec(s)
		if v == null:
			return null
		sc = v
	if absf(sc.x) < 0.0099 or absf(sc.y) < 0.0099 or absf(sc.x) > 8.0 or absf(sc.y) > 8.0:
		return null
	var key := KeyFrame.new()
	key.frame = int(k[0])
	key.rotation = float(k[1])
	key.offset = off
	key.scale = sc
	return key


func _parse_anim_swaps(anim: Anim, raw: Variant, where: String) -> void:
	if not raw is Dictionary:
		problems.append("%s: swaps must be an object of slot -> [[frame, name], ...]" % where)
		return
	for s: Variant in raw as Dictionary:
		var slot := StringName(str(s))
		if not slots.has(slot):
			problems.append("%s: swaps name '%s', which is not a swap slot" % [where, slot])
			continue
		var piece: Piece = slots[slot]
		var list: Variant = raw[s]
		if not list is Array or (list as Array).is_empty():
			problems.append("%s: swaps of '%s' must be a non-empty list" % [where, slot])
			continue
		var out: Array = []
		var last := -1
		for e: Variant in list:
			if not e is Array or (e as Array).size() != 2 or not _is_int(e[0]):
				problems.append("%s: a swap of '%s' is not [frame, name]" % [where, slot])
				out.clear()
				break
			var f := int(e[0])
			var name := StringName(str(e[1]))
			if f < 0 or f >= anim.length or f <= last:
				problems.append(
					(
						"%s: swap frames of '%s' must rise within 0 to %d"
						% [where, slot, anim.length - 1]
					)
				)
				out.clear()
				break
			if not piece.frames.has(name):
				problems.append(
					"%s: swap '%s' of slot '%s' is not one of its frames" % [where, name, slot]
				)
				out.clear()
				break
			last = f
			out.append([f, name])
		if not out.is_empty():
			anim.swaps[slot] = out


func _parse_events(anim: Anim, raw: Variant, where: String) -> void:
	if not raw is Array:
		problems.append("%s: events must be a list of [frame, name]" % where)
		return
	var re := RegEx.create_from_string(EVENT_PATTERN)
	for e: Variant in raw:
		if not e is Array or (e as Array).size() != 2 or not _is_int(e[0]):
			problems.append("%s: an event is not [frame, name]" % where)
			return
		var f := int(e[0])
		var name := str(e[1])
		if f < 0 or f >= anim.length:
			problems.append("%s: event frame %d is outside 0 to %d" % [where, f, anim.length - 1])
			return
		if re.search(name) == null:
			problems.append("%s: event '%s' is not hit, step, fx:<id> or sfx:<id>" % [where, name])
			return
		anim.events.append([f, StringName(name)])
	anim.events.sort_custom(func(a: Array, b: Array) -> bool: return int(a[0]) < int(b[0]))


## Contract gaps (planning/art-production.md): required bones per kind, face slots and
## mouth frames for speaking rigs, required anims, a special with a smear swap.
func _check_contract() -> void:
	var need: Array[StringName] = []
	if kind == &"humanoid":
		need = HUMANOID_BONES
	elif kind == &"baby":
		need = BABY_BONES
	for bone in need:
		if not bone_index.has(bone):
			problems.append("kind %s needs bone '%s'" % [kind, bone])
	if kind == &"baby":
		for side in ["l", "r"]:
			for limb in ["arm", "leg"]:
				var merged := bone_index.has(StringName("%s_%s" % [limb, side]))
				var split := (
					bone_index.has(StringName("%s_upper_%s" % [limb, side]))
					and bone_index.has(StringName("%s_lower_%s" % [limb, side]))
				)
				if not merged and not split:
					problems.append(
						(
							"kind baby needs bone '%s_%s' (or %s_upper_%s and %s_lower_%s)"
							% [limb, side, limb, side, limb, side]
						)
					)
	if slots.has(&"mouth"):
		var mouth: Piece = slots[&"mouth"]
		for f in MOUTH_FRAMES:
			if not mouth.frames.has(f):
				problems.append("swap slot 'mouth' needs frame '%s' for lip-sync" % f)
		for s in FACE_SLOTS:
			if not slots.has(s):
				gaps.append("a speaking rig needs swap slot '%s'" % s)
	# A boss or creature fights, it does not walk the house: `battle_idle` is its idle.
	if not anims.has(&"idle") and not anims.has(&"battle_idle"):
		problems.append("needs an 'idle' or 'battle_idle' anim")
	var wanted: Array[StringName] = []
	wanted.append_array(OVERWORLD_ANIMS)
	wanted.append_array(BATTLE_ANIMS)
	if kind == &"boss":
		wanted.append_array(BOSS_ANIMS)
	for a in wanted:
		if not anims.has(a):
			gaps.append("missing anim '%s'" % a)
	var special := false
	for a: StringName in anims:
		if String(a).begins_with("special") and not (anims[a] as Anim).swaps.is_empty():
			for s: StringName in (anims[a] as Anim).swaps:
				if String(s).begins_with("smear"):
					special = true
	if not special:
		gaps.append("needs a 'special*' anim with a smear swap")


func _image_ok(path: String, pivot: Vector2, where: String) -> bool:
	var problem := _image_problem(path, pivot)
	if not problem.is_empty():
		problems.append("%s: %s" % [where, problem])
	return problem.is_empty()


## What is wrong with a part or swap PNG, or "".
static func _image_problem(path: String, pivot: Vector2) -> String:
	if not path.to_lower().ends_with(".png"):
		return "%s is not a PNG" % path
	var raw := FileAccess.file_exists(path)
	if not raw and not ResourceLoader.exists(path):
		return "file %s not found" % path
	var size := Vector2i.ZERO
	var bytes := FileAccess.get_file_as_bytes(path).size() if raw else 0
	if raw:
		size = HllRigLibrary.image_size(path)
	else:
		# An exported build ships only the imported texture.
		var tex := HllRigLibrary.texture(path)
		size = Vector2i(tex.get_size()) if tex != null else Vector2i.ZERO
	var out := ""
	if bytes >= MAX_FILE_BYTES:
		out = "%s is %d bytes, at least 1 MiB" % [path, bytes]
	elif size == Vector2i.ZERO:
		out = "%s is not a readable PNG" % path
	elif size.x > MAX_PART_WIDTH:
		out = "%s is %d px wide, over %d" % [path, size.x, MAX_PART_WIDTH]
	elif (
		(size.x > EMPTY_FRAME_PX or size.y > EMPTY_FRAME_PX)
		and (pivot.x < 0.0 or pivot.y < 0.0 or pivot.x > size.x or pivot.y > size.y)
	):
		out = ("pivot (%d, %d) is outside the %dx%d image" % [pivot.x, pivot.y, size.x, size.y])
	return out


## The res:// path of a file named relative to the rig folder, or "" when it escapes it.
func _resolve(rel: String) -> String:
	if (
		rel.is_empty()
		or rel.is_absolute_path()
		or rel.contains("..")
		or rel.contains("\\")
		or rel.contains(":")
	):
		return ""
	return dir.path_join(rel)


static func _id_ok(text: String) -> bool:
	return RegEx.create_from_string(ID_PATTERN).search(text) != null


static func _is_num(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v))


## JSON numbers arrive as floats; a whole float counts as an int.
static func _is_int(v: Variant) -> bool:
	if v is int:
		return true
	return v is float and is_finite(v) and float(v) == floorf(v)


static func _vec(v: Variant) -> Variant:
	if not v is Array or (v as Array).size() != 2:
		return null
	if not _is_num(v[0]) or not _is_num(v[1]):
		return null
	return Vector2(float(v[0]), float(v[1]))
