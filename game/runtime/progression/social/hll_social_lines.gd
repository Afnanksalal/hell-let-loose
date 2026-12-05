class_name HllSocialLines
extends RefCounted
## Builds the feedback lines from parts (game/data/social/texts.json). A line is one template
## with every slot filled from its parts, so one situation gives many different lines. The
## pick is seeded, and the lines already shown for a situation are remembered (saved with the
## campaign) so the same line does not come back until every combination has been shown, or
## until the memory of that situation is full.

const SAVE_VERSION: int = 1
const MAX_SITUATIONS: int = 64

var data: HllSocialData
## situation -> the codes of the lines shown lately, oldest first.
var seen: Dictionary = {}


func _init(p_data: HllSocialData) -> void:
	data = p_data


## One line for a situation. `args` fill the situation's {arguments}. The same seed, salt and
## memory always give the same line.
func line(situation: StringName, args: Dictionary, seed_value: int, salt: String) -> String:
	var spec := _situation(situation)
	if spec.is_empty():
		return ""
	var total := combinations(situation)
	var shown: Array = seen.get(situation, [])
	var start := HllSocialRoll.pick(seed_value, "%s|%s" % [situation, salt], total)
	var code := _first_unseen(start, total, shown)
	if code < 0:
		shown = []
		code = start
	shown.append(code)
	var keep := int(data.lines["seen_per_situation"])
	while shown.size() > keep:
		shown.pop_front()
	if seen.size() < MAX_SITUATIONS or seen.has(situation):
		seen[situation] = shown
	return render(situation, code, args)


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


func forget() -> void:
	seen.clear()


func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for situation: Variant in seen:
		out[String(situation)] = (seen[situation] as Array).duplicate()
	return {"version": SAVE_VERSION, "seen": out}


## Rebuilds the memory from a dictionary that passed `schema`. Codes a situation cannot make
## are dropped.
func load_dict(raw: Dictionary) -> void:
	seen.clear()
	for situation: String in raw["seen"]:
		var id := StringName(situation)
		var total := combinations(id)
		var kept: Array = []
		for code: Variant in raw["seen"][situation]:
			if int(code) >= 0 and int(code) < total:
				kept.append(int(code))
		if not kept.is_empty():
			seen[id] = kept


static func schema() -> Dictionary:
	return {
		"type": "dict",
		"strict": true,
		"required": ["seen"],
		"fields":
		{
			"version": {"type": "int", "min": 0, "max": 1000},
			"seen":
			{
				"type": "dict",
				"max": MAX_SITUATIONS,
				"key_max": 64,
				"values":
				{
					"type": "array",
					"max": 256,
					"items": {"type": "int", "min": 0, "max": 1000000},
				},
			},
		},
	}


static func empty_dict() -> Dictionary:
	return {"version": SAVE_VERSION, "seen": {}}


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


func _first_unseen(start: int, total: int, shown: Array) -> int:
	if shown.size() >= total:
		return -1
	for step in total:
		var code := (start + step) % total
		if not shown.has(code):
			return code
	return -1
