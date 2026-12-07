class_name TransitionWarning
extends Control

signal light_changed(light: Color)

const LEAD_BEATS := GuiLayout.WARNING_LEAD_BEATS
const ORANGE := GuiLayout.TWO_BEAT_LIGHT
const TUBE_MASK := preload("res://assets/ui/transition_warning.svg")
const NEON_SHADER := preload("res://scripts/ui/transition_warning.gdshader")

var flicker_beats := 0.4
var flicker_depth := 0.65
var gap_beats := 1.0


static func section_start_seconds(chart: Dictionary, phrase: Dictionary) -> float:
	var lead := LEAD_BEATS if phrase.get("force_warning", false) and not phrase.get("rest", false) else 1.0
	return maxf(0.0, TouchChart.beat_to_seconds(chart, float(phrase.show_beat) - lead))


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var neon := ShaderMaterial.new()
	neon.shader = NEON_SHADER
	material = neon
	resized.connect(queue_redraw)
	hide()
	visibility_changed.connect(_publish_light)


func configure(layout: GuiLayout, grid: Rect2) -> void:
	size = Vector2(layout.warning_size, layout.warning_size * 0.875)
	position = Vector2(grid.get_center().x - size.x / 2.0, maxf(144.0, grid.position.y - size.y - 18.0))
	flicker_beats = layout.warning_flicker_beats
	flicker_depth = layout.warning_flicker_percent / 100.0
	gap_beats = layout.warning_gap_beats


func show_at(elapsed_beats: float, duration_beats: float, accent: Color) -> void:
	if elapsed_beats < 0.0 or elapsed_beats >= duration_beats:
		hide()
		return
	# Fit both flickers into the interval before the configured lights-out gap.
	var edge_beats := minf(flicker_beats, duration_beats * 0.5)
	# The distance to the nearest end runs the ignition curve backward on shutdown.
	var beats_from_edge := minf(elapsed_beats, duration_beats - elapsed_beats)
	var intensity := 1.0
	if beats_from_edge < edge_beats:
		intensity = _flicker_intensity(beats_from_edge / edge_beats)
	var light := Color(accent, intensity)
	if self_modulate != light:
		self_modulate = light
		if is_visible_in_tree():
			light_changed.emit(light)
	show()


func _publish_light() -> void:
	light_changed.emit(self_modulate if is_visible_in_tree() else Color.TRANSPARENT)


func _flicker_intensity(t: float) -> float:
	var first_light := 0.65 * smoothstep(0.0, 0.10, t)
	var strike := first_light * (1.0 - smoothstep(0.18, 0.32, t))
	var recovery := 0.8 * smoothstep(0.52, 0.68, t) + 0.2 * smoothstep(0.68, 1.0, t)
	return lerpf(1.0 - flicker_depth, 1.0, strike + recovery)


func _draw() -> void:
	# The SVG has 12 design pixels of transparent bleed on each side of its
	# 48px glyph. Paint beyond the control so the saved size still sizes the tube.
	draw_texture_rect(TUBE_MASK, Rect2(Vector2.ZERO, size).grow(size.x * 0.25), false)
