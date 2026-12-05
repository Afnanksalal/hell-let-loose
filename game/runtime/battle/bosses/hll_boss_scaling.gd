class_name HllBossScaling
extends RefCounted
## How a boss changes with the party: its size (1 to 6 babies) and its history with the
## campaign. The engine already scales hp and extra attacks by party size; these rules
## cover what the engine does not know about.

## A surge loses this share of its power for each baby after the first, because it hits
## every baby. Never below `MIN_SURGE_SHARE` of the authored power.
const SURGE_CUT_PER_EXTRA := 0.05
const MIN_SURGE_SHARE := 0.7
## The boss studies the party: one level for every two fights, up to `MAX_ADAPT_LEVEL`.
const FIGHTS_PER_ADAPT_LEVEL := 2
const MAX_ADAPT_LEVEL := 3
const ADAPT_HP_PER_LEVEL := 0.05
## A move built to answer the party's favourite move is picked this much more often per level.
const ADAPT_WEIGHT_PER_LEVEL := 1

## The engine already grows a boss with each baby after the first. A lone baby or a pair
## also gets a gentler boss to start from, because it has no partner for the combos.
const SOLO_HP_SHARE := 0.7
const DUO_HP_SHARE := 0.9


## The share of its authored hp a boss starts from, before the engine scales it up.
static func hp_share(party_size: int) -> float:
	if party_size <= 1:
		return SOLO_HP_SHARE
	return DUO_HP_SHARE if party_size == 2 else 1.0


## `base` plus `per_extra` for each baby after the first, rounded down.
static func count(base: int, party_size: int, per_extra: float) -> int:
	return base + floori(per_extra * float(maxi(party_size, 1) - 1))


static func surge_power(base: int, party_size: int) -> int:
	var share := maxf(MIN_SURGE_SHARE, 1.0 - SURGE_CUT_PER_EXTRA * float(maxi(party_size, 1) - 1))
	return maxi(1, roundi(float(base) * share))


static func adapt_level(memory: HllBossMemory) -> int:
	return mini(MAX_ADAPT_LEVEL, memory.total_fights() / FIGHTS_PER_ADAPT_LEVEL)


static func adapt_hp(base_hp: int, level: int) -> int:
	return roundi(float(base_hp) * (1.0 + ADAPT_HP_PER_LEVEL * float(level)))
