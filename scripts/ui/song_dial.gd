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

var selected := -1
var _titles := PackedStringArray()
var _charts: Array[Array] = []
var _selected_charts := PackedInt32Array()
var _panels: Array[ColorRect] = []
var _labels: Array[Label] = []
var _level_font := AppStyle.game_font(500)
var _title_weight := 325
var _title_units := 1
var _title_font_size := 18
var _focused_title_scale := 1.0 + GuiLayout.DEFAULT_DIAL_TITLE_ZOOM_PERCENT / 100.0
var _title_font := AppStyle.game_font(_title_weight, 1)
var _title_font_file := _title_font.base_font.duplicate() as FontFile
var _title_pixel_scale := 1.0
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
var _return_tap_point := Vector2.ZERO
var _return_tap_until := 0


func _init() -> void:
	_title_font.base_font = _title_font_file
	set_title_pixel_scale(_title_pixel_scale)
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
		set_title_pixel_scale(_title_pixel_scale)
		for label in _labels:
			_style_title(label)
	_refresh()


func set_title_pixel_scale(pixel_scale: float) -> void:
	_title_pixel_scale = pixel_scale
	# Sample fine strokes at twice the display resolution. All five labels
	# share this atlas as they move through fractional zoom levels.
	_title_font_file.oversampling = maxf(1.0, ceilf(2.0 * pixel_scale)) / _title_units


func _style_title(label: Label) -> void:
	label.add_theme_font_override("font", _title_font)
	label.add_theme_font_size_override("font_size", _title_font_size)


func set_titles(titles: PackedStringArray, tracks: Array = []) -> void:
	_stop_snap()
	_pointer = NO_POINTER
	_titles = titles.duplicate()
	_charts.clear()
	_selected_charts.clear()
	for index in _titles.size():
		var charts: Array = tracks[index].get("charts", []) if index < tracks.size() else []
		_charts.append(charts)
		var playable := -1
		for chart in charts.size():
			if str(charts[chart].get("error", "")).is_empty():
				playable = chart
				break
		_selected_charts.append(playable)
	selected = 0 if not titles.is_empty() else -1
	_destination = 0
	_set_difficulty_color(false)
	_set_phase(0.0)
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


func select_chart(song_index: int, chart: int, animated: bool = true) -> void:
	if song_index < 0 or song_index >= _charts.size() or chart < 0 or chart >= _charts[song_index].size():
		return
	if not str(_charts[song_index][chart].get("error", "")).is_empty():
		return
	var changed := chart_index(song_index) != chart
	_selected_charts[song_index] = chart
	if selected != song_index or not is_equal_approx(_phase, _destination):
		select_index(song_index, animated)
	_set_difficulty_color(animated)
	_update_accessible_name()
	queue_redraw()
	if changed:
		chart_changed.emit(song_index, chart)


func step_chart(direction: int, song: int = selected) -> void:
	if song < 0 or song >= _charts.size() or direction == 0:
		return
	var charts := _charts[song]
	var chart := chart_index(song)
	for attempt in charts.size():
		chart = posmod(chart + signi(direction), charts.size())
		if str(charts[chart].get("error", "")).is_empty():
			select_chart(song, chart)
			return
	select_index(song)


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
	_color_change = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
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
		var opacity := _edge_opacity(distance) * lerpf(0.43, 1.0, focus)
		var accent := Color("807c88")
		var level: Variant = null
		if chart >= 0:
			level = _charts[song][chart].get("difficulty_level")
			accent = _chart_color(song, chart).lerp(_accent_color, focus)
		_draw_diamond(_chart_cell(_slot_rect(slot)), accent, focus if chart >= 0 else 0.0, level, opacity)


