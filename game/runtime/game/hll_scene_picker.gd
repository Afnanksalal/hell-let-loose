class_name HllScenePicker
extends RefCounted
## The scenes the party may pick with a "Make it Happen" token (D242): the storylets of a phase
## a token can steer (day and dawn) that the party has already played, whose conditions hold
## now, and that may be told again. A scene nobody has met is never listed and is refused when
## asked for, so the list can not show a branch the party has not discovered.
##
## The same picker serves both sides: the host's social state asks `allows` before it takes a
## token (`HllSocialState.storylet_ok`), and every peer's memory box lists `scenes` from the
## campaign it knows (a client's copy is replicated, journal included).

## The phases a storylet may be forced in (the phases the spend allows).
const PHASES: Array[Phase.Id] = [Phase.Id.DAY, Phase.Id.DAWN]
const MAX_TEXT: int = 56

## `func() -> CampaignState`: the campaign as this peer knows it.
var campaign_of: Callable
var selector: HllStorySelector

var _brackets: RegEx = RegEx.create_from_string("\\[[^\\]]*\\]")


func _init(p_campaign_of: Callable, p_selector: HllStorySelector = null) -> void:
	campaign_of = p_campaign_of
	selector = (
		p_selector if p_selector != null else HllStorySelector.from_registry(HllContent.shared())
	)


## The ids of the scenes that may be picked now, in id order.
func offers() -> Array[StringName]:
	var out: Array[StringName] = []
	var state := _state()
	if state == null:
		return out
	for phase in PHASES:
		for storylet in selector.eligible(state, phase):
			if selector.has_fired(state, storylet.id):
				out.append(storylet.id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	return out


## True when `id` is a scene that may be picked now.
func allows(id: StringName) -> bool:
	return offers().has(id)


## The scenes for a screen, at most `limit`: [{id, text}], the text a short line of the scene.
func scenes(limit: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var state := _state()
	for id in offers():
		if out.size() >= limit:
			break
		var storylet := selector.find(id)
		var line := _brackets.sub(storylet.render_text(state), "", true).strip_edges()
		line = line.split("\n")[0].strip_edges()
		if line.length() > MAX_TEXT:
			line = line.left(MAX_TEXT - 3) + "..."
		out.append({"id": id, "text": line if not line.is_empty() else String(id)})
	return out


func _state() -> CampaignState:
	return campaign_of.call() as CampaignState if campaign_of.is_valid() else null
