extends Control

signal selection_changed(index: int)
signal dragged_off_selection
signal settled(index: int)
signal activated(index: int)
signal chart_changed(song_index: int, chart_index: int)
signal accent_color_changed(color: Color)

const MAX_VISIBLE := 5
const SLOT_ANGLE := 0.325
const RADIUS_RATIO := 0.60
const DRAG_SLOP := 8.0
const MAX_TAP_MS := 500
const RETURN_DOUBLE_TAP_MS := 280
const NO_POINTER := -2
const MOUSE_POINTER := -1
const Difficulty = preload("res://scripts/ui/chart_difficulty.gd")
const BAR_TARGET := -1
const DIAMOND_TARGET := 0
const PANEL_MARGIN := 8.0
const NAMEPLATE_TEXT_INSET := 32.0
const PLAY_ARROW_SPACE := 42.0
const PANEL_SHADER := preload("res://scripts/ui/song_dial_panel.gdshader")
const ARC_SHADER := preload("res://scripts/ui/song_dial_arc.gdshader")
const HALO_RADIUS := 26.0
const COLOR_FADE_SECONDS := 0.60
const NEUTRAL := Color("b7b7c6")
const LEVEL_FONT_SIZE := 40

class LevelText:
	var glyphs := PackedInt32Array()
	var positions := PackedVector2Array()
	var bounds := Rect2()


var selected := -1
var preferred_difficulty := Difficulty.EASY
var preview_level := 0:
	set(value):
		preview_level = value
		queue_redraw()
var _titles := PackedStringArray()
var _locked := PackedByteArray()
var _charts: Array[Array] = []
var _chart_order: Array[Array] = []
var _selected_charts := PackedInt32Array()
var _diamond_from := PackedColorArray()
var _diamond_mix := 1.0
var _diamond_change: Tween
var _panels: Array[ColorRect] = []
var _labels: Array[Label] = []
var _level_font := AppStyle.display_font(370)
var _level_texts: Dictionary[String, LevelText] = {}
var _level_scale := 1.0
var _title_weight := 325
var _title_units := 1
var _title_font_size := 18
var _focused_title_scale := 1.0 + GuiLayout.DEFAULT_DIAL_TITLE_ZOOM_PERCENT / 100.0
var _title_font := AppStyle.game_font(_title_weight, 1)
var _title_font_file := _title_font.base_font.duplicate() as FontFile
var _text_pixel_scale := 1.0
var _starlight := ColorRect.new()
var _arc_material := ShaderMaterial.new()
var _accent_color := NEUTRAL
var _halo := GradientTexture2D.new()
var _target_color := NEUTRAL
var _color_change: Tween
# A continuous, unwrapped slot lets a gesture cross the last song without jumping.
var _phase := 0.0
var _destination := 0
var _snap: Tween
var _pointer := NO_POINTER
var _press_position := Vector2.ZERO
var _pressed_at := 0
var _press_phase := 0.0
var _pressed_target := Vector2i(-1, BAR_TARGET)
var _dragged := false
var _return_tap_point := Vector2.INF
var _return_key: Key = KEY_NONE
var _return_input_until := 0
var _guard_burst := false
var _repeat_return_press := false


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var digits := _level_font.base_font.duplicate() as FontFile
	digits.generate_mipmaps = true
	digits.oversampling = 1.0
	_level_font.base_font = digits
	_title_font.base_font = _title_font_file
	set_text_pixel_scale(_text_pixel_scale)
	_arc_material.shader = ARC_SHADER
	_arc_material.set_shader_parameter("halo_radius", HALO_RADIUS)
	_arc_material.set_shader_parameter("slot_angle", SLOT_ANGLE)
	_starlight.material = _arc_material
	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, 0.16, 0.40, 0.70, 1.0])
	falloff.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.29), Color(1, 1, 1, 0.07), Color(1, 1, 1, 0)])
	_halo.gradient = falloff
	_halo.fill = GradientTexture2D.FILL_RADIAL
	_halo.fill_from = Vector2(0.5, 0.5)
	_halo.fill_to = Vector2(1.0, 0.5)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	accessibility_description = "위아래로 곡 선택, 좌우로 난이도 변경, 마름모를 눌러 다음 난이도 선택, 선택한 곡명을 눌러 열기"
	_starlight.color = _accent_color
	_starlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_starlight)
	for slot in MAX_VISIBLE:
		var panel := ColorRect.new()
		var surface := ShaderMaterial.new()
		surface.shader = PANEL_SHADER
		surface.set_shader_parameter("accent_color", _accent_color)
		surface.set_shader_parameter("margin", PANEL_MARGIN)
		panel.material = surface
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)
		_panels.append(panel)
		var label := Label.new()
		_style_title(label)
		label.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
		label.add_theme_color_override("font_color", Color.WHITE)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.clip_text = true
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(label)
		_labels.append(label)
	resized.connect(_refresh)
	_refresh()


