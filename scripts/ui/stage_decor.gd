class_name StageDecor
extends Control

var accent := GameGrid.VIOLET
var diamonds := ColorRect.new()
var diamond_material := ShaderMaterial.new()
var _fade_points := PackedVector2Array()
var _layout: GuiLayout
var _pattern_relative_beat := NAN
var _transition: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	diamonds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	diamond_material.shader = preload("res://scripts/ui/beat_diamonds.gdshader")
	diamonds.material = diamond_material
	diamonds.color = accent
	add_child(diamonds)


func configure(layout: GuiLayout, gap: Vector2) -> void:
	_layout = layout
	var spacing := minf(13.0, (gap.y - gap.x) * 0.25)
	diamonds.size = Vector2(layout.diamond_distance + 6.0, spacing + 6.0) * 2.0
	diamonds.position = Vector2(270, (gap.x + gap.y) * 0.5 + 3.0) - diamonds.size * 0.5
	diamond_material.set_shader_parameter("rect_size", diamonds.size)
	diamond_material.set_shader_parameter("spacing", spacing)
	diamond_material.set_shader_parameter("distance_px", layout.diamond_distance)
	diamond_material.set_shader_parameter("period_beats", layout.diamond_period_beats)
	_fade_points = layout.fade_points()
	if is_finite(_pattern_relative_beat):
		show_beat(_pattern_relative_beat)


func show_beat(beat: float) -> void:
	_pattern_relative_beat = beat
	var period := _layout.diamond_period_beats
	var relative := beat - _layout.diamond_offset_beats
	var cycle := floori(relative / period)
	var elapsed := relative - cycle * period
	# Seconds-to-beats conversion can land just below an exact arrival.
	if period - elapsed < 0.0000001:
		elapsed = 0.0
		cycle += 1
	var phase := elapsed / period
	var middle := _fade_points[1]
	var a := _fade_points[0] if phase < middle.x else middle
	var b := middle if phase < middle.x else _fade_points[2]
	var opacity := lerpf(a.y, b.y, clampf(inverse_lerp(a.x, b.x, phase), 0, 1))
	# The pulse belongs to the last arrival, the incoming outlines to the next.
	var even_arrival := posmod(cycle, 2) == 0
	var alternate := _layout.diamond_skip_alternate
	diamond_material.set_shader_parameter("pulse_enabled", not alternate or even_arrival)
	diamond_material.set_shader_parameter("opacity", 0.0 if alternate and even_arrival else opacity)
	diamond_material.set_shader_parameter("cycle_beat", elapsed)


func clear_beat() -> void:
	_pattern_relative_beat = NAN
	diamond_material.set_shader_parameter("cycle_beat", -1.0)


func set_phase(kind: String, demo_accent: Color = GameGrid.VIOLET) -> void:
	var target := GameGrid.TEAL if kind == "response" else demo_accent
	if _transition != null:
		_transition.kill()
	_transition = create_tween()
	_transition.tween_method(_set_accent, accent, target, 0.16)


func _set_accent(value: Color) -> void:
	accent = value
	diamonds.color = value
	queue_redraw()


func _draw() -> void:
	# A quiet orbit, three small diamonds, and the reference's bottom waveform.
	var center := Vector2(270, 403)
	for segment in range(100):
		var angle := TAU * float(segment) / 100.0
		var next := TAU * float(segment + 1) / 100.0
		var alpha := 0.035 + pow(absf(cos(angle)), 22.0) * 0.28
		draw_line(center + Vector2.from_angle(angle) * 238.0, center + Vector2.from_angle(next) * 238.0, Color(accent, alpha), 0.85, true)
	for x in [32.0, 508.0]:
		_diamond(Vector2(x, 403), 4.2, Color(accent, 0.85))
	for index in range(70):
		var opacity := float(index) / 70.0 * 0.6
		var x := 80.0 + index * 2.0
		draw_line(Vector2(x, 908), Vector2(x + 2.0, 908), Color(accent, opacity), 0.8, true)
		draw_line(Vector2(540 - x, 908), Vector2(538 - x, 908), Color(accent, opacity), 0.8, true)
	for index in range(-3, 4):
		var half_height: float = [13.0, 8.0, 4.0, 1.0][absi(index)]
		var x := 270.0 + index * 11.0
		draw_line(Vector2(x, 908 - half_height), Vector2(x, 908 + half_height), Color(accent, 0.72), 1.6, true)


func _diamond(center: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([center + Vector2.UP * radius, center + Vector2.RIGHT * radius, center + Vector2.DOWN * radius, center + Vector2.LEFT * radius]), color)
