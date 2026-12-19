class_name StageDecor
extends Control

const ORBIT_CENTER := Vector2(270, 403)
const ORBIT_RADIUS := 238.0
const WAVE_CENTER := Vector2(270, 908)

var accent := GameGrid.VIOLET
var orbit := ColorRect.new()
var orbit_material := ShaderMaterial.new()
var _wave_rules := ColorRect.new()
var diamonds := ColorRect.new()
var diamond_material := ShaderMaterial.new()
var _fade_points := PackedVector2Array()
var _cue := Vector2(-1, -1)
var _transition: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	orbit.size = Vector2.ONE * (ORBIT_RADIUS + 8.0) * 2.0
	orbit.position = ORBIT_CENTER - orbit.size * 0.5
	orbit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orbit_material.shader = preload("res://scripts/ui/stage_orbit.gdshader")
	orbit_material.set_shader_parameter("rect_size", orbit.size)
	orbit_material.set_shader_parameter("radius", ORBIT_RADIUS)
	orbit.material = orbit_material
	add_child(orbit)
	_wave_rules.size = Vector2(384, 8)
	_wave_rules.position = WAVE_CENTER - _wave_rules.size * 0.5
	_wave_rules.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rules := ShaderMaterial.new()
	rules.shader = preload("res://scripts/ui/hud_ornament.gdshader")
	rules.set_shader_parameter("rect_size", _wave_rules.size)
	rules.set_shader_parameter("wave_rules", true)
	_wave_rules.material = rules
	add_child(_wave_rules)
	diamonds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	diamond_material.shader = preload("res://scripts/ui/beat_diamonds.gdshader")
	diamonds.material = diamond_material
	add_child(diamonds)
	_set_accent(accent)


func configure(layout: GuiLayout, gap: Vector2) -> void:
	orbit.position.y = ORBIT_CENTER.y + layout.orbit_offset_y - orbit.size.y * 0.5
	orbit_material.set_shader_parameter("range_percent", layout.orbit_range_percent)
	var spacing := minf(13.0, (gap.y - gap.x) * 0.25)
	diamonds.size = Vector2(layout.diamond_distance + 6.0, spacing + 6.0) * 2.0
	diamonds.position = Vector2(270, (gap.x + gap.y) * 0.5 + 3.0) - diamonds.size * 0.5
	diamond_material.set_shader_parameter("rect_size", diamonds.size)
	diamond_material.set_shader_parameter("spacing", spacing)
	diamond_material.set_shader_parameter("distance_px", layout.diamond_distance)
	_fade_points = layout.fade_points()
	show_transition_cue(_cue)


func show_transition_cue(cue: Vector2) -> void:
	_cue = cue
	diamond_material.set_shader_parameter("flight_progress", cue.x)
	diamond_material.set_shader_parameter("arrival_age", cue.y)
	if cue.x < 0:
		return
	var phase := cue.x
	var middle := _fade_points[1]
	var a := _fade_points[0] if phase < middle.x else middle
	var b := middle if phase < middle.x else _fade_points[2]
	var opacity := lerpf(a.y, b.y, clampf(inverse_lerp(a.x, b.x, phase), 0, 1))
	diamond_material.set_shader_parameter("opacity", opacity)


func clear_beat() -> void:
	show_transition_cue(Vector2(-1, -1))


func set_phase(kind: String, demo_accent: Color = GameGrid.VIOLET) -> void:
	var target := GameGrid.TEAL if kind == "response" else demo_accent
	if _transition != null:
		_transition.kill()
	_transition = create_tween()
	_transition.tween_method(_set_accent, accent, target, 0.16)


func _set_accent(value: Color) -> void:
	accent = value
	orbit.color = value
	_wave_rules.color = value
	diamonds.color = value
	queue_redraw()


func _draw() -> void:
	for index in range(-3, 4):
		var half_height: float = [13.0, 8.0, 4.0, 1.0][absi(index)]
		var center := WAVE_CENTER + Vector2(index * 11.0, 0)
		draw_line(center + Vector2.UP * half_height, center + Vector2.DOWN * half_height, Color(accent, 0.72), 1.6, true)