func apply_nameplate_layout(layout: GuiLayout) -> void:
	var level_scale := layout.dial_level_scale_percent / 100.0
	if _level_scale != level_scale:
		_level_scale = level_scale
		queue_redraw()
	var units := GuiLayout.font_layout_units(layout.dial_title_size_pt, layout.dial_title_spacing)
	var font_size := roundi(layout.dial_title_size_pt * GuiLayout.PIXELS_PER_POINT * units)
	var spacing := roundi(layout.dial_title_spacing * units)
	var focus_scale := 1.0 + layout.dial_title_zoom_percent / 100.0
	var font_changed := (_title_weight != layout.dial_title_weight or _title_units != units
			or _title_font_size != font_size or _title_font.spacing_glyph != spacing)
	if not font_changed and _focused_title_scale == focus_scale:
		return
	_focused_title_scale = focus_scale
	if font_changed:
		_title_weight = layout.dial_title_weight
		_title_units = units
		_title_font_size = font_size
		_title_font = AppStyle.game_font(_title_weight, spacing)
		_title_font.base_font = _title_font_file
		set_text_pixel_scale(_text_pixel_scale)
		for label in _labels:
			_style_title(label)
	_refresh()


func set_text_pixel_scale(pixel_scale: float) -> void:
	_text_pixel_scale = pixel_scale
	# Sample fine strokes at twice the display resolution. All five labels
	# share this atlas as they move through fractional zoom levels.
	_title_font_file.oversampling = maxf(1.0, ceilf(2.0 * pixel_scale)) / _title_units
	queue_redraw()


func _style_title(label: Label) -> void:
	label.add_theme_font_override("font", _title_font)
	label.add_theme_font_size_override("font_size", _title_font_size)


func set_titles(titles: PackedStringArray, tracks: Array = [], difficulty: int = Difficulty.EASY) -> void:
	_stop_snap()
	_pointer = NO_POINTER
	_titles = titles.duplicate()
	_locked.resize(titles.size())
	_locked.fill(0)
	_charts.clear()
	_chart_order.clear()
	_selected_charts.clear()
	preferred_difficulty = difficulty
	if _diamond_change:
		_diamond_change.kill()
	_diamond_mix = 1.0
	_diamond_from.resize(_titles.size())
	for index in _titles.size():
		var charts: Array = tracks[index].get("charts", []) if index < tracks.size() else []
		_charts.append(charts)
		var playable: Array[int] = []
		for chart in charts.size():
			if str(charts[chart].get("error", "")).is_empty():
				playable.append(chart)
		# Keep the folder's default and original indices for playback. Only cycling
		# and matching use tier order, with file order breaking ties.
		_selected_charts.append(-1 if playable.is_empty() else playable[0])
		playable.sort_custom(func(a: int, b: int) -> bool:
			var left := Difficulty.index_of(charts[a])
			var right := Difficulty.index_of(charts[b])
			return a < b if left == right else left < right
		)
		_chart_order.append(playable)
		if preferred_difficulty >= 0:
			_selected_charts[index] = _matching_chart(index, preferred_difficulty)
	selected = 0 if not titles.is_empty() else -1
	_destination = 0
	_set_difficulty_color(false)
	_set_phase(0.0)
	_update_accessible_name()


func set_locked(rows: PackedByteArray) -> void:
	_locked = rows
	_refresh()
	_update_accessible_name()


func select_index(index: int, animated: bool = true) -> void:
	if index < 0 or index >= _titles.size():
		return
	var first := _first_slot()
	var offset := posmod(index - first, _titles.size())
	if offset < MAX_VISIBLE:
		_select_slot(first + offset, animated)
	else:
		var turn := roundi((_phase - index) / _titles.size())
		_select_slot(index + turn * _titles.size(), animated)


