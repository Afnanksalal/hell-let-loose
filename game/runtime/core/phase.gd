class_name Phase
extends RefCounted
## The four phases of one session, in order.

enum Id { DAY, BEDTIME, NIGHT, MORNING }

const ORDER: Array[Id] = [Id.DAY, Id.BEDTIME, Id.NIGHT, Id.MORNING]


static func next(current: Id) -> Id:
	var i := ORDER.find(current)
	return ORDER[(i + 1) % ORDER.size()]


static func label(id: Id) -> String:
	return ["Day", "Bedtime", "Night", "Morning"][id]
