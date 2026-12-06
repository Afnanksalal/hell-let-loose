class_name HllBossData
extends RefCounted
## The authored bosses and generator parts, read through the content registry, and the
## checks that keep them playable. A boss that fails these checks cannot reach a night:
## the smoke test lists every problem.

const KIND_BOSS: StringName = &"boss"
const KIND_PART: StringName = &"boss_part"
const BOSS_DIR: String = "res://game/data/bosses"
const PART_DIR: String = "res://game/data/bosses/parts"

const MIN_AUTHORED_BOSSES: int = 8
const MIN_AUTHORED_PHASES: int = 2
const MIN_PARTS_PER_KIND: int = 6
## There are only four baby attack moves a monster can fear.
const MIN_WEAKNESS_PARTS: int = 4
const MAX_AUTHORED_ID_LENGTH: int = 40
const MIN_BARKS_PER_TRIGGER: int = 2
## The largest base hp a boss may have.
const MAX_BASE_HP: int = 700
const BARK_TRIGGERS: Array[StringName] = [
	&"open", &"phase", &"exposed", &"hurt", &"downed", &"adapt", &"defeat", &"victory"
]
const REQUIRED_BARKS: Array[StringName] = [&"open", &"exposed", &"hurt", &"defeat", &"victory"]


static func boss(id: StringName, registry: HllRegistry = null) -> HllBossDef:
	return _source(registry).get_resource(KIND_BOSS, id) as HllBossDef


static func boss_ids(registry: HllRegistry = null) -> Array[StringName]:
	return _source(registry).ids(KIND_BOSS)


static func part(id: StringName, registry: HllRegistry = null) -> HllBossPart:
	return _source(registry).get_resource(KIND_PART, id) as HllBossPart


## Every part of one kind, sorted by id.
static func parts_of(kind: HllBossPart.Kind, registry: HllRegistry = null) -> Array[HllBossPart]:
	var source := _source(registry)
	var out: Array[HllBossPart] = []
	for id in source.ids(KIND_PART):
		var candidate := source.get_resource(KIND_PART, id) as HllBossPart
		if candidate.kind == kind:
			out.append(candidate)
	return out


## Bosses the party may meet now: not gated, or gated behind a discovery it has made.
static func unlocked_boss_ids(
	unlocks: HllBossUnlocks, registry: HllRegistry = null
) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in boss_ids(registry):
		if unlocks.is_unlocked(boss(id, registry).unlock_id):
			out.append(id)
	return out


## The text of one field of a boss in the current language. `source` is the authored text.
static func text(boss_id: StringName, field: String, source: String) -> String:
	return HllContent.locale().text(HllRegistry.loc_key(KIND_BOSS, boss_id, field), source)


## The text of one field of a generator part in the current language.
static func part_text(item: HllBossPart, field: String, source: String) -> String:
	return HllContent.locale().text(HllRegistry.loc_key(KIND_PART, item.id, field), source)


## The condition every boss gains when its weak point opens.
static func exposed_status() -> HllStatus:
	var status := HllStatus.new()
	status.id = HllBossDef.EXPOSED_STATUS
	status.display_name = "Exposed"
	status.icon_text = "EXP"
	status.turns = 2
	status.max_turns = 3
	status.damage_in_mult = 1.5
	status.stacking = HllStatus.Stacking.REFRESH
	return status


## Fills the single %s of an authored line. A line without one is returned unchanged.
static func fill(line: String, value: String) -> String:
	return line.replace("%s", value) if line.contains("%s") else line


## Fills the named {slots} of an authored line from `values`.
static func fill_named(line: String, values: Dictionary) -> String:
	var out := line
	for key: Variant in values:
		out = out.replace("{%s}" % key, str(values[key]))
	return out