func move_selection(direction: int) -> void:
	if _titles.size() > 1:
		var origin := roundi(_phase) if _pointer != NO_POINTER and _dragged else _destination
		_select_slot(origin + direction, true)


func chart_index(song_index: int) -> int:
	return _selected_charts[song_index] if song_index >= 0 and song_index < _charts.size() else -1


func _matching_chart(song: int, difficulty: int) -> int:
	# Untiered songs keep their own selection. Otherwise the last playable
	# tier is the hardest fallback, even if an intermediate tier is missing.
	var fallback := chart_index(song)
	for chart: int in _chart_order[song]:
		var tier := Difficulty.index_of(_charts[song][chart])
		if tier == difficulty:
			return chart
		if tier >= 0:
			fallback = chart
	return fallback


func select_chart(song_index: int, chart: int, animated: bool = true) -> void:
	if song_index < 0 or song_index >= _charts.size() or chart < 0 or chart >= _charts[song_index].size():
		return
	if not str(_charts[song_index][chart].get("error", "")).is_empty():
		return
	var changed := chart_index(song_index) != chart
	if changed:
		_change_difficulty(song_index, chart, animated)
	if selected != song_index or not is_equal_approx(_phase, _destination):
		select_index(song_index, animated)
	_set_difficulty_color(animated)
	_update_accessible_name()
	queue_redraw()
	if changed:
		chart_changed.emit(song_index, chart)


func _change_difficulty(song: int, chart: int, animated: bool) -> void:
	var difficulty := Difficulty.index_of(_charts[song][chart])
	if difficulty >= 0:
		preferred_difficulty = difficulty
	# Capture each song's current tint before switching its number. A second
	# tap can arrive mid-fade, and the visible slots can move during the fade.
	if _diamond_change:
		_diamond_change.kill()
	for index in _charts.size():
		_diamond_from[index] = _diamond_color(index)
		if index == song:
			_selected_charts[index] = chart
		elif difficulty >= 0:
			_selected_charts[index] = _matching_chart(index, difficulty)
	_diamond_mix = 1.0
	if animated and is_visible_in_tree():
		_diamond_mix = 0.0
		_diamond_change = _color_tween()
		_diamond_change.tween_method(_tint_diamonds, 0.0, 1.0, COLOR_FADE_SECONDS)


func step_chart(direction: int, song: int = selected) -> void:
	if song < 0 or song >= _charts.size() or direction == 0:
		return
	var order := _chart_order[song]
	if order.is_empty():
		select_index(song)
		return
	var next := posmod(order.find(chart_index(song)) + signi(direction), order.size())
	select_chart(song, order[next])


func _select_slot(slot: int, animated: bool) -> void:
	_stop_snap()
	_pointer = NO_POINTER
	_destination = slot
	_highlight_slot(slot, animated)
	if animated and is_inside_tree() and not is_equal_approx(_phase, slot):
		_snap = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_snap.tween_method(_set_phase, _phase, float(slot), 0.18)
		_snap.tween_callback(_finish_snap)
	else:
		_finish_snap()


func _highlight_slot(slot: int, animated: bool) -> void:
	var index := posmod(slot, _titles.size())
	if index != selected:
		selected = index
		_update_accessible_name()
		selection_changed.emit(index)
	_set_difficulty_color(animated)


func _finish_snap() -> void:
	_snap = null
	_destination = selected
	_set_phase(float(_destination))
	settled.emit(selected)


func _stop_snap() -> void:
	if _snap:
		_snap.kill()
		_snap = null


func _set_phase(value: float) -> void:
	_phase = value
	_refresh()


func _first_slot() -> int:
	return floori(_phase + 1.0 - mini(MAX_VISIBLE, _titles.size()) * 0.5)


func _anchor_at(angle: float) -> Vector2:
	var radius := size.y * RADIUS_RATIO
	return Vector2(size.x * 0.20 + radius * (cos(angle) - 1.0), size.y * 0.5 + radius * sin(angle))


