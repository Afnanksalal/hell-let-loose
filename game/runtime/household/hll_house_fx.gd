class_name HllHouseFx
extends RefCounted
## Small one-shot effects for the house: particle puffs and floating text.


static func puff(
	parent: Node,
	pos: Vector2,
	color: Color,
	amount: int = 6,
	speed: float = 60.0,
	life: float = 0.45
) -> void:
	var p := CPUParticles2D.new()
	p.position = pos
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = life
	p.direction = Vector2.UP
	p.spread = 180.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = speed * 0.4
	p.initial_velocity_max = speed
	p.scale_amount_min = 3.0
	p.scale_amount_max = 6.5
	p.color = color
	p.z_index = 20
	parent.add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


static func pop_text(
	parent: Node, pos: Vector2, text: String, color: Color = Palette.UI_HIGHLIGHT, size: int = 26
) -> void:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.z_index = 30
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Palette.INK)
	label.add_theme_constant_override("outline_size", 10)
	parent.add_child(label)
	# Center the label on `pos` whatever the text length.
	label.size = label.get_combined_minimum_size()
	label.position = pos - label.size * 0.5
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2(0.4, 0.4)
	var tween: Tween = label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	tween.tween_property(label, "position:y", label.position.y - 46.0, 1.1)
	tween.tween_property(label, "modulate:a", 0.0, 0.35).set_delay(0.8)
	tween.chain().tween_callback(label.queue_free)
