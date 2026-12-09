class_name HllBattleVoices
extends RefCounted
## What the people in a fight say: babies babble, the boss speaks its lines, a called mentor says
## its quote. The Voice autoload does the playing and the stage lip-syncs the same voice ids.


static func is_party(state: Dictionary, id: StringName) -> bool:
	return state.get("actors", {}).has(id) and state["actors"][id]["side"] == &"party"


## The baby voice a party baby babbles with (the stage lip-syncs the same voice).
static func baby_voice(id: StringName) -> StringName:
	return HllVoice.baby_voice_for(hash(String(id)))


## A baby babbles `emotion`. `interrupt` false lets a line already playing finish.
static func babble(id: StringName, emotion: StringName, interrupt: bool = true) -> void:
	var voice := HllVoice.get_voice()
	if voice != null and (interrupt or not voice.is_speaking()):
		voice.babble(baby_voice(id), emotion, interrupt)


## The boss speaks a line it said: its own voice, or the generic boss voice.
static func boss(enemy: HllEnemy, text: String) -> void:
	var voice := HllVoice.get_voice()
	if voice != null and enemy != null:
		voice.speak_text(text, StringName("boss_%s" % enemy.id), "dramatic")


## A called mentor says its quote (else the answer) in its own voice.
static func mentor(locale: HllLocale, archetype: String, answer: String) -> void:
	var voice := HllVoice.get_voice()
	if voice == null:
		return
	var quote := locale.text("social.mentor.%s.quote" % archetype, "")
	var speaker := StringName("mentor_%s" % archetype)
	if voice.speak_text(quote if quote != "" else answer, speaker, "dry") == 0 and quote != "":
		voice.speak_text(answer, speaker, "dry")


## The first baby of the party cheers or cries when the fight is over.
static func celebrate(party: Array, won: bool) -> void:
	if not party.is_empty():
		babble(StringName(party[0]), &"victory" if won else &"cry", false)