func _slot_rect(slot: float) -> Rect2:
	var distance := slot - _phase
	var anchor := _anchor_at(distance * SLOT_ANGLE)
	var height := size.y * lerpf(0.126, 0.142, _focus_weight(distance))
	var left := anchor.x + 15.0
	var right := size.x - 22.0 - (_anchor_at(0.0).x - anchor.x) * 0.5
	return Rect2(left, anchor.y - height * 0.5, right - _chart_pitch() - left, height)


func _chart_pitch() -> float:
	return minf(52.0, size.x * 0.10)


func _chart_cell(bar: Rect2) -> Rect2:
	return Rect2(bar.end.x, bar.position.y, _chart_pitch(), bar.size.y)


func bar_rect(index: int) -> Rect2:
	if index < 0 or index >= _titles.size():
		return Rect2()
	var first := _first_slot()
	var offset := posmod(index - first, _titles.size())
	return _slot_rect(first + offset) if offset < MAX_VISIBLE else Rect2()


func diamond_rect(song_index: int) -> Rect2:
	var bar := bar_rect(song_index)
	return _chart_cell(bar) if bar.has_area() else Rect2()


func _target_at(point: Vector2) -> Vector2i:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return Vector2i(-1, BAR_TARGET)
	var first := _first_slot()
	for offset in mini(MAX_VISIBLE, _titles.size()):
		var slot := first + offset
		var bar := _slot_rect(slot)
		var index := posmod(slot, _titles.size())
		if _chart_cell(bar).has_point(point):
			return Vector2i(index, DIAMOND_TARGET)
		if bar.grow(3.0).has_point(point):
			return Vector2i(index, BAR_TARGET)
	return Vector2i(-1, BAR_TARGET)


func index_at(point: Vector2) -> int:
	return _target_at(point).x


func is_diamond_at(point: Vector2) -> bool:
	return _target_at(point).y == DIAMOND_TARGET


func _focus_weight(distance: float) -> float:
	return 1.0 - smoothstep(0.0, 0.88, absf(distance))


func _edge_opacity(distance: float) -> float:
	return 1.0 - smoothstep(2.05, 2.50, absf(distance))


func _chart_color(song: int, chart: int) -> Color:
	if chart < 0:
		return NEUTRAL
	var difficulty := Difficulty.index_of(_charts[song][chart])
	# Keep the original slot palette for charts authored before difficulty was editable.
	var color_index := difficulty if difficulty >= 0 else chart
	return Difficulty.COLORS[color_index] if color_index < Difficulty.COLORS.size() else NEUTRAL


func _color_tween() -> Tween:
	return create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _diamond_color(song: int) -> Color:
	var target := _chart_color(song, chart_index(song))
	return _diamond_from[song].lerp(target, _diamond_mix) if _diamond_mix < 1.0 else target


func _tint_diamonds(amount: float) -> void:
	_diamond_mix = amount
	queue_redraw()


func _set_difficulty_color(animated: bool) -> void:
	var next := _chart_color(selected, chart_index(selected))
	if next == _target_color and (animated or _accent_color == next):
		return
	if _color_change:
		_color_change.kill()
	_target_color = next
	if not animated or not is_visible_in_tree():
		_tint_dial(next)
		return
	_color_change = _color_tween()
	_color_change.tween_method(_tint_dial, _accent_color, next, COLOR_FADE_SECONDS)


func _tint_dial(color: Color) -> void:
	_accent_color = color
	_starlight.color = color
	for panel in _panels:
		panel.material.set_shader_parameter("accent_color", color)
	accent_color_changed.emit(color)
	queue_redraw()


