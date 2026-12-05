class_name HllThrowSequence
extends HllFightSequence
## Aim and throw. Ghost wisps float across the room for a short while, some drifting,
## and a few sleeping cats that must not be hit. Players slide an aim along the width and
## throw a diaper, a sock or a toy. The ammo is shared and limited, so a team that
## wastes throws runs dry.
##
## Action `throw`, value the aim position 0..1. The host cannot see the aim move, so it
## bounds how fast the aim may travel between two throws of one player.

const KIND: StringName = &"throw"
const AIM_SPEED: float = 1.0
const AIM_SLACK: float = 0.03
const START_AIM: float = 0.5
const MIN_COUNT: int = 5
const MAX_COUNT: int = 16
const PROJECTILES: Array[String] = ["diaper", "sock", "rubber_duck", "rattle", "banana", "teddy"]
## Drift as the total distance a target moves while it lives (a fraction of the width).
const DRIFTS: Array[float] = [0.0, 0.0, 0.2, -0.2, 0.45, -0.45]

## Targets as {t0, t1, x0, x1, r, decoy}.
var _targets: Array[Dictionary] = []
var _taken: Array[bool] = []
var _ammo: int = 0
var _thrown: int = 0
var _hits: int = 0
var _decoy_hits: int = 0
var _aim: Array[float] = []
var _aim_dir: Array[int] = []
var _aim_t: float = 0.0
var _slot_pos: Array[float] = []
var _projectiles: PackedStringArray = []


func _init() -> void:
	id = KIND


func actions() -> Array[String]:
	return ["throw"]


## The targets (a copy), for tests and the presentation.
func targets() -> Array[Dictionary]:
	return _targets.duplicate(true)


func ammo_left() -> int:
	return _ammo - _thrown


## The projectile shown for throw number `index` (0-based).
func projectile_for(index: int) -> String:
	return _projectiles[index % _projectiles.size()]


## Where target `index` is at time `t`, or -1 when it is not on screen.
func target_x(index: int, t: float) -> float:
	var target := _targets[index]
	if t < float(target["t0"]) or t > float(target["t1"]):
		return -1.0
	var span := float(target["t1"]) - float(target["t0"])
	return lerpf(float(target["x0"]), float(target["x1"]), (t - float(target["t0"])) / span)


func advance(t: float) -> void:
	var dt := maxf(0.0, t - _aim_t)
	_aim_t = maxf(t, _aim_t)
	for s in party_size:
		_aim[s] = clampf(_aim[s] + float(_aim_dir[s]) * AIM_SPEED * dt, 0.0, 1.0)


func control_event(control: int, down: bool, t: float, slot: int) -> Dictionary:
	if slot < 0 or slot >= party_size:
		return {}
	advance(t)
	if control == HllSequenceInput.Pad.LEFT:
		_aim_dir[slot] = -1 if down else (0 if _aim_dir[slot] < 0 else _aim_dir[slot])
	elif control == HllSequenceInput.Pad.RIGHT:
		_aim_dir[slot] = 1 if down else (0 if _aim_dir[slot] > 0 else _aim_dir[slot])
	elif control == HllSequenceInput.Pad.ACTION and down:
		return {"t": t, "a": "throw", "v": snappedf(_aim[slot], 0.001), "p": slot}
	return {}


