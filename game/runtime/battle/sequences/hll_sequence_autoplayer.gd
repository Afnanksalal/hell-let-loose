class_name HllSequenceAutoplayer
extends RefCounted
## Builds the input log of a very good player for a sequence that was just set up, by
## reading its pattern. The autoplay driver uses it to play whole nights unattended, and the
## tests use it as the reference player. Its logs obey the rules of `HllFightSequence`, so
## the host accepts them. Events are sorted by time.


static func perfect_log(sequence: HllFightSequence) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	match sequence.id:
		&"rhythm":
			events = _rhythm(sequence as HllRhythmSequence)
		&"mash":
			events = _mash(sequence as HllMashSequence)
		&"throw":
			events = _throw(sequence as HllThrowSequence)
		&"dodge":
			events = _dodge(sequence as HllDodgeSequence)
		&"needle":
			events = _needle(sequence as HllNeedleSequence)
		&"simon":
			events = _simon(sequence as HllSimonSequence)
		&"chord":
			events = _chord(sequence as HllChordSequence)
		&"crawl":
			events = _crawl(sequence as HllCrawlSequence)
	events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["t"] < b["t"])
	return events


## Offers a log to a sequence and returns how many events it took.
static func play(sequence: HllFightSequence, events: Array[Dictionary]) -> int:
	var taken := 0
	for event in events:
		if bool(sequence.input(event)["accepted"]):
			taken += 1
	return taken


static func event(t: float, action: String, value: float, slot: int) -> Dictionary:
	return {"t": snappedf(t, 0.001), "a": action, "v": value, "p": slot}


## A lane per hazard time with no hit, or [] when none exists. A player takes one step
## per `MOVE_GAP_SEC`, so the lanes it can reach between two times are limited.
static func safe_path(sequence: HllDodgeSequence, times: Array[float]) -> Array[int]:
	var lanes := sequence.lanes
	var hazards := sequence.hazards()
	var reach: Array[Array] = []
	var came: Array[Array] = []
	var previous_t := 0.0
	for k in times.size():
		var ok: Array[int] = []
		var from: Array[int] = []
		for lane in lanes:
			ok.append(-2)
			from.append(-1)
		var steps := int(floor((times[k] - previous_t - 0.02) / HllDodgeSequence.MOVE_GAP_SEC))
		for lane in lanes:
			if _hit_at(hazards, times[k], lane):
				continue
			if k == 0:
				if absi(lane - (lanes >> 1)) <= steps:
					ok[lane] = 0
			else:
				for before in lanes:
					if reach[k - 1][before] != -2 and absi(lane - before) <= steps:
						ok[lane] = 0
						from[lane] = before
						break
		reach.append(ok)
		came.append(from)
		previous_t = times[k]
	var path: Array[int] = []
	path.resize(times.size())
	var end := -1
	for lane in lanes:
		if reach[times.size() - 1][lane] != -2:
			end = lane
	if end < 0:
		return []
	for k in range(times.size() - 1, -1, -1):
		path[k] = end
		end = came[k][end]
	return path


static func _rhythm(sequence: HllRhythmSequence) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var chart := sequence.chart()
	for i in chart.size():
		var beat := float(chart[i]["beat"])
		var t := (HllRhythmSequence.LEAD_IN_BEATS + beat) * HllBattleClock.seconds_per_beat()
		out.append(event(t, "lane", float(chart[i]["lane"]), i % sequence.party_size))
	return out


static func _mash(sequence: HllMashSequence) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var batch := float(HllMashSequence.batch_limit(HllMashSequence.BATCH_SEC))
	for slot in sequence.party_size:
		var t := HllMashSequence.BATCH_SEC
		while t <= sequence.duration_sec:
			out.append(event(t, "pull", batch, slot))
			t += HllMashSequence.BATCH_SEC
	return out


static func _throw(sequence: HllThrowSequence) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var aim: Array[float] = []
	var last: Array[float] = []
	for _s in sequence.party_size:
		aim.append(0.5)
		last.append(0.0)
	var targets := sequence.targets()
	for i in targets.size():
		if bool(targets[i]["decoy"]):
			continue
		var slot := i % sequence.party_size
		var t := float(targets[i]["t0"])
		while t <= float(targets[i]["t1"]):
			var x := sequence.target_x(i, t)
			if absf(x - aim[slot]) <= (t - last[slot]) * HllThrowSequence.AIM_SPEED:
				out.append(event(t, "throw", snappedf(x, 0.001), slot))
				aim[slot] = snappedf(x, 0.001)
				last[slot] = t
				break
			t += 0.05
	return out


static func _dodge(sequence: HllDodgeSequence) -> Array[Dictionary]:
	var times: Array[float] = []
	for hazard in sequence.hazards():
		if not bool(hazard["fake"]) and not times.has(float(hazard["t"])):
			times.append(float(hazard["t"]))
	times.sort()
	var path := safe_path(sequence, times)
	var out: Array[Dictionary] = []
	if path.is_empty():
		return out
	for slot in sequence.party_size:
		var lane := sequence.lanes >> 1
		var clock := 0.0
		for k in times.size():
			var t := maxf(clock, (times[k - 1] if k > 0 else 0.0) + 0.02)
			while lane != path[k]:
				lane += 1 if path[k] > lane else -1
				out.append(event(t, "move", float(lane), slot))
				t += HllDodgeSequence.MOVE_GAP_SEC
			clock = t
	return out


static func _needle(sequence: HllNeedleSequence) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cell := HllNeedleSequence.WINDOW_SEC + HllNeedleSequence.GAP_SEC
	for r in sequence.round_count():
		var start := HllNeedleSequence.FIRST_SEC + float(r) * cell
		var center := float(sequence.spot(r)["center"])
		var best_t := start
		var best_d := 2.0
		var t := start
		while t <= start + HllNeedleSequence.WINDOW_SEC:
			var d := absf(sequence.needle_at(r, snappedf(t, 0.001)) - center)
			if d < best_d:
				best_d = d
				best_t = t
			t += 0.001
		out.append(event(best_t, "stop", 0.0, sequence.owner_of(r)))
	return out


static func _simon(sequence: HllSimonSequence) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var symbols := sequence.symbols()
	for r in sequence.round_count():
		var window := sequence.round_window(r)
		for i in int(window["length"]):
			var t := float(window["input_start"]) + 0.3 + float(i) * 0.4
			out.append(event(t, "sym", float(symbols[i]), sequence.owner_of(i)))
	return out


static func _chord(sequence: HllChordSequence) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for chord in sequence.chords():
		for pair: Array in chord["pairs"]:
			out.append(event(float(chord["t"]), "btn", float(pair[1]), int(pair[0])))
	return out


static func _crawl(sequence: HllCrawlSequence) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot in sequence.party_size:
		var t := 0.13
		var left := true
		while t < sequence.duration_sec:
			out.append(event(t, "left" if left else "right", 0.0, slot))
			left = not left
			t += 0.13
	return out


static func _hit_at(hazards: Array[Dictionary], t: float, lane: int) -> bool:
	for hazard in hazards:
		if not bool(hazard["fake"]) and float(hazard["t"]) == t and int(hazard["lane"]) == lane:
			return true
	return false
