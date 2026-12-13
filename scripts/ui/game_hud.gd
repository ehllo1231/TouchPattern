class_name GameHUD
extends Control

signal pause_requested

const SIDE_MARGIN := 75.0

var score_label := AppStyle.label("000000", 30, Color("e7dff7"))
var combo_label := AppStyle.label("0", 30, Color("e7dff7"))
var progress := ProgressBar.new()
var pause_button := PauseIcon.new()
var auto_badge := AppStyle.label("AUTO", 12, AppStyle.MUTED)
var accent := GameGrid.VIOLET
var _ornament := ColorRect.new()
var _fill: StyleBoxFlat
var _transition: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ornament.size = Vector2(280, 35)
	_ornament.position = Vector2(270, 37.5) - _ornament.size * 0.5
	_ornament.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ornament.color = accent
	var ornament_material := ShaderMaterial.new()
	ornament_material.shader = preload("res://scripts/ui/hud_ornament.gdshader")
	ornament_material.set_shader_parameter("rect_size", _ornament.size)
	_ornament.material = ornament_material
	add_child(_ornament)
	pause_button.position = Vector2(7, 1)
	pause_button.size = Vector2(76, 76)
	pause_button.pressed.connect(func() -> void: pause_requested.emit())
	add_child(pause_button)
	var stats := HBoxContainer.new()
	stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats.add_theme_constant_override("separation", 0)
	add_child(stats)
	stats.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	stats.offset_left = SIDE_MARGIN
	stats.offset_right = -SIDE_MARGIN
	stats.offset_top = 72
	stats.offset_bottom = 116
	score_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	score_label.add_theme_constant_override("outline_size", 0)
	var score_font := FontVariation.new()
	score_font.base_font = get_theme_default_font()
	score_font.spacing_glyph = 4
	score_label.add_theme_font_override("font", score_font)
	stats.add_child(score_label)
	var combo_group := HBoxContainer.new()
	combo_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	combo_group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	combo_group.alignment = BoxContainer.ALIGNMENT_CENTER
	stats.add_child(combo_group)
	combo_group.add_child(AppStyle.label("C O M B O", 14, Color("827b94")))
	combo_group.add_child(combo_label)
	auto_badge.position = Vector2(455, 25)
	add_child(auto_badge)
	progress.position = Vector2(SIDE_MARGIN, 133)
	progress.step = 0.0
	progress.show_percentage = false
	progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	progress.add_theme_stylebox_override("background", _track_style(Color("393248")))
	_fill = _track_style(accent)
	_fill.shadow_color = Color(accent, 0.13)
	_fill.shadow_size = 5
	# ProgressBar rounds the fill to whole pixels. Draw the same antialiased
	# style at its fractional width so even a long song moves every frame.
	progress.add_theme_stylebox_override("fill", StyleBoxEmpty.new())
	progress.draw.connect(_draw_progress_fill)
	_fill.changed.connect(progress.queue_redraw)
	add_child(progress)
	progress.size = Vector2(size.x - 2.0 * SIDE_MARGIN, 6)


func _draw_progress_fill() -> void:
	var width := progress.size.x * progress.ratio
	if width > 0.0:
		progress.draw_style_box(_fill, Rect2(0, 0, width, progress.size.y))


func _track_style(color: Color) -> StyleBoxFlat:
	var style := AppStyle.box(color, 3)
	style.set_border_width_all(0)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 0.0)
	return style


func update_stats(session: RhythmSession) -> void:
	score_label.text = "%06d" % session.score
	combo_label.text = str(session.combo)


func set_phase(kind: String, demo_accent: Color = GameGrid.VIOLET) -> void:
	if _transition != null:
		_transition.kill()
	_transition = create_tween()
	_transition.tween_method(_set_accent, accent, GameGrid.TEAL if kind == "response" else demo_accent, 0.16)


func _set_accent(value: Color) -> void:
	accent = value
	_fill.bg_color = accent
	_fill.shadow_color = Color(accent, 0.13)
	_ornament.color = accent


func _draw() -> void:
	var center_x := size.x * 0.5
	draw_line(Vector2(center_x, 78), Vector2(center_x, 111), Color("8b819b"), 1.5, true)
