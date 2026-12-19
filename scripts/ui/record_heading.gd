extends Label
## A single layout slot keeps the score fixed while the two captions alternate.

var achievement := RhythmSession.Achievement.NONE
var neon := ColorRect.new()
var _light := ShaderMaterial.new()
var _elapsed := 0.0
var _entry_frame: int
var _layout: GuiLayout


func _init() -> void:
	text = "BEST RECORD"
	theme_type_variation = &"RecordHeading"
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_theme_color_override("font_color", Color("d5dae5"))
	mouse_filter = MOUSE_FILTER_IGNORE
	_light.shader = preload("res://scripts/ui/record_heading.gdshader")
	_light.set_shader_parameter("lettering", preload("res://assets/ui/record_headings.png"))
	neon.material = _light
	neon.mouse_filter = MOUSE_FILTER_IGNORE
	neon.hide()
	add_child(neon)
	visibility_changed.connect(restart)
	set_process(false)


func _enter_tree() -> void:
	_entry_frame = Engine.get_process_frames()


func set_compact(compact: bool) -> void:
	# Match the ink of the right-aligned 13 / 17 px heading, including its baseline.
	neon.size = Vector2(160, 40) * (1.3 if compact else 1.0)
	neon.set_anchors_and_offsets_preset(PRESET_CENTER_RIGHT, PRESET_MODE_KEEP_SIZE)
	neon.position += Vector2(42 if compact else 32, 1)


func apply_layout(layout: GuiLayout) -> void:
	_layout = layout
	# The shader's clock covers three reference seconds per hold. Undo that
	# scaling only for the moving highlight, fitting one pass in short holds.
	var hold := layout.song_achievement_seconds
	var sweep := minf(layout.song_sweep_seconds, hold)
	_light.set_shader_parameter("sweep_rate", (hold / 3.0) * (GuiLayout.DEFAULT_SWEEP_SECONDS / sweep))
	restart()


func show_achievement(value: RhythmSession.Achievement) -> void:
	achievement = value
	_light.set_shader_parameter("perfect", value == RhythmSession.Achievement.ALL_PERFECT)
	accessibility_description = ["", "FULL COMBO", "ALL PERFECT"][value]
	restart()


func restart() -> void:
	_elapsed = 0.0
	var active := achievement != RhythmSession.Achievement.NONE and is_visible_in_tree()
	set_process(active)
	neon.visible = active
	self_modulate.a = 0.0 if active else 1.0
	if active:
		_light.set_shader_parameter("age", 0.0)


func _process(delta: float) -> void:
	# On return from play the first delta predates this menu, and the next
	# includes loading its songs. Count only time between visible frames.
	if Engine.get_process_frames() <= _entry_frame + 1:
		return
	var hold := _layout.song_achievement_seconds
	var fade := _layout.song_record_fade_seconds
	var period := hold + _layout.song_best_record_seconds + 2.0 * fade
	_elapsed = fposmod(_elapsed + delta, period)
	# Scale the three animated phases independently onto the approved motion.
	# A zero-length fade skips both transition branches.
	var age: float
	if _elapsed < hold:
		age = 3.0 * _elapsed / hold
	elif _elapsed < hold + fade:
		age = 3.0 + 0.5 * (_elapsed - hold) / fade
	elif _elapsed < period - fade:
		neon.hide()
		self_modulate.a = 1.0
		return
	else:
		age = 0.5 * (_elapsed - period) / fade
	neon.show()
	_light.set_shader_parameter("age", age)
	self_modulate.a = smoothstep(3.232, 3.49, age) if age >= 0.0 else 1.0 - smoothstep(-0.49, -0.232, age)
