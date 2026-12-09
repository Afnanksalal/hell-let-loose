class_name HllBattleArt
extends RefCounted
## Paths and draw helpers for the battle SVG art. Textures are rasterised at
## twice their on-screen size by HllHouseArt, so they stay crisp at 1080p.

const NIGHT_DIR: String = "res://assets/environments/night/"
const FX_DIR: String = NIGHT_DIR + "fx/"
const CHAR_DIR: String = "res://assets/characters/"
const ENEMY_DIR: String = CHAR_DIR + "enemies/"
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
const BABY_POSES: Array[StringName] = [&"idle", &"attack", &"hurt", &"victory", &"ko"]
const ENEMY_POSES: Array[StringName] = [&"idle", &"attack", &"hurt", &"defeated"]
## Battle baby canvas: 320 x 320 with the feet at the bottom center.
const BABY_CANVAS: float = 320.0
const BABY_FEET: Vector2 = Vector2(160.0, 307.0)
## Enemy canvas: 440 x 440 with the feet (or the mobile's hook ring) on the center line.
const ENEMY_CANVAS: float = 440.0
const ENEMY_FEET: Vector2 = Vector2(220.0, 425.0)
const ENEMY_HOOK: Vector2 = Vector2(220.0, 24.0)

## Stand-ins for the enemies of the boss layer, which have no art of their own yet: each is
## drawn with the art of the enemy that looks closest (D204). Art stays swappable: a boss that
## gets files named after its id is drawn with them.
const LOOK_ART: Dictionary = {
	&"sock": &"sock_monster",
	&"dust_queen": &"dust_bunny_king",
	&"mobile": &"haunted_mobile",
}
const DEFAULT_ART: StringName = &"closet_shadow"


## The art id `enemy` is drawn with: its own when its files exist, else the stand-in of its look.
static func enemy_art(enemy: HllEnemy) -> StringName:
	if enemy == null:
		return DEFAULT_ART
	var own := enemy_path(enemy.id, &"idle")
	if FileAccess.file_exists(own) or ResourceLoader.exists(own):
		return enemy.id
	return LOOK_ART.get(enemy.look, DEFAULT_ART)


## The id of the stage `enemy_id` fights on: its own layered stage (a boss has one, D301), else
## the shared stage of its kind.
static func stage_id(enemy_id: StringName) -> StringName:
	if HllStageArt.has_stage(enemy_id):
		return enemy_id
	return STAGES.get(enemy_id, &"battle_nursery")


static func stage_path(enemy_id: StringName) -> String:
	return NIGHT_DIR + "%s.svg" % STAGES.get(enemy_id, &"battle_nursery")


static func baby_path(layer: String, pose: StringName) -> String:
	var infix := "" if layer == "body" else "%s_" % layer
	return CHAR_DIR + "battle_baby_%s%s.svg" % [infix, pose]


static func enemy_path(enemy_id: StringName, pose: StringName) -> String:
	return ENEMY_DIR + "%s_%s.svg" % [enemy_id, pose]


static func fx_path(art: StringName) -> String:
	return FX_DIR + "%s.svg" % art


static func ui_path(art: String) -> String:
	return UI_DIR + "%s.svg" % art


## The texture for `path` where one svg unit is `art_scale` on-screen pixels.
static func tex(path: String, art_scale: float) -> Texture2D:
	return HllHouseArt.texture(path, art_scale)


## Draws `path` centered on `at`, `size` on-screen pixels wide. `natural` is the
## svg's own width and height, so the file is only rasterised once, at 2x.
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