static func references(resource: Resource) -> Array[Dictionary]:
	var def := resource as HllBossDef
	var out: Array[Dictionary] = []
	for phase in def.phases:
		if phase.weakness != &"":
			out.append({"kind": HllContent.KIND_MOVE, "id": phase.weakness, "field": "weakness"})
		for combo_id in phase.weak_combos:
			out.append({"kind": HllContent.KIND_COMBO, "id": combo_id, "field": "weak_combos"})
		for boss_move in phase.moves:
			if boss_move.move != null and boss_move.move.status_id != &"":
				if def.status_by_id(boss_move.move.status_id) == null:
					(
						out
						. append(
							{
								"kind": HllContent.KIND_STATUS,
								"id": boss_move.move.status_id,
								"field": "move status",
							}
						)
					)
	return out


static func part_references(resource: Resource) -> Array[Dictionary]:
	var item := resource as HllBossPart
	var out: Array[Dictionary] = []
	if item.weakness_move != &"":
		out.append({"kind": HllContent.KIND_MOVE, "id": item.weakness_move, "field": "weakness"})
	if item.move != null and item.move.status_id != &"":
		if item.status == null or item.status.id != item.move.status_id:
			out.append(
				{"kind": HllContent.KIND_STATUS, "id": item.move.status_id, "field": "move status"}
			)
	return out


static func texts(resource: Resource) -> Dictionary:
	var def := resource as HllBossDef
	var out: Dictionary = {
		"name": def.display_name,
		"flavor": def.flavor,
		"mechanic_name": def.mechanic_name,
		"mechanic_text": def.mechanic_text,
		"weak_point_text": def.weak_point_text,
	}
	for i in def.phases.size():
		var phase := def.phases[i]
		out["phase_%d_name" % i] = phase.display_name
		out["phase_%d_line" % i] = phase.enter_line
		for j in phase.moves.size():
			var boss_move := phase.moves[j]
			var base := "phase_%d_move_%d" % [i, j]
			out[base + "_telegraph"] = boss_move.telegraph
			out[base + "_surge_name"] = boss_move.surge_name
			if boss_move.move != null:
				out[base + "_name"] = boss_move.move.display_name
				out[base + "_flavor"] = boss_move.move.flavor
	for k in def.statuses.size():
		out["status_%d_name" % k] = def.statuses[k].display_name
		out["status_%d_icon" % k] = def.statuses[k].icon_text
		out["status_%d_flavor" % k] = def.statuses[k].flavor
	for trigger: Variant in def.barks:
		var lines: Array = def.barks[trigger]
		for n in lines.size():
			out["bark_%s_%d" % [trigger, n]] = String(lines[n])
	for key: Variant in def.lines:
		out["line_%s" % key] = String(def.lines[key])
	return out


static func part_texts(resource: Resource) -> Dictionary:
	var item := resource as HllBossPart
	var out: Dictionary = {"word": item.word, "telegraph": item.telegraph, "bark": item.bark}
	if item.move != null:
		out["move_name"] = item.move.display_name
		out["move_flavor"] = item.move.flavor
	if item.status != null:
		out["status_name"] = item.status.display_name
		out["status_flavor"] = item.status.flavor
	return out


## Problems with the bosses and parts in `registry` (or the shared one), as sorted
## lines: each one must be well formed and every boss must start a battle at every party
## size. A registry with no bosses has no problems here; `coverage_problems` asks for
## the shipped amount.
static func check(registry: HllRegistry = null) -> Array[String]:
	var source := _source(registry)
	var problems: Array[String] = []
	var mechanics: Dictionary = {}
	for id in source.ids(KIND_BOSS):
		var def := source.get_resource(KIND_BOSS, id) as HllBossDef
		var own := def_problems(def, source, true)
		problems.append_array(own)
		if mechanics.has(def.mechanic):
			problems.append(
				(
					"boss '%s': mechanic '%s' is shared with '%s'"
					% [id, def.mechanic, mechanics[def.mechanic]]
				)
			)
		mechanics[def.mechanic] = id
		if own.is_empty():
			problems.append_array(trial_battles(def, source))
	for id in source.ids(KIND_PART):
		problems.append_array(
			part_problems(source.get_resource(KIND_PART, id) as HllBossPart, source)
		)
	problems.sort()
	return problems