func _refresh() -> void:
	queue_redraw()
	_starlight.visible = not _titles.is_empty()
	var anchor := _anchor_at(0.0)
	_starlight.size = Vector2(anchor.x + HALO_RADIUS, size.y)
	_arc_material.set_shader_parameter("star_center", anchor)
	_arc_material.set_shader_parameter("arc_radius", size.y * RADIUS_RATIO)
	var ticks := PackedVector2Array()
	ticks.resize(MAX_VISIBLE)
	# Shape the same characters throughout the arc, with enough room for the
	# enlarged title beside the center plate's play arrow.
	var center_width := _slot_rect(_phase).size.x - NAMEPLATE_TEXT_INSET - PLAY_ARROW_SPACE
	var title_width := maxf(0.0, center_width) / _focused_title_scale
	var first := _first_slot()
	for i in _labels.size():
		var label := _labels[i]
		var panel := _panels[i]
		label.visible = i < _titles.size()
		panel.visible = label.visible
		if not label.visible:
			continue
		var slot := first + i
		var song := posmod(slot, _titles.size())
		var distance := slot - _phase
		var rect := _slot_rect(slot)
		var focus := _focus_weight(distance)
		var opacity := _edge_opacity(distance)
		ticks[i] = Vector2(distance * SLOT_ANGLE, opacity * (1.0 - focus))
		panel.position = rect.position - Vector2.ONE * PANEL_MARGIN
		panel.size = rect.size + Vector2.ONE * PANEL_MARGIN * 2.0
		panel.modulate.a = opacity
		panel.material.set_shader_parameter("bar_size", rect.size)
		panel.material.set_shader_parameter("focus_amount", focus)
		panel.material.set_shader_parameter("playable", chart_index(song) >= 0)
		panel.material.set_shader_parameter("locked", bool(_locked[song]))
		var title_scale := lerpf(1.0, _focused_title_scale, focus)
		label.text = _titles[song]
		label.scale = Vector2.ONE * (title_scale / _title_units)
		label.position = rect.position + Vector2(NAMEPLATE_TEXT_INSET, 0)
		label.size = Vector2(title_width, rect.size.y / title_scale) * _title_units
		label.modulate = Color(Color("dce0ed").lerp(Color.WHITE, focus), opacity)
	_arc_material.set_shader_parameter("ticks", ticks)


func _draw() -> void:
	if _titles.is_empty():
		return
	var first := _first_slot()
	for offset in mini(MAX_VISIBLE, _titles.size()):
		var slot := first + offset
		var song := posmod(slot, _titles.size())
		var chart := chart_index(song)
		var distance := slot - _phase
		var focus := _focus_weight(distance)
		var accent := Color("807c88")
		var level: Variant = null
		if chart >= 0:
			level = preview_level if preview_level > 0 else _charts[song][chart].get("difficulty_level")
			accent = _diamond_color(song).lerp(_accent_color, focus)
		_draw_diamond(_chart_cell(_slot_rect(slot)), accent, focus if chart >= 0 else 0.0, level, _edge_opacity(distance))


func _draw_diamond(cell: Rect2, accent: Color, focus: float, level: Variant, edge_opacity: float) -> void:
	var at := cell.get_center()
	var radius := minf(cell.size.x, cell.size.y) * lerpf(0.315, 0.445, focus)
	var rim_opacity := edge_opacity * lerpf(0.43, 1.0, focus)
	if focus > 0.0:
		var glow_size := Vector2.ONE * radius * 3.7
		draw_texture_rect(_halo, Rect2(at - glow_size * 0.5, glow_size), false, Color(accent, rim_opacity * focus * 0.58))
	var points := PackedVector2Array([at + Vector2.UP * radius, at + Vector2.RIGHT * radius,
		at + Vector2.DOWN * radius, at + Vector2.LEFT * radius, at + Vector2.UP * radius])
	var base := Color("101522")
	var fill := base.lerp(accent, focus)
	# Keep the fine rim quiet, but shield the digits from bright cover details.
	var fill_alpha := edge_opacity * lerpf(0.90, 1.0, focus)
	draw_colored_polygon(points.slice(0, -1), Color(fill, fill_alpha))
	draw_polyline(points, Color(accent, rim_opacity), lerpf(1.0, 1.4, focus), true)
	# Choose the more legible solid ink as the fill brightens. Blending the
	# inks together would erase the level wherever the two colors cross.
	var background := base.lerp(fill, fill_alpha)
	var has_level := level != null and not str(level).strip_edges().is_empty()
	var opacity := edge_opacity * lerpf(0.96, 1.0, focus) if has_level else rim_opacity
	var light := accent.lerp(Color.WHITE, 0.28 * focus)
	var dark := Color("171821")
	var luminance := background.srgb_to_linear().get_luminance() + 0.05
	var light_contrast := (background.lerp(light, opacity).srgb_to_linear().get_luminance() + 0.05) / luminance
	var dark_contrast := luminance / (background.lerp(dark, opacity).srgb_to_linear().get_luminance() + 0.05)
	var ink := Color(light if light_contrast > dark_contrast else dark, opacity)
	if not has_level:
		var line_width := lerpf(1.4, 2.0, focus)
		draw_line(at - Vector2(4, 0), at + Vector2(4, 0), ink, line_width, true)
	else:
		var number := str(level) if int(level) <= Difficulty.MAX_BADGE_LEVEL else "…"
		_draw_level(number, at, radius, ink, focus)


