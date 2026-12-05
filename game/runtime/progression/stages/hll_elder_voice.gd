class_name HllElderVoice
extends RefCounted
## What a grown-up of the past generation says (D154). A line is built from an opener, a body
## and a closer of the elder's dominant trait, with the verb the elder was known for filled in,
## so the same elder can say many different lines and each fits who they were.
##
## While an elder is present they may speak `lines_per_day` lines a day; that number falls with
## their presence and is zero once they have faded. A line already told is not told again until
## every combination for that elder has been used. An echo (`echo_line`) is a line the world
## says about the elder, not the elder: it is available at any presence, including none, so a
## faded elder is remembered in the house and the street.
## Everything is a function of the seed, the elder, the day and what was already told.


## The lines `elder` speaks on `day`, fewer as they fade; marks each as told in `book`.
static func lines_for_day(
	elder: HllElder,
	book: HllStageBook,
	config: HllElderConfig,
	catalogue: HllStageCatalogue,
	seed_value: int,
	day: int,
	locale: HllLocale = null
) -> Array[String]:
	var out: Array[String] = []
	var wanted := elder.lines_per_day(config)
	for n in wanted:
		var line := _next_line(elder, book, config, catalogue, seed_value, day, n, locale)
		if line.is_empty():
			break
		out.append(line)
	return out


## A line the world says about a past elder, whatever their presence.
static func echo_line(
	elder: HllElder, config: HllElderConfig, seed_value: int, day: int, locale: HllLocale = null
) -> String:
	var trait_id := elder.dominant_trait()
	var list: Array = config.echoes.get(trait_id, [])
	if list.is_empty():
		return ""
	var pick := absi(("%d:%s:%d:echo" % [seed_value, elder.id, day]).hash()) % list.size()
	var source := String(list[pick])
	var text := _locale(locale).text(HllElderConfig.echo_key(trait_id, pick), source)
	return text.replace("{name}", elder.display_name())


## How many different lines an elder could say, for the pool-size checks.
static func pool_size(elder: HllElder, config: HllElderConfig) -> int:
	var parts: Dictionary = config.voice.get(elder.dominant_trait(), {})
	if parts.is_empty():
		return 0
	return (
		(parts["openers"] as Array).size()
		* (parts["bodies"] as Array).size()
		* (parts["closers"] as Array).size()
		* maxi(elder.known_for.size(), 1)
	)


static func _next_line(
	elder: HllElder,
	book: HllStageBook,
	config: HllElderConfig,
	catalogue: HllStageCatalogue,
	seed_value: int,
	day: int,
	n: int,
	locale: HllLocale
) -> String:
	var trait_id := elder.dominant_trait()
	var parts: Dictionary = config.voice.get(trait_id, {})
	var total := pool_size(elder, config)
	if total == 0 or elder.known_for.is_empty():
		return ""
	var prefix := "elder_line:%s:" % elder.id
	var start := absi(("%d:%s:%d:%d" % [seed_value, elder.id, day, n]).hash()) % total
	var chosen := -1
	for step in total:
		var index := (start + step) % total
		if not book.has_seen(prefix + str(index)):
			chosen = index
			break
	if chosen < 0:
		for key: String in book.seen.keys():
			if key.begins_with(prefix):
				book.seen.erase(key)
		chosen = start
	book.mark_seen(prefix + str(chosen), day)
	return _compose(elder, parts, trait_id, chosen, catalogue, locale)


static func _compose(
	elder: HllElder,
	parts: Dictionary,
	trait_id: StringName,
	index: int,
	catalogue: HllStageCatalogue,
	locale: HllLocale
) -> String:
	var openers: Array = parts["openers"]
	var bodies: Array = parts["bodies"]
	var closers: Array = parts["closers"]
	var verbs := maxi(elder.known_for.size(), 1)
	var verb: StringName = elder.known_for[index % verbs]
	var rest := _div(index, verbs)
	var closer := rest % closers.size()
	rest = _div(rest, closers.size())
	var body := rest % bodies.size()
	var opener := _div(rest, bodies.size())
	var texts := _locale(locale)
	var opening := texts.text(HllElderConfig.voice_key(trait_id, "opener", opener), openers[opener])
	var middle := texts.text(HllElderConfig.voice_key(trait_id, "body", body), bodies[body])
	var closing := texts.text(HllElderConfig.voice_key(trait_id, "closer", closer), closers[closer])
	var label := catalogue.verb_label(verb, texts)
	if not middle.begins_with("{verb}"):
		label = label.to_lower()
	return "%s %s %s" % [opening, middle.replace("{verb}", label), closing]


static func _div(a: int, b: int) -> int:
	return floori(float(a) / float(b))


static func _locale(locale: HllLocale) -> HllLocale:
	return locale if locale != null else HllContent.locale()