## What the shipped content must have: enough bosses, and enough parts of each kind for
## the generator to be worth using. Empty when the amounts are met.
static func coverage_problems(registry: HllRegistry = null) -> Array[String]:
	var source := _source(registry)
	var problems: Array[String] = []
	var count := source.ids(KIND_BOSS).size()
	if count < MIN_AUTHORED_BOSSES:
		problems.append("boss: needs at least %d bosses, has %d" % [MIN_AUTHORED_BOSSES, count])
	for kind: HllBossPart.Kind in HllBossPart.Kind.values():
		var needed := (
			MIN_WEAKNESS_PARTS if kind == HllBossPart.Kind.WEAKNESS else MIN_PARTS_PER_KIND
		)
		if parts_of(kind, source).size() < needed:
			problems.append("boss_part: kind %d needs at least %d parts" % [kind, needed])
	return problems


## Starts `def` at every party size, so a boss the engine would refuse fails here.
static func trial_battles(def: HllBossDef, registry: HllRegistry) -> Array[String]:
	var problems: Array[String] = []
	for size in range(HllBattleState.MIN_PARTY, HllBattleState.MAX_PARTY + 1):
		var battle := HllBossBattle.start(HllBossBattle.Setup.trial(def, size, registry))
		if battle.error != &"":
			problems.append(
				"boss '%s': cannot start with %d babies (%s)" % [def.id, size, battle.error]
			)
	return problems


## Problems with one boss. `authored` adds the bar for a hand-designed boss: several
## phases, barks, and a mechanic of its own.
static func def_problems(def: HllBossDef, registry: HllRegistry, authored: bool) -> Array[String]:
	var out: Array[String] = []
	var who := "boss '%s'" % def.id
	if def.display_name.strip_edges().is_empty():
		out.append("%s: has no name" % who)
	if authored and String(def.id).length() > MAX_AUTHORED_ID_LENGTH:
		out.append("%s: id is longer than %d" % [who, MAX_AUTHORED_ID_LENGTH])
	if def.base_hp < 1 or def.base_hp > MAX_BASE_HP:
		out.append("%s: base_hp must be 1..%d" % [who, MAX_BASE_HP])
	var mechanic := HllBossMechanics.create(def.mechanic)
	if mechanic == null:
		out.append("%s: unknown mechanic '%s'" % [who, def.mechanic])
	if authored and (def.mechanic_text.is_empty() or def.weak_point_text.is_empty()):
		out.append("%s: needs mechanic_text and weak_point_text" % who)
	out.append_array(_status_problems(def, registry, who))
	out.append_array(_phase_problems(def, registry, who, authored))
	out.append_array(_bark_problems(def, who, authored))
	out.append_array(_move_id_problems(def, registry, who))
	if mechanic != null and out.is_empty():
		for line in mechanic.validate(def):
			out.append("%s: %s" % [who, line])
	return out


