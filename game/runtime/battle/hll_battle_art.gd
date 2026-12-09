class_name HllBattleArt
extends RefCounted
## Which rig draws an enemy, and the paths and draw helpers for the battle stage and UI art.
## Characters are rigs (HllRig); stages and UI are PNGs loaded by HllHouseArt.

const NIGHT_DIR: String = "res://assets/environments/night/"
const CHAR_DIR: String = "res://assets/characters/"
const UI_DIR: String = "res://assets/ui/"

const STAGES: Dictionary = {
	&"sock_monster": &"battle_nursery",
	&"dust_bunny_king": &"battle_nursery",
	&"haunted_mobile": &"battle_hallway",
	&"closet_shadow": &"battle_closet",
}
## Lane order matches HllNoteHighway: left, down, up, right.
const DIRS: Array[String] = ["left", "down", "up", "right"]
## Grade order matches HllRhythmJudge.Grade: miss, ok, good, perfect.
const GRADES: Array[String] = ["miss", "ok", "good", "perfect"]
## Rigs that stand in for an enemy id with no rig of its own (the hand-made enemy of the demo).
const RIG_STAND_INS: Dictionary = {&"sock_monster": &"mismatched_sock_monster"}
## Stand-ins by look for an enemy whose id has no rig: the closest boss rig.
const LOOK_RIGS: Dictionary = {
	&"sock": &"mismatched_sock_monster",
	&"dust_queen": &"dust_bunny_queen",
	&"mobile": &"haunted_mobile",
}
const DEFAULT_RIG: StringName = &"closet_shadow"


## The rig id `enemy` is drawn with: its own rig, the minion rig for a generated minion (its
## `parts` pick the frames), else the stand-in of its look.
static func enemy_art(enemy: HllEnemy) -> StringName:
	if enemy == null:
		return DEFAULT_RIG
	if HllRigLibrary.rig(enemy.id) != null:
		return enemy.id
	if RIG_STAND_INS.has(enemy.id):
		return RIG_STAND_INS[enemy.id]
	if enemy.parts.size() == HllMinionRig.SLOTS.size():
		return HllMinionRig.RIG_ID
	return LOOK_RIGS.get(enemy.look, DEFAULT_RIG)


## The id of the stage `enemy_id` fights on: its own layered stage (a boss has one, D301), else
## the shared stage of its kind.
static func stage_id(enemy_id: StringName) -> StringName:
	if HllStageArt.has_stage(enemy_id):
		return enemy_id
	return STAGES.get(enemy_id, &"battle_nursery")


static func stage_path(enemy_id: StringName) -> String:
	return NIGHT_DIR + "%s.png" % STAGES.get(enemy_id, &"battle_nursery")


static func ui_path(art: String) -> String:
	return UI_DIR + "%s.png" % art


## The texture for `path` where one layout pixel is `art_scale` on-screen pixels.
static func tex(path: String, art_scale: float) -> Texture2D:
	return HllHouseArt.texture(path, art_scale)


## Draws `path` centered on `at`, `size` on-screen pixels wide. `natural` is the
## art's layout width and height, so the texture is only made once, at 2x.
static func draw_centered(
	canvas: CanvasItem,
	path: String,
	natural: Vector2,
	at: Vector2,
	size: float,
	mod: Color = Color.WHITE
) -> void:
	var art_scale := size / natural.x
	var texture := tex(path, art_scale)
	var dim := natural * art_scale
	canvas.draw_texture_rect(texture, Rect2(at - dim * 0.5, dim), false, mod)


## Draws an outlined, centered line of text, shrunk until it fits `max_width`.
static func draw_fit_text(
	canvas: CanvasItem,
	font: Font,
	center: Vector2,
	text: String,
	size: int,
	max_width: float,
	color: Color,
	outline: int = 4
) -> void:
	var s := size
	while s > 8 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, s).x > max_width:
		s -= 1
	var at := Vector2(center.x - max_width * 0.5, center.y)
	canvas.draw_string_outline(
		font, at, text, HORIZONTAL_ALIGNMENT_CENTER, max_width, s, outline, Palette.INK
	)
	canvas.draw_string(font, at, text, HORIZONTAL_ALIGNMENT_CENTER, max_width, s, color)
