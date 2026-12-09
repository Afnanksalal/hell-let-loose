class_name HllFx
extends RefCounted
## Static game-feel helpers: squash and stretch, punch, shake, hit-stop,
## floating text and particle bursts. All are fire and forget.

const POP_FONT_SIZE := 44
const HIT_STOP_SCALE := 0.04

## Pixel sprite-sheet effects (assets/fx/<id>/, built by tools/genai/fx/effects.py).
## Players are pooled: a finished one stays parked, hidden and idle, under its last
## parent and is reused by the next play. At most `max_active` play at once; past that
## the oldest one-shot is cut short so a busy fight never piles up sprites.
const DEFAULT_MAX_ACTIVE := 24

## Battle event type -> effect on the event's target (see HllBattle._show_events).
const BATTLE_FX: Dictionary = {
	&"crit": &"hit_crit",
	&"combo": &"combo_burst",
	&"heal": &"heal_sparkle",
	&"tick_heal": &"heal_sparkle",
	&"tick_damage": &"hit_light",
	&"weakness": &"note_perfect",
	&"mentor_help": &"combo_burst",
	&"diaper_bomb": &"diaper_splat",
	&"elder_help": &"heal_sparkle",
	&"guarded": &"status_resist",
	&"guard_broken": &"guard_break",
	&"guard_restored": &"status_resist",
	&"surge": &"boss_telegraph",
	&"surge_staggered": &"ko_stars",
	&"enemy_staggered": &"ko_stars",
	&"shockwave": &"shockwave",
	&"revived": &"level_up",
	&"calmed": &"heart_pop",
	&"status_resisted": &"status_resist",
	&"downed": &"ko_burst",
	&"away": &"smoke_puff",
	&"returned": &"dust_puff",
	&"status_expired": &"smoke_puff",
}
## Damage at or above this many points shows the heavy hit instead of the light one.
const HEAVY_HIT := 12
## Status id -> its "applied" pop. A status without its own pop shows STATUS_FALLBACK.
const STATUS_FX: Dictionary = {
	&"sticky": &"status_sticky",
	&"sleepy": &"status_sleepy",
	&"hyped": &"status_hyped",
	&"spooked": &"status_spooked",
	&"cozy": &"status_cozy",
}
const STATUS_FALLBACK := &"note_good"
## Rhythm judgement (HllRhythmJudge.Grade) -> burst on the receptor.
const NOTE_FX: Array[StringName] = [&"note_miss", &"note_good", &"note_good", &"note_perfect"]
## House answer verb or event -> effect (see HllHousehold).
const HOUSE_FX: Dictionary = {
	&"eat": &"heart_pop",
	&"take": &"dust_puff",
	&"feed_dog": &"heart_pop",
	&"pet_dog": &"heart_pop",
	&"feed": &"milk_splash",
	&"hide": &"smoke_puff",
	&"unhide": &"smoke_puff",
	&"return_home": &"escape_glow",
	&"break_vase": &"hit_heavy",
	&"caught": &"sneak_alert",
	&"plop": &"dust_puff",
	&"cry": &"cry_tears",
	&"power_gained": &"unlock_key",
	&"tier": &"suspicion_question",
	&"suspicion": &"suspicion_question",
	&"escaped": &"escape_glow",
	&"step": &"footstep_puff",
	&"diaper_bomb": &"diaper_splat",
	&"toot": &"toot_cloud",
}

