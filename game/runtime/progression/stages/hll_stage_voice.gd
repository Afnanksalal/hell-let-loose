class_name HllStageVoice
extends RefCounted
## The comedy of a stage, built from parts (D150). A line is an opener, an action and a twist
## from the stage's tone data, so each stage has its own voice (gross-out slapstick for a baby,
## deadpan for a teen) and a stage with 5 openers, 6 actions and 5 twists can tell 150 lines.
## The stage book remembers each line told, so a line is not repeated until the whole pool of
## the stage has been used. The result depends only on the seed, the day and what was told.


## One line for `profile` on `day`, marked as told in `book`. "" when the profile has no parts.
static func line(
	profile: HllStageProfile,
	book: HllStageBook,
	seed_value: int,
	day: int,
	n: int = 0,
	locale: HllLocale = null
) -> String:
	var total := pool_size(profile)
	if total == 0:
		return ""
	var prefix := "stage_line:%s:" % profile.id
	var start := absi(("%d:%s:%d:%d" % [seed_value, profile.id, day, n]).hash()) % total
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
	return _compose(profile, chosen, locale if locale != null else HllContent.locale())


static func pool_size(profile: HllStageProfile) -> int:
	return profile.openers.size() * profile.actions.size() * profile.twists.size()


static func _compose(profile: HllStageProfile, index: int, locale: HllLocale) -> String:
	var twist := index % profile.twists.size()
	var rest := floori(float(index) / float(profile.twists.size()))
	var action := rest % profile.actions.size()
	var opener := floori(float(rest) / float(profile.actions.size()))
	var parts: Array[String] = [
		locale.text(
			HllStageProfile.key(profile.id, "tone", "opener_%d" % opener, "text"),
			profile.openers[opener]
		),
		locale.text(
			HllStageProfile.key(profile.id, "tone", "action_%d" % action, "text"),
			profile.actions[action]
		),
		locale.text(
			HllStageProfile.key(profile.id, "tone", "twist_%d" % twist, "text"),
			profile.twists[twist]
		),
	]
	return " ".join(parts)
