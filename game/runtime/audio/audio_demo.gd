extends Control
## Stand-alone audio demo. Buttons play every sound effect and music track. On
## the battle track a beat pulse and a falling chart show the music clock in sync.
## Controls: click buttons, lane keys (arrows or D F J K) flash a lane and play a
## hit sound, confirm (Space) stops the music.

const PANEL_WIDTH := 300.0
const HIT_LINE_Y := 470.0
const LANE_WIDTH := 84.0
const SECONDS_AHEAD := 2.2
const PULSE_BASE_RADIUS := 62.0

var _audio: HllAudio
var _beatmap: HllBeatmap
var _chart: Array = []
var _lane_flash: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _status: Label
var _pulse := 0.0
var _last_beat := -1


func _ready() -> void:
	_audio = HllAudio.new()
	_audio.name = "Audio"
	add_child(_audio)
	_beatmap = HllBeatmap.load_from("res://assets/audio/beatmap_battle_01.json")
	if _beatmap != null:
		_chart = _beatmap.get_chart(&"normal")
	_build_ui()


func _process(delta: float) -> void:
	var beats := _audio.get_music_position_beats()
	if _audio.current_music == &"battle_01" or _audio.is_music_playing():
		var whole := int(floorf(beats))
		if whole != _last_beat:
			_last_beat = whole
			_pulse = 1.0
	_pulse = maxf(_pulse - delta * 4.0, 0.0)
	for lane in _lane_flash.size():
		_lane_flash[lane] = maxf(_lane_flash[lane] - delta * 5.0, 0.0)
	_status.text = _status_text(beats)
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	for lane in 4:
		var action: StringName = [&"lane_left", &"lane_down", &"lane_up", &"lane_right"][lane]
		if event.is_action_pressed(action):
			_lane_flash[lane] = 1.0
			_audio.play_sfx(&"note_hit_good")
	if event.is_action_pressed("confirm"):
		_audio.stop_music()


func _draw() -> void:
	var area := Rect2(PANEL_WIDTH, 0.0, size.x - PANEL_WIDTH, size.y)
	var night := _audio.current_music == &"night_theme"
	draw_rect(area, Palette.NIGHT_BG if night else Palette.DAY_BG)
	_draw_pulse(area)
	_draw_chart(area)


func _draw_pulse(area: Rect2) -> void:
	var center := Vector2(area.get_center().x, 150.0)
	var radius := PULSE_BASE_RADIUS * (1.0 + 0.35 * _pulse * _pulse)
	var body := Palette.NIGHT_HAUNT if _audio.current_music == &"battle_01" else Palette.DAY_ACCENT
	draw_circle(center, radius + Palette.OUTLINE_PX, Palette.INK)
	draw_circle(center, radius, body.lerp(Color.WHITE, _pulse * 0.35))
	var beat_in_bar := posmod(int(floorf(_audio.get_music_position_beats())), 4)
	for i in 4:
		var pip := center + Vector2((i - 1.5) * 34.0, radius + 34.0)
		var lit := _audio.is_music_playing() and i == beat_in_bar
		draw_circle(pip, 12.0 + Palette.OUTLINE_PX * 0.5, Palette.INK)
		draw_circle(pip, 12.0, Palette.PERFECT if lit else Palette.INK_SOFT)


func _draw_chart(area: Rect2) -> void:
	var left := area.get_center().x - LANE_WIDTH * 2.0
	for lane in 4:
		var lane_rect := Rect2(
			left + lane * LANE_WIDTH, 250.0, LANE_WIDTH - 6.0, HIT_LINE_Y - 250.0
		)
		draw_rect(lane_rect, Palette.INK_SOFT.darkened(0.2))
		var flash := _lane_flash[lane]
		var target := Vector2(lane_rect.get_center().x, HIT_LINE_Y)
		draw_circle(target, 24.0 + 6.0 * flash, Palette.INK)
		draw_circle(target, 20.0 + 6.0 * flash, Palette.LANES[lane].lerp(Color.WHITE, flash))
	if _beatmap == null or _audio.current_music != &"battle_01":
		return
	var now := _audio.get_music_position_sec()
	for note: Dictionary in _chart:
		var until := _beatmap.beat_to_sec(float(note["beat"])) - now
		if until < -0.1 or until > SECONDS_AHEAD:
			continue
		var lane := int(note["lane"])
		var y := lerpf(HIT_LINE_Y, 250.0, until / SECONDS_AHEAD)
		var pos := Vector2(left + lane * LANE_WIDTH + (LANE_WIDTH - 6.0) * 0.5, y)
		draw_circle(pos, 20.0, Palette.INK)
		draw_circle(pos, 16.0, Palette.LANES[lane])


func _status_text(beats: float) -> String:
	if not _audio.is_music_playing():
		return "Music: stopped"
	return (
		"%s  %.2f s  bar %d  beat %.2f"
		% [
			_audio.current_music,
			_audio.get_music_position_sec(),
			HllAudio.bar_of(beats) + 1,
			beats,
		]
	)


func _build_ui() -> void:
	var scroll := ScrollContainer.new()
	scroll.position = Vector2.ZERO
	scroll.size = Vector2(PANEL_WIDTH, size.y)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = PANEL_WIDTH - 24.0
	box.add_theme_constant_override("separation", 6)
	scroll.add_child(box)
	_status = Label.new()
	_status.add_theme_color_override("font_color", Palette.INK)
	box.add_child(_status)
	box.add_child(_header("Music"))
	for id in HllAudio.music_ids():
		box.add_child(_button(String(id), func() -> void: _audio.play_music(id), Palette.PERFECT))
	box.add_child(_button("stop music", func() -> void: _audio.stop_music(), Palette.MISS))
	box.add_child(_header("Sound effects"))
	for id in HllAudio.SFX_IDS:
		box.add_child(_button(String(id), func() -> void: _audio.play_sfx(id), Palette.GOOD))
	var size_hint := Control.new()
	size_hint.custom_minimum_size.y = 16.0
	box.add_child(size_hint)


func _header(text: String) -> Label:
	var label := Label.new()
	label.text = text.to_upper()
	label.add_theme_color_override("font_color", Palette.INK)
	return label


func _button(text: String, on_press: Callable, color: Color) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 30.0
	button.add_theme_color_override("font_color", Palette.INK)
	button.add_theme_color_override("font_hover_color", Palette.INK)
	button.add_theme_color_override("font_pressed_color", Palette.INK)
	button.add_theme_stylebox_override("normal", _box(color))
	button.add_theme_stylebox_override("hover", _box(color.lightened(0.25)))
	button.add_theme_stylebox_override("pressed", _box(color.darkened(0.2)))
	button.pressed.connect(on_press)
	return button


func _box(fill: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_border_width_all(int(Palette.OUTLINE_PX * 0.5))
	style.border_color = Palette.INK
	style.set_corner_radius_all(10)
	return style