static func part_problems(item: HllBossPart, registry: HllRegistry) -> Array[String]:
	var out: Array[String] = []
	var who := "boss_part '%s'" % item.id
	if item.word.strip_edges().is_empty():
		out.append("%s: has no word" % who)
	match item.kind:
		HllBossPart.Kind.BODY:
			if item.hp < 10 or item.hp > 120 or item.look == &"" or item.bark.is_empty():
				out.append("%s: a body needs hp 10..120, a look and a bark" % who)
		HllBossPart.Kind.TRAIT:
			if (
				item.hp_mult < 0.5
				or item.hp_mult > 2.0
				or item.power_mult < 0.5
				or item.power_mult > 2.0
			):
				out.append("%s: multipliers must be 0.5..2.0" % who)
			if item.bark.is_empty():
				out.append("%s: a trait needs a bark" % who)
			if item.status != null and registry.has(HllContent.KIND_STATUS, item.status.id):
				out.append("%s: status id collides with a registry status" % who)
		HllBossPart.Kind.ABILITY:
			if (
				item.move == null
				or item.move.id == &""
				or item.telegraph.count("%s") != 1
				or not HllSequenceRegistry.has(item.sequence_id)
			):
				out.append(
					(
						"%s: an ability needs a move, a telegraph with one %%s and a sequence kind"
						% who
					)
				)
			elif registry.has(HllContent.KIND_MOVE, item.move.id):
				out.append("%s: move id collides with a registry move" % who)
		HllBossPart.Kind.WEAKNESS:
			if not _is_baby_attack(item.weakness_move, registry):
				out.append("%s: weakness must be a baby attack move" % who)
		HllBossPart.Kind.QUIRK:
			if not HllQuirks.EFFECTS.has(item.effect) or item.bark.is_empty():
				out.append("%s: a quirk needs a known effect and a bark" % who)
	return out


static func _status_problems(def: HllBossDef, registry: HllRegistry, who: String) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	for status in def.statuses:
		if (
			status.id == &""
			or seen.has(status.id)
			or registry.has(HllContent.KIND_STATUS, status.id)
		):
			out.append(
				"%s: status '%s' is empty, repeated or taken by a shared status" % [who, status.id]
			)
		seen[status.id] = true
	var exposed := def.status_by_id(HllBossDef.EXPOSED_STATUS)
	if exposed == null or exposed.damage_in_mult <= 1.0 or exposed.turns < 1:
		out.append("%s: needs an 'exposed' status that raises damage taken" % who)
	return out


static func _phase_problems(
	def: HllBossDef, registry: HllRegistry, who: String, authored: bool
) -> Array[String]:
	var out: Array[String] = []
	if def.phases.is_empty() or (authored and def.phases.size() < MIN_AUTHORED_PHASES):
		out.append("%s: has too few phases" % who)
		return out
	var previous := 2.0
	for i in def.phases.size():
		var phase := def.phases[i]
		var where := "%s phase %d" % [who, i]
		if (
			(i == 0 and not is_equal_approx(phase.enter_below, 1.0))
			or phase.enter_below >= previous
		):
			out.append("%s: enter_below must start at 1.0 and fall" % where)
		previous = phase.enter_below
		if not _is_baby_attack(phase.weakness, registry):
			out.append("%s: weakness must be a baby attack move" % where)
		if phase.sequence_ids.is_empty() or phase.display_name.is_empty():
			out.append("%s: needs a name and fight sequences" % where)
		for sequence_id in phase.sequence_ids:
			if not HllSequenceRegistry.has(sequence_id):
				out.append("%s: '%s' is not a fight sequence kind" % [where, sequence_id])
		out.append_array(_weak_combo_problems(phase, registry, where))
		out.append_array(_phase_move_problems(def, phase, registry, where))
	return out


## True when `move_id` is an attack a baby can use: the only moves a boss can fear.
static func _is_baby_attack(move_id: StringName, registry: HllRegistry) -> bool:
	var move := registry.get_resource(HllContent.KIND_MOVE, move_id) as HllMove
	return (
		move != null
		and move.kind == HllMove.Kind.ATTACK
		and HllBattleData.baby_move_ids(registry).has(move_id)
	)


static func _weak_combo_problems(
	phase: HllBossPhase, registry: HllRegistry, where: String
) -> Array[String]:
	var out: Array[String] = []
	if phase.weak_combos.is_empty():
		out.append("%s: needs at least one weak combo" % where)
	for combo_id in phase.weak_combos:
		var combo := registry.get_resource(HllContent.KIND_COMBO, combo_id) as HllCombo
		if combo == null or not combo.breaks_guard:
			out.append("%s: weak combo '%s' must exist and break the guard" % [where, combo_id])
	return out