func visual(t: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in _targets.size():
		var x := target_x(i, t)
		if x < 0.0 or _taken[i]:
			continue
		var decoy := bool(_targets[i]["decoy"])
		out.append(
			prim(
				"circle",
				{
					"x": 0.1 + x * 0.8,
					"y": 0.3,
					"r": float(_targets[i]["r"]) * 0.8,
					"color": "warn" if decoy else "enemy"
				}
			)
		)
		out.append(
			prim(
				"label",
				{"x": 0.1 + x * 0.8, "y": 0.3, "text": "zz" if decoy else "boo", "color": "text"}
			)
		)
	for s in party_size:
		out.append(
			prim(
				"line",
				{
					"x": 0.1 + _aim[s] * 0.8,
					"y": 0.78,
					"x2": 0.1 + _aim[s] * 0.8,
					"y2": 0.9,
					"color": "ally"
				}
			)
		)
	out.append(
		prim(
			"label",
			{
				"x": 0.5,
				"y": 0.95,
				"text": "%s x%d" % [projectile_for(_thrown), ammo_left()],
				"color": "muted"
			}
		)
	)
	return out


func _build() -> void:
	var count := clampi(
		MIN_COUNT + int(difficulty * 5.0) + (party_size - 1) * 2, MIN_COUNT, MAX_COUNT
	)
	var life := lerpf(2.2, 1.1, difficulty)
	var radius := lerpf(0.11, 0.055, difficulty)
	var span := 1.6 + float(count) * 0.62
	duration_sec = span + life + 0.4
	_targets.clear()
	_taken.clear()
	var decoys := 0
	for i in count:
		var start := snappedf(0.6 + span * float(i) / float(count) + _rng.next_float() * 0.3, 0.001)
		var drift: float = DRIFTS[_rng.range_int(0, DRIFTS.size() - 1)]
		var x0 := snappedf(_rng.next_float() * 0.8 + 0.1, 0.001)
		var x1 := clampf(x0 + drift, 0.05, 0.95)
		var decoy := decoys < int(float(count) / 4.0) and _rng.chance(0.12 + 0.15 * difficulty)
		if decoy:
			decoys += 1
		_targets.append(
			{
				"t0": start,
				"t1": snappedf(start + life, 0.001),
				"x0": x0,
				"x1": x1,
				"r": radius,
				"decoy": decoy
			}
		)
		_taken.append(false)
	_ammo = count + 2 + party_size
	_thrown = 0
	_hits = 0
	_decoy_hits = 0
	_aim.clear()
	_aim_dir.clear()
	_slot_pos.clear()
	for _s in party_size:
		_aim.append(START_AIM)
		_aim_dir.append(0)
		_slot_pos.append(START_AIM)
	_aim_t = 0.0
	_projectiles = PackedStringArray()
	var first := _rng.range_int(0, PROJECTILES.size() - 1)
	for k in PROJECTILES.size():
		_projectiles.append(PROJECTILES[(first + k) % PROJECTILES.size()])


func _pattern_signature() -> String:
	var parts: PackedStringArray = []
	for target in _targets:
		parts.append(
			(
				"%s:%s:%s:%s:%d"
				% [target["t0"], target["x0"], target["x1"], target["r"], int(target["decoy"])]
			)
		)
	return ",".join(parts) + "|" + ",".join(_projectiles)


func _apply(event: Dictionary) -> Dictionary:
	var slot := int(event["p"])
	var aim := float(event["v"])
	var t := float(event["t"])
	if aim < 0.0 or aim > 1.0:
		return {"ok": false, "reason": "aim must be between 0 and 1"}
	if _thrown >= _ammo:
		return {"ok": false, "reason": "no ammo left"}
	var since := t - maxf(0.0, _slot_last[slot])
	if _slot_last[slot] < 0.0:
		since = t
	if absf(aim - _slot_pos[slot]) > AIM_SPEED * since + AIM_SLACK:
		return {"ok": false, "reason": "the aim moved too fast"}
	_slot_pos[slot] = aim
	_thrown += 1
	var best := -1
	var best_d := 2.0
	for i in _targets.size():
		if _taken[i]:
			continue
		var x := target_x(i, t)
		if x < 0.0:
			continue
		var d := absf(x - aim)
		if d <= float(_targets[i]["r"]) and d < best_d:
			best = i
			best_d = d
	if best < 0:
		return {"ok": true, "hit": false, "target": -1}
	_taken[best] = true
	if bool(_targets[best]["decoy"]):
		_decoy_hits += 1
	else:
		_hits += 1
	return {"ok": true, "hit": true, "target": best, "decoy": bool(_targets[best]["decoy"])}


func _score() -> float:
	var real := 0
	for target in _targets:
		if not bool(target["decoy"]):
			real += 1
	return (float(_hits) - 0.75 * float(_decoy_hits)) / maxf(1.0, float(real))
