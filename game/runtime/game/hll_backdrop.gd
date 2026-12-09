class_name HllBackdrop
extends RefCounted
## The room behind the night and the morning card: the nursery with the party standing in
## it, drawn from the part ids the host checked when a member has a look, and from the
## classic baby sprite otherwise.

const MAX_SHOWN: int = 3
const MEMBER_SCALE: Vector2 = Vector2(0.6, 0.6)


static func build(night: bool, party: Array) -> Node2D:
	var backdrop := Node2D.new()
	var room := Sprite2D.new()
	room.centered = false
	room.texture = HllHouseArt.texture(
		"res://assets/environments/room_nursery_%s.png" % ("night" if night else "day")
	)
	# The room art is laid out on a 1920 x 1080 canvas whatever its pixel size.
	room.scale = Vector2.ONE * (1920.0 / room.texture.get_width())
	backdrop.add_child(room)
	for i in mini(party.size(), MAX_SHOWN):
		var member: Dictionary = party[i]
		var at := Vector2(170.0 + 120.0 * i, 380.0 + 26.0 * (i % 2))
		if member.has("look"):
			backdrop.add_child(_teammate(member, at))
			continue
		var baby := HllBabySprite.new()
		baby.dress(int(member.get("onesie", i)), int(member.get("skin", i)))
		baby.position = at
		baby.scale = MEMBER_SCALE
		baby.set_face("sneaky" if night else "happy")
		backdrop.add_child(baby)
	return backdrop


## A party member drawn from the part ids the host checked.
static func _teammate(member: Dictionary, at: Vector2) -> HllCharacterView:
	var parsed := HllLook.parse(member["look"])
	var look: HllLook = parsed.look if parsed.ok() else HllLook.default_look()
	var view := HllCharacterView.new()
	view.show_look(look)
	view.position = at
	view.scale = MEMBER_SCALE
	return view
