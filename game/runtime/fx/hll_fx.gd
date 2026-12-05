class_name HllFx
extends RefCounted
## Static game-feel helpers: squash and stretch, punch, shake, hit-stop,
## floating text and particle bursts. All are fire and forget.

const POP_FONT_SIZE := 44
const HIT_STOP_SCALE := 0.04


## Squashes the node flat, then stretches it tall, then settles at its current scale.
static func squash_stretch(node: Node2D, amount: float = 0.3, time: float = 0.35) -> Tween:
	var base: Vector2 = node.scale
	var tween: Tween = node.create_tween()
	tween.tween_property(node, "scale", base * Vector2(1.0 + amount, 1.0 - amount), time * 0.2)
	tween.tween_property(
		node, "scale", base * Vector2(1.0 - amount * 0.6, 1.0 + amount * 0.8), time * 0.3
	)
	tween.tween_property(node, "scale", base, time * 0.5).set_trans(Tween.TRANS_ELASTIC).set_ease(
		Tween.EASE_OUT
	)
	return tween


## Scales the node up fast and springs it back.
static func punch_scale(node: Node2D, amount: float = 0.25, time: float = 0.3) -> Tween:
	var base: Vector2 = node.scale
	var tween: Tween = node.create_tween()
	tween.tween_property(node, "scale", base * (1.0 + amount), time * 0.25).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "scale", base, time * 0.75).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	return tween


## Jitters the camera offset with decaying strength (pixels), then restores it.
static func screen_shake(camera: Camera2D, strength: float = 10.0, time: float = 0.3) -> Tween:
	var origin: Vector2 = camera.offset
	var tween: Tween = camera.create_tween()
	tween.tween_method(
		func(t: float) -> void:
			var falloff: float = 1.0 - t
			camera.offset = (
				origin
				+ Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * strength * falloff
			),
		0.0,
		1.0,
		time
	)
	tween.tween_callback(func() -> void: camera.offset = origin)
	return tween


## Freezes the game for a few real-time seconds.
static func hit_stop(tree: SceneTree, secs: float = 0.07) -> void:
	Engine.time_scale = HIT_STOP_SCALE
	var timer: SceneTreeTimer = tree.create_timer(secs, true, false, true)
	timer.timeout.connect(func() -> void: Engine.time_scale = 1.0)


## Adds a floating outlined label that rises and fades. Returns the label.
static func pop_text(parent: Node, text: String, color: Color, pos: Vector2) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.position = pos
	label.z_index = 100
	label.pivot_offset = Vector2(40, 24)
	label.add_theme_font_size_override("font_size", POP_FONT_SIZE)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Palette.INK)
	label.add_theme_constant_override("outline_size", int(Palette.OUTLINE_PX) * 2)
	parent.add_child(label)
	label.scale = Vector2.ZERO
	var tween: Tween = label.create_tween().set_parallel(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(
		Tween.EASE_OUT
	)
	tween.tween_property(label, "position:y", pos.y - 70.0, 0.8).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.3).set_delay(0.5)
	tween.chain().tween_callback(label.queue_free)
	return label


## Spawns a one-shot confetti burst that frees itself. Returns the emitter.
static func spawn_burst(
	parent: Node, pos: Vector2, color: Color, amount: int = 24
) -> CPUParticles2D:
	var p: CPUParticles2D = CPUParticles2D.new()
	p.position = pos
	p.z_index = 90
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = 0.7
	p.direction = Vector2.UP
	p.spread = 180.0
	p.initial_velocity_min = 140.0
	p.initial_velocity_max = 320.0
	p.gravity = Vector2(0, 520)
	p.scale_amount_min = 4.0
	p.scale_amount_max = 9.0
	p.angular_velocity_min = -540.0
	p.angular_velocity_max = 540.0
	p.color = color
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color.WHITE)
	ramp.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = ramp
	p.finished.connect(p.queue_free)
	parent.add_child(p)
	p.emitting = true
	return p