## Effect id -> the sound effect that plays with it (HllAudio.SFX_IDS), so the splat, the toot,
## the unlock and the crafting table are heard wherever they are seen.
const FX_SFX: Dictionary = {
	&"diaper_splat": &"diaper_splat",
	&"toot_cloud": &"toot",
	&"unlock_key": &"unlock",
	&"craft_success": &"craft_success",
	&"boss_telegraph": &"boss_telegraph",
	&"guard_break": &"boss_weak_open",
	&"cry_tears": &"baby_cry",
	&"heart_pop": &"baby_giggle",
}
## A move whose id holds one of these words drips drool.
const DROOL_WORDS: Array[String] = ["drool", "slobber", "spit", "dribble"]
## Where the boss telegraph flashes, above the enemy's feet.
const TELEGRAPH_OFFSET := Vector2(0, -230)
## A move whose id holds one of these words is a gas move and shows the toot cloud.
const GAS_WORDS: Array[String] = ["toot", "gas", "stink", "fart", "whiff"]
## Effects that sit on the floor, drawn under the actors.
const GROUND_FX: Array[StringName] = [&"footstep_puff", &"dust_puff"]
## Effects played by name outside the tables above (results card, life table, KO).
const EXTRA_FX: Array[StringName] = [
	STATUS_FALLBACK,
	&"hit_heavy",
	&"hit_light",
	&"confetti",
	&"level_up",
	&"craft_success",
	&"unlock_key",
	&"ko_stars",
	&"drool_drip",
	&"sugar_rush",
	&"sweat_drops",
]

static var max_active: int = DEFAULT_MAX_ACTIVE
static var _sheets: Dictionary = {}
static var _active: Array[HllFxPlayer] = []
static var _idle: Array[HllFxPlayer] = []


## The sheet for `fx_id`, loaded once; null when there is none.
static func sheet(fx_id: StringName) -> HllFxSheet:
	if _sheets.has(fx_id):
		return _sheets[fx_id]
	var problems := PackedStringArray()
	var loaded := HllFxSheet.open(fx_id, problems)
	if loaded == null:
		push_warning("HllFx: %s" % "; ".join(problems))
	_sheets[fx_id] = loaded
	return loaded


static func has_fx(fx_id: StringName) -> bool:
	return sheet(fx_id) != null


## Plays `fx_id` once at `pos` (in `parent`'s space). Returns the player, or null when
## there is no such effect or no parent.
static func play(
	parent: Node, fx_id: StringName, pos: Vector2, fx_scale: float = 1.0, loop: bool = false
) -> HllFxPlayer:
	if parent == null or not is_instance_valid(parent):
		return null
	var fx := sheet(fx_id)
	if fx == null:
		return null
	_prune()
	while _active.size() >= maxi(1, max_active):
		_cut_oldest()
	var player := _take(parent)
	player.position = pos
	player.scale = Vector2(fx_scale, fx_scale)
	player.start(fx, loop)
	_active.append(player)
	_sound(fx_id, loop)
	return player


## Plays the sound that goes with a one-shot effect, when the game has an Audio autoload.
static func _sound(fx_id: StringName, loop: bool) -> void:
	if loop or not FX_SFX.has(fx_id):
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var audio := tree.root.get_node_or_null("Audio") as HllAudio
	if audio != null:
		audio.play_sfx(FX_SFX[fx_id], 0.03)


## Loops `fx_id` on `node` at `offset`, so it follows the node until stopped or freed, or
## for `seconds` when that is above zero.
static func attach(
	node: Node,
	fx_id: StringName,
	offset: Vector2 = Vector2.ZERO,
	seconds: float = 0.0,
	fx_scale: float = 1.0
) -> HllFxPlayer:
	var player := play(node, fx_id, offset, fx_scale, true)
	if player != null:
		player.stop_after = seconds
	return player


## Ends every effect that is playing (scene change, tests).
static func stop_all() -> void:
	_prune()
	for player: HllFxPlayer in _active.duplicate():
		player.stop()


## How many effects are playing.
static func active_count() -> int:
	_prune()
	return _active.size()


## How many finished players wait for reuse.
static func idle_count() -> int:
	_prune()
	return _idle.size()


## A player that ended: it waits, hidden, to be reused. Called by HllFxPlayer.stop.
static func release(player: HllFxPlayer) -> void:
	_active.erase(player)
	if is_instance_valid(player) and not _idle.has(player):
		player.process_mode = Node.PROCESS_MODE_DISABLED
		_idle.append(player)


