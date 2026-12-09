class_name HllStoryText
extends RefCounted
## What the story bubble says for an offered storylet: the storylet's text, the narrator's
## echo and one remark from the speaker of the beat (see HllVariety).


## {"text": bubble text, "echo": the narrator's line or "", "portrait": the speaker,
## "labels": the visible choice labels, "voice": the parts to speak in order, each
## {"text", "speaker", "tone"?} for HllVoice.speak_plan}. `offer` is the host's offer.
static func compose(
	storylet: HllStorylet, offer: Dictionary, campaign: CampaignState, variety: HllVariety
) -> Dictionary:
	var text := storylet.render_text(campaign)
	var voice: Array[Dictionary] = [{"text": text, "speaker": &"narrator"}]
	var cues: Array = offer.get("cues", [])
	var echo := (
		"\n".join(cues)
		if not cues.is_empty()
		else HllNarrator.narrate(campaign, storylet.phase, variety)
	)
	if echo != "":
		text += "\n\n[i]%s[/i]" % echo
		voice.append({"text": echo, "speaker": &"narrator"})
	var portrait := HllStoryFront.speaker_for(storylet)
	var aside := variety.compose(
		variety.ambient_speaker(storylet.phase, campaign, portrait), storylet.phase, campaign
	)
	if aside != null:
		text += "\n\n[b]%s:[/b] %s" % [aside.label, aside.text]
		voice.append({"text": aside.text, "speaker": aside.speaker, "tone": aside.tone})
	var labels: Array[String] = []
	for index: Variant in offer.get("choices", []):
		labels.append(String(storylet.choices[int(index)].get("label", "...")))
	return {"text": text, "echo": echo, "portrait": portrait, "labels": labels, "voice": voice}