func _measure_level(number: String) -> LevelText:
	# Use the visible glyph bounds, excluding side bearings and line spacing.
	var text := TextServerManager.get_primary_interface()
	var face := _level_font.get_rids()[0]
	var size_key := Vector2i(LEVEL_FONT_SIZE, 0)
	var label := LevelText.new()
	var pen := Vector2.ZERO
	for i in number.length():
		var glyph := text.font_get_glyph_index(face, LEVEL_FONT_SIZE, number.unicode_at(i), 0)
		var offset := text.font_get_glyph_offset(face, size_key, glyph)
		var rect := Rect2(pen + offset, text.font_get_glyph_size(face, size_key, glyph))
		label.bounds = rect if i == 0 else label.bounds.merge(rect)
		label.glyphs.append(glyph)
		label.positions.append(pen)
		pen.x += text.font_get_glyph_advance(face, LEVEL_FONT_SIZE, glyph).x
	return label


func _draw_level(number: String, center: Vector2, radius: float, ink: Color, focus: float) -> void:
	if not _level_texts.has(number):
		_level_texts[number] = _measure_level(number)
	var label := _level_texts[number]
	var size_px := label.bounds.size
	var factor := minf(radius * 0.94 / LEVEL_FONT_SIZE, radius * 1.30 / size_px.x)
	if number != "…":
		# The corners of a centered rectangle reach the diamond at w + h = 2r.
		var limit := maxf(factor, 1.84 * radius / (size_px.x + size_px.y))
		# On small screens keep the counters of neighboring 6s and 9s open.
		var compact := 1.0 - smoothstep(0.60, 1.0, _text_pixel_scale)
		var scale_boost := 1.0 + 0.32 * compact * (1.0 - focus)
		factor = minf(factor * _level_scale * scale_boost, limit)
	draw_set_transform(center - label.bounds.get_center() * factor, 0.0, Vector2.ONE * factor)
	var text := TextServerManager.get_primary_interface()
	var face := _level_font.get_rids()[0]
	for i in label.glyphs.size():
		text.font_draw_glyph(face, get_canvas_item(), LEVEL_FONT_SIZE, label.positions[i], label.glyphs[i], ink)
	draw_set_transform_matrix(Transform2D.IDENTITY)