## The effect for a battle event `ev`, or &"" when it shows none.
static func battle_fx(ev: Dictionary) -> StringName:
	var kind: StringName = ev.get("type", &"")
	match kind:
		&"damage":
			return &"hit_heavy" if int(ev.get("amount", 0)) >= HEAVY_HIT else &"hit_light"
		&"status_applied":
			return STATUS_FX.get(StringName(ev.get("ref", &"")), STATUS_FALLBACK)
		&"move_used":
			var ref := String(ev.get("ref", "")).to_lower()
			for word: String in GAS_WORDS:
				if ref.contains(word):
					return &"toot_cloud"
			for word: String in DROOL_WORDS:
				if ref.contains(word):
					return &"drool_drip"
			return &""
	return BATTLE_FX.get(kind, &"")


## Plays the effect for battle event `ev` at `pos` under `parent`.
static func on_battle_event(parent: Node, ev: Dictionary, pos: Vector2) -> HllFxPlayer:
	var fx_id := battle_fx(ev)
	return play(parent, fx_id, pos) if fx_id != &"" else null


## Sets the enemy's announced action on `stage` (an HllBattleStage) and flashes the boss
## telegraph when it is a new one.
static func on_intent(stage: Node2D, intent: String) -> void:
	if intent != "" and intent != String(stage.get("intent_text")):
		play(stage, &"boss_telegraph", HllBattleStage.ENEMY_FEET + TELEGRAPH_OFFSET)
	stage.set("intent_text", intent)


## Plays the house effect for `what` (a verb or event, see HOUSE_FX) at `pos`.
static func on_house_event(parent: Node, what: StringName, pos: Vector2) -> HllFxPlayer:
	var fx_id: StringName = HOUSE_FX.get(what, &"")
	var player := play(parent, fx_id, pos) if fx_id != &"" else null
	if player != null and fx_id in GROUND_FX:
		player.z_index = -1
	return player


## Plays the burst for a rhythm judgement `grade` at `pos`.
static func on_note(parent: Node, grade: int, pos: Vector2) -> HllFxPlayer:
	return play(parent, NOTE_FX[clampi(grade, 0, NOTE_FX.size() - 1)], pos)


## Every effect id the game refers to, for the asset checks.
static func referenced_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for table: Dictionary in [BATTLE_FX, STATUS_FX, HOUSE_FX]:
		for value: StringName in table.values():
			if not ids.has(value):
				ids.append(value)
	for value: StringName in NOTE_FX:
		if not ids.has(value):
			ids.append(value)
	for value: StringName in EXTRA_FX:
		if not ids.has(value):
			ids.append(value)
	return ids


static func _take(parent: Node) -> HllFxPlayer:
	_prune()
	var player: HllFxPlayer = null
	for i in range(_idle.size() - 1, -1, -1):
		if _idle[i].get_parent() == parent:
			player = _idle[i]
			_idle.remove_at(i)
			break
	if player == null and not _idle.is_empty():
		player = _idle.pop_back()
	if player == null:
		player = HllFxPlayer.new()
	if player.get_parent() == null:
		parent.add_child(player)
	elif player.get_parent() != parent:
		player.reparent(parent, false)
	return player


static func _cut_oldest() -> void:
	var victim: HllFxPlayer = _active[0]
	for player: HllFxPlayer in _active:
		if not player.looping:
			victim = player
			break
	victim.stop()
	_active.erase(victim)


## Forgets players freed with their parent.
static func _prune() -> void:
	_active = _alive(_active)
	_idle = _alive(_idle)


static func _alive(players: Array[HllFxPlayer]) -> Array[HllFxPlayer]:
	var kept: Array[HllFxPlayer] = []
	for i in players.size():
		var p: Variant = players[i]
		if is_instance_valid(p):
			kept.append(p)
	return kept


