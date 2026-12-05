class_name HllStageParty
extends RefCounted
## What a party of friends at different life stages plays (D157). It builds on HllMixedParty
## (scene for the youngest, peers at full power, mentors scaled down) and adds the stage
## content that follows from it:
##   - threats, fight styles and household rules are those of the scene stage, so the youngest
##     is never faced with a threat meant for an older stage and nobody is shut out;
##   - every member can use the scene stage's verbs; a peer also keeps the verbs of their own
##     stage, a mentor plays down to the scene and keeps only the scene verbs;
##   - the grown-up elders of the past generation who are still present can be asked for help
##     (`elder_help`); they are not party members and never count toward the party limit.
## Every member keeps their own stage. The result is pure: the same stages and data give the
## same party, and an empty, oversized or out-of-range party is refused with no members.

var party: HllMixedParty = null
var scene: HllStageProfile = null
## actor -> {"stage": StringName, "role": StringName, "power_scale": float,
## "assist_bonus": float, "verbs": Array[StringName]}
var members: Dictionary = {}


func ok() -> bool:
	return party != null and party.ok() and scene != null


static func resolve(
	catalogue: HllStageCatalogue, rules: HllAgeRules, stages: Dictionary
) -> HllStageParty:
	var out := HllStageParty.new()
	if not catalogue.is_valid() or catalogue.count() != rules.stage_count():
		out.party = HllMixedParty.new()
		out.party.status = HllMixedParty.Status.BAD_STAGE
		return out
	out.party = HllMixedParty.resolve(rules, stages)
	if not out.party.ok():
		return out
	out.scene = catalogue.at(out.party.scene_stage)
	var scene_verbs := out.scene.verb_ids()
	for actor: Variant in out.party.members:
		var base: Dictionary = out.party.members[actor]
		var own := catalogue.at(int(stages[actor]))
		var verbs: Array[StringName] = scene_verbs.duplicate()
		if base["role"] == &"peer":
			for verb in own.verb_ids():
				if not verbs.has(verb):
					verbs.append(verb)
		out.members[actor] = {
			"stage": own.id,
			"role": base["role"],
			"power_scale": base["power_scale"],
			"assist_bonus": base["assist_bonus"],
			"verbs": verbs,
		}
	return out


func can_use(actor: StringName, verb_id: StringName) -> bool:
	return members.has(actor) and ((members[actor] as Dictionary)["verbs"] as Array).has(verb_id)


## Threat ids the party may meet: the scene stage's.
func threats() -> Array[StringName]:
	return scene.threat_ids() if scene != null else []


## Fight style ids the party may be given: the scene stage's.
func fight_styles() -> Array[StringName]:
	return scene.fight_style_ids() if scene != null else []


## The help of the present elders, each in 0..1, sorted by elder id. A faded elder gives none
## and is not listed.
static func elder_help(book: HllStageBook, config: HllElderConfig) -> Dictionary:
	var out: Dictionary = {}
	for elder in book.active_elders(config):
		out[elder.id] = elder.help(config)
	return out
