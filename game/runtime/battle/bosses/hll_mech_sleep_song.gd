class_name HllMechSleepSong
extends HllBossMechanic
## Lullaby Banshee. Her song grows one verse each round the party stays quiet. At the
## last verse she sings everyone drowsy. A team combo is a loud duet that rewinds the
## song, and a staggered surge stops it for good.

const LULLABY_TAG: StringName = &"lullaby"
const DROWSY: StringName = &"drowsy"

var _verse: int = 0


func id() -> StringName:
	return &"sleep_song"


func validate(def: HllBossDef) -> Array[String]:
	var out := HllBossMechanic.missing_statuses(def, [DROWSY])
	out.append_array(HllBossMechanic.missing_tag(def, LULLABY_TAG))
	out.append_array(HllBossMechanic.missing_params(def, [&"verse_max"]))
	if not def.lines.has("verse_hint"):
		out.append("mechanic needs the line 'verse_hint'")
	return out


func on_start(_ctx: HllBossBattle) -> void:
	_verse = 0


func on_exposed(ctx: HllBossBattle) -> void:
	_verse = 0
	ctx.record(&"song_broken", &"", 0)


func on_round_end(ctx: HllBossBattle, events: Array[Dictionary]) -> void:
	var last := _max(ctx)
	if not HllBossMechanic.events_of(events, &"surge").is_empty():
		for id in ctx.living_party():
			ctx.add_status(id, DROWSY)
		_verse = 0
		ctx.record(&"lullaby_sung", &"", 0)
	elif not HllBossMechanic.events_of(events, &"enemy_staggered").is_empty():
		_verse = 0
		ctx.record(&"song_stopped", &"", 0)
	elif not HllBossMechanic.events_of(events, &"combo").is_empty():
		_verse = maxi(0, _verse - 2)
	else:
		_verse = mini(last, _verse + 1)


func force(ctx: HllBossBattle, candidates: Array[HllBossMove]) -> HllBossMove:
	if _verse >= _max(ctx) and not ctx.is_exposed():
		return HllBossMechanic.tagged(candidates, LULLABY_TAG)
	return null


func filter(_ctx: HllBossBattle, candidates: Array[HllBossMove]) -> Array[HllBossMove]:
	return HllBossMechanic.untagged(candidates, LULLABY_TAG)


func resolve(ctx: HllBossBattle, choice: HllBossMove) -> HllBossPlan:
	var plan := ctx.plan_for(choice)
	var hint := HllBossData.fill_named(
		ctx.line(&"verse_hint"), {"verse": "%d/%d" % [_verse, _max(ctx)]}
	)
	plan.label = "%s %s" % [plan.label, hint]
	return plan


func state() -> Dictionary:
	return {"verse": _verse}


func _max(ctx: HllBossBattle) -> int:
	return maxi(2, int(ctx.param(&"verse_max", 3.0)))