func _gui_input(event: InputEvent) -> void:
	if _titles.is_empty():
		return
	# The project enables mouse emulation on touch devices. Handle the native
	# finger only, so releasing it cannot also activate the song as a mouse tap.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_begin_pointer(MOUSE_POINTER, event.position)
			else:
				_end_pointer(MOUSE_POINTER, event.position, event.canceled)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
			_return_input_until = 0
			move_selection(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
		else:
			return
	elif event is InputEventMouseMotion and _pointer == MOUSE_POINTER:
		_move_pointer(MOUSE_POINTER, event.position)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_begin_pointer(event.index, event.position)
		else:
			_end_pointer(event.index, event.position, event.canceled)
	elif event is InputEventScreenDrag:
		_move_pointer(event.index, event.position)
	elif event.is_action_pressed("ui_down", true):
		move_selection(1)
	elif event.is_action_pressed("ui_up", true):
		move_selection(-1)
	elif event.is_action_pressed("ui_right", true) or event.is_action_pressed("ui_left", true):
		step_chart(1 if event.is_action_pressed("ui_right", true) else -1)
	elif event.is_action_pressed("ui_accept"):
		# The listener may replace this node with the player synchronously.
		accept_event()
		activated.emit(selected)
		return
	else:
		return
	accept_event()


func ignore_repeated_return_input(viewport_point: Vector2, key: Key, guard_burst := false) -> void:
	if not viewport_point.is_finite() and key == KEY_NONE:
		return
	_return_tap_point = viewport_point
	_return_key = key
	_guard_burst = guard_burst
	# Library layout and its first render can take longer than a double tap.
	# Protect the handoff immediately, then start the interval on its first frame.
	_return_input_until = -1
	await get_tree().process_frame
	if _return_input_until == -1:
		_return_input_until = Time.get_ticks_msec() + RETURN_DOUBLE_TAP_MS


func _in_return_window() -> bool:
	return _return_input_until < 0 or Time.get_ticks_msec() < _return_input_until


func _input(event: InputEvent) -> void:
	if _return_input_until == 0 or not event.is_pressed():
		return
	if event is InputEventKey:
		var key: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if key == _return_key and _in_return_window():
			get_viewport().set_input_as_handled()
			if _guard_burst:
				return
		_return_input_until = 0
	elif event is InputEventJoypadButton:
		_return_input_until = 0


func _begin_pointer(pointer: int, point: Vector2) -> void:
	if _pointer != NO_POINTER:
		return
	_stop_snap()
	_pointer = pointer
	_press_position = point
	_pressed_at = Time.get_ticks_msec()
	var viewport_point := get_global_transform_with_canvas() * point
	_repeat_return_press = _in_return_window() and viewport_point.distance_to(_return_tap_point) <= DRAG_SLOP
	if not (_repeat_return_press and _guard_burst):
		_return_input_until = 0
	_press_phase = _phase
	_pressed_target = _target_at(point)
	_dragged = false
	grab_focus()


func _move_pointer(pointer: int, point: Vector2) -> void:
	if _pointer != pointer:
		return
	if not _dragged and point.distance_to(_press_position) > DRAG_SLOP:
		_return_input_until = 0
		_dragged = true
	if _dragged and _titles.size() > 1:
		var pitch := maxf(1.0, size.y * RADIUS_RATIO * sin(SLOT_ANGLE))
		var next_phase := _press_phase + (_press_position.y - point.y) / pitch
		if roundi(_phase) == _destination and roundi(next_phase) != _destination:
			dragged_off_selection.emit()
		_highlight_slot(roundi(next_phase), true)
		_set_phase(next_phase)


func _end_pointer(pointer: int, point: Vector2, canceled: bool) -> void:
	if _pointer != pointer:
		return
	_move_pointer(pointer, point)
	_pointer = NO_POINTER
	if canceled:
		_select_slot(_destination, true)
	elif _dragged:
		_select_slot(roundi(_phase), true)
	elif not _repeat_return_press and _pressed_target.x >= 0 and _pressed_target == _target_at(point) and Time.get_ticks_msec() - _pressed_at <= MAX_TAP_MS:
		_tap_target(_pressed_target)
	else:
		_select_slot(_destination, true)


func _tap_target(target: Vector2i) -> void:
	var song := target.x
	if target.y == BAR_TARGET:
		if song == selected and is_equal_approx(_phase, _destination):
			activated.emit(selected)
		else:
			select_index(song)
	else:
		step_chart(1, song)


func _update_accessible_name() -> void:
	accessibility_name = "곡 선택" if selected < 0 else "곡 선택 · " + _titles[selected]
	if selected >= 0 and _locked[selected]:
		accessibility_name += " · 잠김 · 정식판 구매 또는 복원"
	var chart := chart_index(selected)
	if chart >= 0:
		var entry: Dictionary = _charts[selected][chart]
		var difficulty := Difficulty.index_of(entry)
		accessibility_name += " · " + (Difficulty.LABELS[difficulty] if difficulty >= 0 else str(entry.get("name", "")))
		if entry.has("difficulty_level"):
			accessibility_name += " · 레벨 %d" % entry.difficulty_level


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _pointer != NO_POINTER and (what == NOTIFICATION_APPLICATION_FOCUS_OUT or not is_visible_in_tree()):
			_select_slot(_destination, false)
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE and selected >= 0:
		var id := get_accessibility_element()
		DisplayServer.accessibility_update_set_role(id, DisplayServer.ROLE_SPIN_BUTTON)
		DisplayServer.accessibility_update_set_value(id, accessibility_name)
		DisplayServer.accessibility_update_add_action(id, DisplayServer.ACTION_INCREMENT, func(_data: Variant) -> void: move_selection(1))
		DisplayServer.accessibility_update_add_action(id, DisplayServer.ACTION_DECREMENT, func(_data: Variant) -> void: move_selection(-1))
		DisplayServer.accessibility_update_add_action(id, DisplayServer.ACTION_CLICK, func(_data: Variant) -> void: activated.emit(selected))
