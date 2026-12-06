class_name HllSocialLines
extends RefCounted
## Builds the feedback lines from parts (game/data/social/texts.json). A line is one template
## with every slot filled from its parts, so one situation gives many different lines. The
## pick is seeded, and what was shown is marked in the campaign's shared novelty history
## (HllNovelty, campaign section `variety`, D231), so the same line does not come back until
## every combination of its situation has been shown; then the stalest one comes first.

## The novelty kind of every feedback line. The key is "<situation>.<code>".
const NOVELTY_KIND: StringName = &"social_line"

var data: HllSocialData
## The shared history the lines are marked in.
var novelty: HllNovelty


func _init(p_data: HllSocialData, p_novelty: HllNovelty = null) -> void:
	data = p_data
	novelty = p_novelty if p_novelty != null else HllNovelty.new()


## One line for a situation. `args` fill the situation's {arguments}. The same seed, salt and
## history always give the same line.
func line(situation: StringName, args: Dictionary, seed_value: int, salt: String) -> String:
	var total := combinations(situation)
	if total <= 0:
		return ""
	var start := HllSocialRoll.pick(seed_value, "%s|%s" % [situation, salt], total)
	var code := pick_code(situation, start, total)
	novelty.mark(NOVELTY_KIND, key_of(situation, code))
	return render(situation, code, args)


## The code to show next, from `start` on: the first one never shown, else the stalest one
## (the highest novelty score; the first from `start` among equals).
func pick_code(situation: StringName, start: int, total: int) -> int:
	var best := start
	var best_score := -1.0
	for step in total:
		var code := (start + step) % total
		var key := key_of(situation, code)
		if novelty.seen_count(NOVELTY_KIND, key) == 0:
			return code
		var score := novelty.score(NOVELTY_KIND, key)
		if score > best_score:
			best_score = score
			best = code
	return best


## The novelty key of one line of a situation.
static func key_of(situation: StringName, code: int) -> String:
	return "%s.%d" % [situation, code]


## How many different lines a situation can give: for each template, every way to fill the
## slots it uses.
func combinations(situation: StringName) -> int:
	var spec := _situation(situation)
	if spec.is_empty():
		return 0
	var total := 0
	for template: String in spec["templates"]:
		total += _fills(spec, template)
	return total


## The line a code stands for, with the arguments filled in.
func render(situation: StringName, code: int, args: Dictionary) -> String:
	var spec := _situation(situation)
	if spec.is_empty() or code < 0 or code >= combinations(situation):
		return ""
	var rest := code
	var templates: Array = spec["templates"]
	for index in templates.size():
		var count := _fills(spec, templates[index])
		if rest >= count:
			rest -= count
			continue
		var fill: Dictionary = args.duplicate()
		for name: String in _slots_used(spec, templates[index]):
			var parts: Array = spec["slots"][name]
			var part := rest % parts.size()
			rest = int(rest / float(parts.size()))
			fill[name] = data.text("social.line.%s.%s.%d" % [situation, name, part])
		return HllSocialData.expand(data.text("social.line.%s.t%d" % [situation, index]), fill)
	return ""


func _situation(situation: StringName) -> Dictionary:
	var all: Dictionary = data.lines["situations"]
	return all.get(String(situation), {})


## The slots a template uses, sorted, so a code always means one line.
func _slots_used(spec: Dictionary, template: String) -> Array[String]:
	var out: Array[String] = []
	for name in HllSocialData.placeholders(template):
		if (spec["slots"] as Dictionary).has(name) and not out.has(name):
			out.append(name)
	out.sort()
	return out


## How many different fills one template has.
func _fills(spec: Dictionary, template: String) -> int:
	var count := 1
	for name in _slots_used(spec, template):
		count *= (spec["slots"][name] as Array).size()
	return count
