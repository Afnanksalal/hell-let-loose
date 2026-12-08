class_name Phase
extends RefCounted
## The phases of one day, in order: day, sunset, night, dawn, result.
##
## BEDTIME and MORNING are the original names of SUNSET and DAWN. They share the
## same values, so authored storylets and existing code keep working.

enum Id { DAY, SUNSET, NIGHT, DAWN, RESULT, BEDTIME = 1, MORNING = 3 }

## Every phase of one day, in play order.
const CYCLE: Array[Id] = [Id.DAY, Id.SUNSET, Id.NIGHT, Id.DAWN, Id.RESULT]
## The phases that can carry storylets. RESULT only shows the day's summary.
const ORDER: Array[Id] = [Id.DAY, Id.SUNSET, Id.NIGHT, Id.DAWN]

const LABELS: Array[String] = ["Day", "Sunset", "Night", "Dawn", "Result"]


static func next(current: Id) -> Id:
	var i := CYCLE.find(current)
	return CYCLE[(i + 1) % CYCLE.size()]


static func label(id: Id) -> String:
	return LABELS[id]


## True when `raw` is a whole number naming a phase. Used on untrusted input.
static func is_valid(raw: Variant) -> bool:
	return raw is int and raw >= 0 and raw < CYCLE.size()
