class_name HllSceneActivities
extends RefCounted
## Which scenes of the game count as which daily activities (D204). A household verb counts by
## itself (`HllEffectActivity.verb`). The activities with no verb are served by a scene: the
## kitchen serves the mashed peas, the hall has the muddy boots, a story choice can end in a
## bath, a battle move can end in a burp. A scene is named by a key, and `HllHouseholdEngine.
## note_scene` counts its activities once a day for each baby.
##
## Keys: `room_<room>` when a baby walks into a room, `story_<storylet id>` when a storylet is
## settled and `move_<move id>` when the battle accepts a baby's move.

const ROOM: String = "room_"
const STORY: String = "story_"
const MOVE: String = "move_"

const TABLE: Dictionary = {
	&"room_kitchen": [&"ate_mashed_peas"],
	&"room_hall": [&"played_in_mud"],
	&"story_day_dog_tea_party": [&"drank_water"],
	&"story_ep1_sunset_lights_out": [&"took_bath"],
	&"story_bed_lullaby": [&"burped"],
	&"move_spit_up_splash": [&"burped"],
	&"move_teething_chomp": [&"teething_gnaw"],
	&"move_rattle_rush": [&"chewed_toy"],
	&"move_diaper_bomb": [&"splashed_water"],
}


## The activities a scene counts, or none for a scene that counts for nothing.
static func activities_for(key: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: Variant in TABLE.get(key, []):
		out.append(StringName(id))
	return out


## Problems with the table: an activity the catalogue does not know, or one a verb already
## counts (a scene would count it twice).
static func problems(catalogue: HllEffectsCatalogue) -> Array[String]:
	var out: Array[String] = []
	for key: StringName in TABLE:
		for id in activities_for(key):
			var def := catalogue.activity(id)
			if def == null:
				out.append("scene '%s' counts unknown activity '%s'" % [key, id])
			elif def.verb != &"":
				out.append(
					"scene '%s' counts '%s', which the verb '%s' counts" % [key, id, def.verb]
				)
	return out
