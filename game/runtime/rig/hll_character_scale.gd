class_name HllCharacterScale
extends RefCounted
## How tall every kind of character stands on screen (D331). One table, so the cast reads right
## next to each other and next to the rooms: babies are small, grown-ups are about twice a baby,
## and a boss is bigger than the whole party. Heights are pixels of the 960 x 540 picture, from
## the feet to the top of the head, and are what HllRigActor.fit is given.
##
## The household and the battle are two different pictures. In the house one baby is about 56 px
## and a parent about 104 px, so a doorway of the hallway (about 150 px) fits an adult. In the
## battle the camera is close, so a baby is 130 px and a boss 270 px or more.

## A baby's drawn height in the house (HllBaby.ART_SCALE of its 256 px canvas).
const HOUSE_BABY: float = 56.0
const HOUSE_PARENT: float = 104.0
const HOUSE_NEIGHBOUR: float = 100.0
const HOUSE_VISITOR: float = 100.0
const HOUSE_ELDER: float = 90.0
const HOUSE_DOG: float = 60.0

## Battle party height by age, and the rig's natural height at scale 1 (HllCharacterView art scale
## 1.0), measured with tools/qa/measure_rigs.gd.
const BATTLE_BABY: Dictionary = {
	&"baby": 130.0, &"toddler": 145.0, &"kid": 165.0, &"teen": 185.0, &"adult": 205.0
}
const BATTLE_BABY_NATURAL: Dictionary = {
	&"baby": 312.0, &"toddler": 327.0, &"kid": 393.0, &"teen": 465.0, &"adult": 472.0
}
## Boss and enemy heights by rig id. An id that is not here is drawn at DEFAULT_ENEMY.
const BATTLE_ENEMY: Dictionary = {
	&"bathtime_kraken": 280.0,
	&"broccoli_lich": 290.0,
	&"dentist_phantom": 290.0,
	&"dust_bunny_queen": 270.0,
	&"lullaby_banshee": 290.0,
	&"mirror_baby": 280.0,
	&"mismatched_sock_monster": 270.0,
	&"vacuum_wraith": 290.0,
	&"dust_bunny_king": 250.0,
	&"closet_shadow": 250.0,
	&"haunted_mobile": 250.0,
	&"minions": 200.0,
}
const DEFAULT_ENEMY: float = 236.0
const BATTLE_MENTOR: float = 210.0
## The bounds every height stays in: bigger than a toddler and smaller than the picture.
const MIN_HEIGHT: float = 40.0
const MAX_HEIGHT: float = 330.0


## The drawn height of a party baby of `age` in the battle.
static func battle_baby(age: StringName) -> float:
	return BATTLE_BABY.get(age, BATTLE_BABY[&"baby"])


## The HllCharacterView art scale that draws a battle baby of `age` at its height.
static func battle_baby_art_scale(age: StringName) -> float:
	var key: StringName = age if BATTLE_BABY.has(age) else &"baby"
	return float(BATTLE_BABY[key]) / float(BATTLE_BABY_NATURAL[key])


## The drawn height of the enemy with rig `rig_id` in the battle.
static func battle_enemy(rig_id: StringName) -> float:
	return BATTLE_ENEMY.get(rig_id, DEFAULT_ENEMY)
