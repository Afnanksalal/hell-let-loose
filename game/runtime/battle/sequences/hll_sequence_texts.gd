class_name HllSequenceTexts
extends RefCounted
## The words of the fight sequences, by localization key. `HllContent.ui_texts` adds them
## to the base-language catalogue, so the smoke test checks every key.

const TEXTS: Dictionary = {
	"sequence.rhythm.name": "Lullaby Lanes",
	"sequence.rhythm.hint":
	"Hit each arrow as it lands on the beat. Take turns if there are friends.",
	"sequence.mash.name": "Binky Tug-of-War",
	"sequence.mash.hint": "Mash the button and out-pull whatever has the other end of the binky.",
	"sequence.mash.prompt": "PULL!",
	"sequence.throw.name": "Diaper Toss",
	"sequence.throw.hint": "Slide the aim, then fling. Ghosts get hit. Sleeping cats get grumpy.",
	"sequence.dodge.name": "Dodge the Drip",
	"sequence.dodge.hint": "Step between the lanes. Whatever falls is probably sticky.",
	"sequence.needle.name": "Stop the Squeak",
	"sequence.needle.hint": "Stop the needle in the green. The squeaky toy is judging you.",
	"sequence.simon.name": "Mobile Memory",
	"sequence.simon.hint": "Watch the mobile light up, then copy it. With a team, take turns.",
	"sequence.simon.show": "Watch the mobile...",
	"sequence.simon.repeat": "Your turn!",
	"sequence.chord.name": "Team Squish",
	"sequence.chord.hint": "Press your buttons at the very same moment. Squish together.",
	"sequence.crawl.name": "Crawl Race",
	"sequence.crawl.hint": "Alternate your knees. The same knee twice is a faceplant.",
	"sequence.ready": "Get ready!",
	"sequence.result.perfect": "PERFECT!",
	"sequence.result.good": "Nice!",
	"sequence.result.ok": "Not bad.",
	"sequence.result.miss": "Oof.",
}


## The text for `key` in the base language, or the key itself when it is unknown.
static func text(key: String) -> String:
	return String(TEXTS.get(key, key))


## The result word for a score.
static func result_key(score: float) -> String:
	if score >= HllSequenceReplay.CRIT_SCORE:
		return "sequence.result.perfect"
	if score >= 0.65:
		return "sequence.result.good"
	if score >= 0.3:
		return "sequence.result.ok"
	return "sequence.result.miss"