## Squashes the node flat, then stretches it tall, then settles at its current scale.
static func squash_stretch(node: Node2D, amount: float = 0.3, time: float = 0.35) -> Tween:
	var base: Vector2 = node.scale
	var tween: Tween = node.create_tween()
	tween.tween_property(node, "scale", base * Vector2(1.0 + amount, 1.0 - amount), time * 0.2)
	tween.tween_property(
		node, "scale", base * Vector2(1.0 - amount * 0.6, 1.0 + amount * 0.8), time * 0.3
	)
	tween.tween_property(node, "scale", base, time * 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(
		Tween.EASE_OUT
	)
	return tween


## Scales the node up fast and springs it back.
static func punch_scale(node: Node2D, amount: float = 0.25, time: float = 0.3) -> Tween:
	var base: Vector2 = node.scale
	var tween: Tween = node.create_tween()
	tween.tween_property(node, "scale", base * (1.0 + amount), time * 0.25).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", base, time * 0.75).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	return tween


## Jitters the camera offset with decaying strength (pixels), then restores it.
static func screen_shake(camera: Camera2D, strength: float = 10.0, time: float = 0.3) -> Tween:
	var origin: Vector2 = camera.offset
	var tween: Tween = camera.create_tween()
	# Bound static functions, not lambdas: a lambda that captured a camera freed mid-shake was
	# called with null and the engine reported the freed capture.
	tween.tween_method(_shake_step.bind(camera, origin, strength), 0.0, 1.0, time)
	tween.tween_callback(_shake_end.bind(camera, origin))
	return tween


static func _shake_step(t: float, camera: Object, origin: Vector2, strength: float) -> void:
	if not is_instance_valid(camera):
		return
	var falloff: float = 1.0 - t
	var jitter := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0))
	(camera as Camera2D).offset = origin + jitter * strength * falloff


static func _shake_end(camera: Object, origin: Vector2) -> void:
	if is_instance_valid(camera):
		(camera as Camera2D).offset = origin


## Freezes the game for a few real-time seconds.
static func hit_stop(tree: SceneTree, secs: float = 0.07) -> void:
	Engine.time_scale = HIT_STOP_SCALE
	var timer: SceneTreeTimer = tree.create_timer(secs, true, false, true)
	timer.timeout.connect(func() -> void: Engine.time_scale = 1.0)


## Adds a floating outlined label that rises and fades. Returns the label.
static func pop_text(parent: Node, text: String, color: Color, pos: Vector2) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.position = pos
	label.z_index = 100
	label.pivot_offset = Vector2(40, 24)
	label.add_theme_font_size_override("font_size", POP_FONT_SIZE)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Palette.INK)
	label.add_theme_constant_override("outline_size", int(Palette.OUTLINE_PX) * 2)
	parent.add_child(label)
	label.scale = Vector2.ZERO
	var tween: Tween = label.create_tween().set_parallel(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	tween.tween_property(label, "position:y", pos.y - 70.0, 0.8).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.3).set_delay(0.5)
	tween.chain().tween_callback(label.queue_free)
	return label


## Spawns a one-shot confetti burst that frees itself. Returns the emitter.
static func spawn_burst(
	parent: Node, pos: Vector2, color: Color, amount: int = 24
) -> CPUParticles2D:
	var p: CPUParticles2D = CPUParticles2D.new()
	p.position = pos
	p.z_index = 90
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 0.7
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 140.0
	p.initial_velocity_max = 320.0
	p.gravity = Vector2(0, 520)
	p.scale_amount_min = 4.0
	p.scale_amount_max = 9.0
	p.angular_velocity_min = -540.0
	p.angular_velocity_max = 540.0
	p.color = color
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color.WHITE)
	ramp.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = ramp
	p.finished.connect(p.queue_free)
	parent.add_child(p)
	p.emitting = true
	return p


## Drops what the class caches, so no resource is still held when the game quits.
static func release_all() -> void:
	stop_all()
	for player in _idle:
		if is_instance_valid(player):
			player.queue_free()
	_idle.clear()
	_active.clear()
	_sheets.clear()
	HllFxPlayer.release_material()
