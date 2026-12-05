class_name HllLookColors
extends RefCounted
## The colour choices a look makes: skin tone, clothing colour and hair colour. A look
## stores only the index; this class turns an index into a colour. The palettes live in
## `Palette` (skin and clothing) and here (hair), so a new palette changes no save.

const ROLE_SKIN: StringName = &"skin"
const ROLE_CLOTHING: StringName = &"clothing"
const ROLE_HAIR: StringName = &"hair"
const ROLES: Array[StringName] = [ROLE_SKIN, ROLE_CLOTHING, ROLE_HAIR]
const HAIR: Array[Color] = [
	Color("#3b2418"), Color("#7a4a2c"), Color("#e0a030"), Color("#c0502a"), Color("#1d1330")
]
const MAX_COLORS: int = 16


## How many colours a role offers.
static func count(role: StringName) -> int:
	match role:
		ROLE_SKIN:
			return mini(Palette.SKIN.size(), MAX_COLORS)
		ROLE_CLOTHING:
			return mini(Palette.ONESIE.size(), MAX_COLORS)
		ROLE_HAIR:
			return HAIR.size()
	return 0


## The colour at `index` of a role. An index outside the palette wraps, so a palette
## that shrinks later never breaks a drawing. A role that does not exist is white.
static func color(role: StringName, index: int) -> Color:
	var size := count(role)
	if size == 0:
		return Color.WHITE
	var slot := posmod(index, size)
	match role:
		ROLE_SKIN:
			return Palette.SKIN[slot]
		ROLE_CLOTHING:
			return Palette.ONESIE[slot]
	return HAIR[slot]


## The colour a layer of tint `tint` takes for `look_colors` (role -> index).
static func tint_color(tint: StringName, look_colors: Dictionary) -> Color:
	if not ROLES.has(tint):
		return Color.WHITE
	return color(tint, int(look_colors.get(tint, 0)))
