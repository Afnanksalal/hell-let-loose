class_name HllBattlePopups
extends RefCounted
## How the battle scene shows the engine's plain events: a popup over the target with a text,
## an offset, a colour and a size, and maybe a screen shake, a sound or an effect on the actor.
## Events that need more than a popup (a move, damage, a crit, a combo, a status) stay with
## HllBattle; every other shown event is a row here, so the scene only reads the table.

## event type -> {text, dy, color, size, shake?, sound?, fx?}. `text` may hold one `%d` for
## the event's amount. `fx` is &"hit" or &"heal" on the target.
const SIMPLE: Dictionary = {
	&"weakness": {"text": "Weak spot!", "dy": -30, "color": Palette.GOOD, "size": 26},
	&"mentor_help":
	{"text": "GROWN-UP HELP!", "dy": -60, "color": Palette.PERFECT, "size": 30, "sound": &"crit"},
	&"diaper_bomb":
	{
		"text": "DIAPER BOMB -%d",
		"dy": 0,
		"color": Palette.DAY_ACCENT,
		"size": 30,
		"shake": 0.5,
		"fx": &"hit",
	},
	&"elder_help": {"text": "+%d", "dy": 0, "color": Palette.GOOD, "size": 24},
	&"guarded": {"text": "Guarded", "dy": -10, "color": Palette.INK_SOFT, "size": 22},
	&"guard_broken":
	{"text": "GUARD BROKEN!", "dy": -70, "color": Palette.PERFECT, "size": 34, "shake": 0.8},
	&"guard_restored": {"text": "Guard is back", "dy": -70, "color": Palette.MISS, "size": 22},
	&"surge":
	{
		"text": "SURGE!",
		"dy": -40,
		"color": Palette.MISS,
		"size": 46,
		"shake": 1.0,
		"sound": &"damage"
	},
	&"surge_staggered": {"text": "STAGGERED!", "dy": -60, "color": Palette.GOOD, "size": 36},
	&"enemy_staggered": {"text": "STAGGERED!", "dy": -60, "color": Palette.GOOD, "size": 36},
	&"shockwave": {"text": "STAGGERED!", "dy": -60, "color": Palette.GOOD, "size": 36},
	&"revived":
	{
		"text": "BACK UP! +%d",
		"dy": 0,
		"color": Palette.GOOD,
		"size": 36,
		"sound": &"heal",
		"fx": &"heal",
	},
	&"calmed": {"text": "Calmed down", "dy": 0, "color": Palette.OK, "size": 26, "fx": &"heal"},
	&"status_resisted": {"text": "Resisted", "dy": -20, "color": Palette.OK, "size": 22},
	&"downed": {"text": "Down!", "dy": 0, "color": Palette.MISS, "size": 36},
	&"away": {"text": "Away", "dy": 0, "color": Palette.INK_SOFT, "size": 22},
	&"returned": {"text": "Back!", "dy": 0, "color": Palette.GOOD, "size": 22},
}


## The popup text of a SIMPLE row for `event`.
static func text_of(row: Dictionary, event: Dictionary) -> String:
	var text := String(row["text"])
	return text % int(event.get("amount", 0)) if text.contains("%d") else text


## The localized name of the combo an event names, or its id when the combo is unknown.
static func combo_label(locale: HllLocale, event: Dictionary) -> String:
	var combo := HllContent.shared().get_resource(HllContent.KIND_COMBO, event["ref"]) as HllCombo
	if combo == null:
		return String(event["ref"])
	var key := HllRegistry.loc_key(HllContent.KIND_COMBO, combo.id, "name")
	return locale.text(key, combo.display_name)


## The battle's short synthesized sounds, by id.
static func sounds() -> Dictionary:
	return {
		&"hit3": HllSynth.tone(1046.0, 0.14, 0.5, 5.0, 0.0, 0.5),
		&"hit2": HllSynth.tone(784.0, 0.12, 0.45, 6.0),
		&"hit1": HllSynth.tone(523.0, 0.1, 0.4, 7.0),
		&"miss": HllSynth.tone(140.0, 0.16, 0.5, 7.0, 0.35, -0.4),
		&"damage": HllSynth.tone(110.0, 0.22, 0.7, 6.0, 0.3, -0.5),
		&"heal": HllSynth.tone(660.0, 0.35, 0.4, 3.0, 0.0, 0.8),
		&"crit": HllSynth.tone(220.0, 0.4, 0.7, 3.5, 0.2, 1.5),
	}