func _draw_diamond(cell: Rect2, accent: Color, focus: float, level: Variant, opacity: float) -> void:
	var at := cell.get_center()
	var radius := minf(cell.size.x, cell.size.y) * lerpf(0.315, 0.445, focus)
	if focus > 0.0:
		var glow_size := Vector2.ONE * radius * 3.7
		draw_texture_rect(_halo, Rect2(at - glow_size * 0.5, glow_size), false, Color(accent, opacity * focus * 0.58))
	var points := PackedVector2Array([at + Vector2.UP * radius, at + Vector2.RIGHT * radius,
		at + Vector2.DOWN * radius, at + Vector2.LEFT * radius, at + Vector2.UP * radius])
	var base := Color("101522")
	var fill := base.lerp(accent, focus)
	var fill_alpha := opacity * lerpf(0.60, 1.0, focus)
	draw_colored_polygon(points.slice(0, -1), Color(fill, fill_alpha))
	draw_polyline(points, Color(accent, opacity), lerpf(1.0, 1.4, focus), true)
	# Choose the more legible solid ink as the fill brightens. Blending the
	# inks together would erase the level wherever the two colors cross.
	var background := base.lerp(fill, fill_alpha)
	var light := accent.lerp(Color.WHITE, 0.28 * focus)
	var dark := Color("171821")
	var luminance := background.srgb_to_linear().get_luminance() + 0.05
	var light_contrast := (background.lerp(light, opacity).srgb_to_linear().get_luminance() + 0.05) / luminance
	var dark_contrast := luminance / (background.lerp(dark, opacity).srgb_to_linear().get_luminance() + 0.05)
	var ink := Color(light if light_contrast > dark_contrast else dark, opacity)
	if level == null or str(level).strip_edges().is_empty():
		var line_width := lerpf(1.4, 2.0, focus)
		draw_line(at - Vector2(4, 0), at + Vector2(4, 0), ink, line_width, true)
	else:
		var number := str(level) if int(level) <= Difficulty.MAX_BADGE_LEVEL else "…"
		var font_size := maxi(10, roundi(radius * 0.89))
		var text_width := _level_font.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if text_width > radius * 1.30:
			font_size = maxi(1, floori(font_size * radius * 1.30 / text_width))
		var baseline := (_level_font.get_ascent(font_size) - _level_font.get_descent(font_size)) * 0.5
		var text_origin := Vector2(cell.position.x, at.y + baseline)
		draw_string(_level_font, text_origin, number, HORIZONTAL_ALIGNMENT_CENTER, cell.size.x, font_size, ink)


func _gui_input(event: InputEvent) -> void:
	if _titles.is_empty():
		return
	# The project enables mouse emulation on touch devices. Handle the native
	# finger only, so releasing it cannot also activate the song as a mouse tap.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventKey or event is InputEventJoypadButton:
		_return_tap_until = 0
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_begin_pointer(MOUSE_POINTER, event.position)
			else:
				_end_pointer(MOUSE_POINTER, event.position, event.canceled)
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
			_return_tap_until = 0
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
		activated.emit(selected)
	else:
		return
	accept_event()


func ignore_repeated_return_tap(viewport_point: Vector2) -> void:
	_return_tap_point = get_global_transform_with_canvas().affine_inverse() * viewport_point
	_return_tap_until = Time.get_ticks_msec() + RETURN_DOUBLE_TAP_MS


func _begin_pointer(pointer: int, point: Vector2) -> void:
	if _pointer != NO_POINTER:
		return
	_stop_snap()
	_pointer = pointer
	_press_position = point
	_pressed_at = Time.get_ticks_msec()
	if point.distance_to(_return_tap_point) > DRAG_SLOP:
		_return_tap_until = 0
	_press_phase = _phase
	_pressed_target = _target_at(point)
	_dragged = false
	grab_focus()


func _move_pointer(pointer: int, point: Vector2) -> void:
	if _pointer != pointer:
		return
	if not _dragged and point.distance_to(_press_position) > DRAG_SLOP:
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
	var repeated_tap := Time.get_ticks_msec() < _return_tap_until and point.distance_to(_return_tap_point) <= DRAG_SLOP
	_return_tap_until = 0
	if canceled:
		_select_slot(_destination, true)
	elif _dragged:
		_select_slot(roundi(_phase), true)
	elif not repeated_tap and _pressed_target.x >= 0 and _pressed_target == _target_at(point) and Time.get_ticks_msec() - _pressed_at <= MAX_TAP_MS:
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
