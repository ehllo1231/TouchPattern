extends Button

const NEON := preload("res://scripts/ui/pause_action.gdshader")
const ACTIONS := ["resume", "restart", "select", "settings"]
const DESIGN_SIZES := [Vector2(136, 140), Vector2(92, 94), Vector2(92, 94), Vector2(52, 48)]
const ICON_CENTERS := [Vector2(68, 54), Vector2(46, 34.5), Vector2(46, 34.5), Vector2(26, 24)]
const ICON_HALF_EXTENTS := [86.0, 64.0, 64.0, 17.0]
const ICON_SCALES := [0.86, 0.82, 0.82, 0.86]
const CAPTION_SCALE := 0.88

var _kind := 0
var _uppercase_caption := false
var _caption := Label.new()
var _neon := ShaderMaterial.new()
var _icon := ColorRect.new()
var _icon_scale := 1.0
var _text_scale := 1.0
var _icon_offset := Vector2.ZERO
var _text_offset := Vector2.ZERO
var hit_owner: Callable


func _init() -> void:
	flat = true
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var empty := StyleBoxEmpty.new()
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		add_theme_stylebox_override(state, empty)
	oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	_neon.shader = NEON
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.show_behind_parent = true
	_icon.material = _neon
	add_child(_icon)
	_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_caption.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	add_child(_caption)
	resized.connect(queue_redraw)


func configure(action: String, uppercase_caption := false) -> void:
	_kind = ACTIONS.find(action)
	_uppercase_caption = uppercase_caption
	assert(_kind >= 0, "Unknown pause action " + action)
	_caption.visible = action != "settings"
	if _caption.visible:
		var primary := action == "resume"
		var face := AppStyle.game_font(295, 3) if primary else AppStyle.game_font(310, 4)
		if uppercase_caption:
			face = AppStyle.display_font(350, 6)
		face.variation_transform = Transform2D.IDENTITY.scaled(Vector2(1.06, 1.0))
		var ink := Color("f0eaf9") if primary else Color("ccd1dc")
		var light := Color(0.73, 0.58, 1.0, 0.35) if primary else Color(0.89, 0.90, 0.97, 0.20)
		if uppercase_caption:
			ink = Color("f5f3ff")
			light.a = 0.045
		_caption.text = action.to_upper() if uppercase_caption else action.capitalize()
		_caption.label_settings = AppStyle.neon_label_settings(face, 22, ink, light)
	accessibility_name = "소리 · 타이밍 설정" if action == "settings" else action.capitalize()
	_neon.set_shader_parameter("kind", _kind)
	_neon.set_shader_parameter("half_extent", ICON_HALF_EXTENTS[_kind])
	queue_redraw()


func _unit() -> float:
	var design: Vector2 = DESIGN_SIZES[_kind]
	return minf(size.x / design.x, size.y / design.y)


func icon_center_in_target() -> Vector2:
	var design: Vector2 = DESIGN_SIZES[_kind]
	var center: Vector2 = ICON_CENTERS[_kind]
	return size * 0.5 + (center - design * 0.5) * _unit() * float(ICON_SCALES[_kind])


func set_part_layout(is_text: bool, factor: float, offset: Vector2) -> void:
	if is_text:
		_text_scale = factor
		_text_offset = offset
	else:
		_icon_scale = factor
		_icon_offset = offset
	queue_redraw()


func _caption_font_size() -> int:
	if _uppercase_caption:
		return maxi(1, roundi(13.0 * _unit()))
	return maxi(1, roundi((21.5 if _kind == 0 else 18.5) * _unit() * CAPTION_SCALE))


func _caption_baseline(center: Vector2, unit: float) -> float:
	return roundf(center.y + (81.0 if _kind == 0 else 63.5) * unit)


# Bounds of the visible symbol or letters, independent of the larger shader quad and touch target.
func base_part_rect(is_text: bool, factor: float) -> Rect2:
	var center := icon_center_in_target()
	var unit := _unit() * float(ICON_SCALES[_kind])
	if is_text:
		var font_size := _caption_font_size()
		var width := _caption.label_settings.font.get_string_size(_caption.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var extent := Vector2(width, font_size * 0.80)
		center.y = _caption_baseline(center, unit) - extent.y * 0.5
		return Rect2(center - extent * factor * 0.5, extent * factor)
	var glyph := Rect2(-14, -14, 28, 28) if _kind == 1 else Rect2(-14.5, -12.5, 33, 26)
	return Rect2(center + glyph.position * unit * factor, glyph.size * unit * factor)


func _has_point(point: Vector2) -> bool:
	if hit_owner.is_valid():
		return hit_owner.call(position + point) == self
	return Rect2(Vector2.ZERO, size).has_point(point)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var mode := get_draw_mode()
	var pressed_now := mode in [DRAW_PRESSED, DRAW_HOVER_PRESSED]
	var base_unit := _unit()
	var unit := base_unit * float(ICON_SCALES[_kind])
	var center := icon_center_in_target()
	if pressed_now:
		unit *= 0.96
		center.y += unit
	var half_extent: float = ICON_HALF_EXTENTS[_kind]
	_icon.size = Vector2.ONE * (2.0 * half_extent * unit * _icon_scale)
	_icon.position = center + _icon_offset - _icon.size * 0.5
	var focus_visible := has_focus(true)
	_neon.set_shader_parameter("focus_visible", focus_visible)
	var intensity := 1.22 if mode == DRAW_HOVER or focus_visible else 1.0
	_neon.set_shader_parameter("intensity", 1.42 if pressed_now else intensity)
	if _caption.visible and _caption.label_settings != null:
		var style := _caption.label_settings
		var font_size := _caption_font_size()
		if style.font_size != font_size:
			style.font_size = font_size
		var baseline := _caption_baseline(center, unit)
		var ascent := style.font.get_ascent(font_size)
		_caption.position = Vector2(0, baseline - ascent) + _text_offset
		_caption.size = Vector2(size.x, style.font.get_height(font_size))
		_caption.pivot_offset = Vector2(_caption.size.x * 0.5, ascent - font_size * 0.40)
		_caption.scale = Vector2.ONE * _text_scale
		if _uppercase_caption and focus_visible:
			var underline_y := baseline + _text_offset.y + 7.0 * base_unit
			var half_width := 23.0 * base_unit
			var middle := size.x * 0.5 + _text_offset.x
			draw_line(Vector2(middle - half_width, underline_y), Vector2(middle + half_width, underline_y),
				Color("d2baff"), 2.4 * base_unit, true)