static func _phase_move_problems(
	def: HllBossDef, phase: HllBossPhase, registry: HllRegistry, where: String
) -> Array[String]:
	var out: Array[String] = []
	var attacks := 0
	for boss_move in phase.moves:
		if boss_move.weight < 1 or boss_move.min_party < 1 or boss_move.min_party > 6:
			out.append("%s: move '%s' has a bad weight or party minimum" % [where, boss_move.id])
		if boss_move.kind == HllBossMove.Kind.SURGE:
			if (
				boss_move.surge_power < 1
				or boss_move.surge_name.is_empty()
				or boss_move.telegraph.contains("%")
			):
				out.append(
					(
						"%s: surge '%s' needs power, a name and a plain telegraph"
						% [where, boss_move.id]
					)
				)
			continue
		if boss_move.min_party == 1:
			attacks += 1
		var move := boss_move.move
		if move == null or boss_move.telegraph.count("%s") != 1:
			out.append(
				"%s: attack '%s' needs a move and one %%s in its telegraph" % [where, boss_move.id]
			)
		elif move.status_id != &"" and def.status_by_id(move.status_id) == null:
			if not registry.has(HllContent.KIND_STATUS, move.status_id):
				out.append("%s: move '%s' uses an unknown status" % [where, move.id])
	if attacks == 0:
		out.append("%s: needs an attack that works for one baby" % where)
	return out


static func _bark_problems(def: HllBossDef, who: String, authored: bool) -> Array[String]:
	var out: Array[String] = []
	for trigger: Variant in def.barks:
		if not BARK_TRIGGERS.has(StringName(trigger)) or not def.barks[trigger] is Array:
			out.append("%s: unknown bark trigger '%s'" % [who, trigger])
			continue
		for line: Variant in def.barks[trigger] as Array:
			if not line is String or String(line).strip_edges().is_empty():
				out.append("%s: bark '%s' has an empty or non-text line" % [who, trigger])
	if authored:
		for trigger in REQUIRED_BARKS:
			var lines: Variant = def.barks.get(String(trigger), def.barks.get(trigger, []))
			if not lines is Array or (lines as Array).size() < MIN_BARKS_PER_TRIGGER:
				out.append("%s: needs %d barks for '%s'" % [who, MIN_BARKS_PER_TRIGGER, trigger])
	return out


static func _move_id_problems(def: HllBossDef, registry: HllRegistry, who: String) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	for phase in def.phases:
		for boss_move in phase.moves:
			if boss_move.id == &"":
				out.append("%s: a move has no id" % who)
			elif seen.has(boss_move.id) and seen[boss_move.id] != boss_move:
				out.append("%s: move id '%s' is used twice" % [who, boss_move.id])
			seen[boss_move.id] = boss_move
			var move := boss_move.move
			if move != null and registry.has(HllContent.KIND_MOVE, move.id):
				out.append("%s: move '%s' collides with a registry move" % [who, move.id])
	return out


## Every registry move and every boss move, keyed by id: what the engine needs.
static func move_table(registry: HllRegistry, def: HllBossDef) -> Dictionary:
	var table: Dictionary = {}
	for id in registry.ids(HllContent.KIND_MOVE):
		table[id] = registry.get_resource(HllContent.KIND_MOVE, id)
	for move in def.all_moves():
		table[move.id] = move
	return table


static func status_table(registry: HllRegistry, def: HllBossDef) -> Dictionary:
	var table: Dictionary = {}
	for id in registry.ids(HllContent.KIND_STATUS):
		table[id] = registry.get_resource(HllContent.KIND_STATUS, id)
	for status in def.statuses:
		table[status.id] = status
	return table


static func combo_list(registry: HllRegistry) -> Array[HllCombo]:
	var out: Array[HllCombo] = []
	for id in registry.ids(HllContent.KIND_COMBO):
		out.append(registry.get_resource(HllContent.KIND_COMBO, id) as HllCombo)
	return out


static func _source(registry: HllRegistry) -> HllRegistry:
	return registry if registry != null else HllContent.shared()
