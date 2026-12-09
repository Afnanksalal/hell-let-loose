class_name HllPortraits
extends RefCounted
## Dialogue and story-bubble portraits (PNG): `portraits/grownups/<char>_<mood>.png` for the
## cast and `portraits/babies/<age>/<mood>.png` for the babies.

const DIR: String = "res://assets/characters/portraits/"
const GROWNUP_MOODS: Array[StringName] = [
	&"neutral",
	&"happy",
	&"angry",
	&"gross",
	&"sleepy",
	&"surprised",
	&"suspicious",
	&"worried",
]
const BABY_MOODS: Array[StringName] = [
	&"happy", &"sneaky", &"scared", &"determined", &"hurt", &"victory"
]
## Story speaker id -> the cast member whose portrait it shows.
const SPEAKER_CAST: Dictionary = {&"parent": &"mom", &"dog": &"biscuit"}

## The age stage whose baby portraits show (the game sets it with the scene stage).
static var baby_age: StringName = &"baby"


## A baby portrait of `mood` at `age` (the current `baby_age` by default), or null.
static func baby(mood: StringName, age: StringName = &"") -> Texture2D:
	var stage := age if age != &"" else baby_age
	if not HllRigLibrary.AGES.has(stage):
		stage = &"baby"
	var use := mood if BABY_MOODS.has(mood) else &"happy"
	return HllItemIcons.texture_at("%sbabies/%s/%s.png" % [DIR, stage, use])


## A cast portrait (`mom`, `neighbour_parrot`, `elder_soft` ...) in `mood`, falling back to its
## neutral face, or null when the character has none.
static func grownup(char_id: StringName, mood: StringName = &"neutral") -> Texture2D:
	var use := mood if GROWNUP_MOODS.has(mood) else &"neutral"
	var tex := HllItemIcons.texture_at("%sgrownups/%s_%s.png" % [DIR, char_id, use])
	if tex == null and use != &"neutral":
		tex = HllItemIcons.texture_at("%sgrownups/%s_neutral.png" % [DIR, char_id])
	return tex


## The portrait of a story speaker id: `baby_<mood>`, `parent`, `dog`, `narrator` or a cast id.
static func for_speaker(speaker: StringName) -> Texture2D:
	var id := String(speaker)
	if id.begins_with("baby_"):
		return baby(StringName(id.trim_prefix("baby_")))
	return grownup(SPEAKER_CAST.get(speaker, speaker))
