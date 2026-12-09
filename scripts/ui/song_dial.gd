extends Control

signal selection_changed(index: int)
signal settled(index: int)
signal activated(index: int)
signal chart_changed(song_index: int, chart_index: int)

const MAX_VISIBLE := 5
const SLOT_ANGLE := 0.325
const RADIUS_RATIO := 0.60
const DRAG_SLOP := 8.0
const MAX_TAP_MS := 500
const NO_POINTER := -2
const MOUSE_POINTER := -1
const CHART_COLORS := [GameGrid.TEAL, GameGrid.VIOLET, GuiLayout.TWO_BEAT_LIGHT, AppStyle.RED]
const CHARTS_PER_PAGE := 4
const BAR_TARGET := -1
const PAGE_TARGET := -2
const PANEL_MARGIN := 8.0
const PANEL_SHADER := preload("res://scripts/ui/song_dial_panel.gdshader")
const ACCENT_STOPS := [0.0, 0.20, 0.45, 0.72, 1.0]
const NEUTRAL := Color("b7b7c6")

var selected := -1
var _titles := PackedStringArray()
var _charts: Array[Array] = []
var _selected_charts := PackedInt32Array()
var _first_charts := PackedInt32Array()
var _panels: Array[ColorRect] = []
var _labels: Array[Label] = []
var _level_font := AppStyle.game_font(500)
var _title_font := AppStyle.game_font(390, 1)
var _selected_font := AppStyle.game_font(520, 1)
var _accent := Gradient.new()
var _accent_strip := GradientTexture1D.new()
var _halo := GradientTexture2D.new()
var _target_color := NEUTRAL
var _color_change: Tween
var _star_flash := 0.0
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


func _init() -> void:
	_accent.offsets = PackedFloat32Array(ACCENT_STOPS)
	_accent.colors = PackedColorArray([NEUTRAL, NEUTRAL, NEUTRAL, NEUTRAL, NEUTRAL])
	_accent_strip.gradient = _accent
	_accent_strip.width = 64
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
	accessibility_description = "위아래로 곡 선택, 좌우 또는 다이아몬드로 채보 선택, 선택한 곡명을 눌러 열기"
	for slot in MAX_VISIBLE:
		var panel := ColorRect.new()
		var surface := ShaderMaterial.new()
		surface.shader = PANEL_SHADER
		surface.set_shader_parameter("accent_strip", _accent_strip)
		surface.set_shader_parameter("margin", PANEL_MARGIN)
		panel.material = surface
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(panel)
		_panels.append(panel)
		var label := Label.new()
		label.add_theme_font_override("font", _title_font)
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_font_size_override("font_size", 21)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.clip_text = true
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(label)
		_labels.append(label)
	resized.connect(_refresh)
	_refresh()


func set_titles(titles: PackedStringArray, tracks: Array = []) -> void:
	_stop_snap()
	_pointer = NO_POINTER
	_titles = titles.duplicate()
	_charts.clear()
	_selected_charts.clear()
	_first_charts.clear()
	for index in _titles.size():
		var charts: Array = tracks[index].get("charts", []) if index < tracks.size() else []
		_charts.append(charts)
		var playable := -1
		for chart in charts.size():
			if str(charts[chart].get("error", "")).is_empty():
				playable = chart
				break
		_selected_charts.append(playable)
		_first_charts.append(_page_start(playable))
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
		_select_slot(_destination + direction, true)


func _page_start(chart: int) -> int:
	return maxi(0, chart - posmod(chart, CHARTS_PER_PAGE))


func chart_index(song_index: int) -> int:
	return _selected_charts[song_index] if song_index >= 0 and song_index < _charts.size() else -1


func select_chart(song_index: int, chart: int, animated: bool = true) -> void:
	if song_index < 0 or song_index >= _charts.size() or chart < 0 or chart >= _charts[song_index].size():
		return
	if not str(_charts[song_index][chart].get("error", "")).is_empty():
		return
	var changed := chart_index(song_index) != chart
	_selected_charts[song_index] = chart
	_first_charts[song_index] = _page_start(chart)
	if selected != song_index or not is_equal_approx(_phase, _destination):
		select_index(song_index, animated)
	_set_difficulty_color(animated)
	_update_accessible_name()
	queue_redraw()
	if changed:
		chart_changed.emit(song_index, chart)


func step_chart(direction: int) -> void:
	if selected < 0 or _charts[selected].is_empty() or direction == 0:
		return
	var chart := chart_index(selected)
	for attempt in _charts[selected].size():
		chart = posmod(chart + signi(direction), _charts[selected].size())
		if str(_charts[selected][chart].get("error", "")).is_empty():
			select_chart(selected, chart)
			return


func _select_slot(slot: int, animated: bool) -> void:
	_stop_snap()
	_pointer = NO_POINTER
	_destination = slot
	var index := posmod(slot, _titles.size())
	if index != selected:
		selected = index
		_update_accessible_name()
		selection_changed.emit(index)
	_set_difficulty_color(animated)
	if animated and is_inside_tree() and not is_equal_approx(_phase, slot):
		_snap = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_snap.tween_method(_set_phase, _phase, float(slot), 0.18)
		_snap.tween_callback(_finish_snap)
	else:
		_finish_snap()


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


func _slot_rect(slot: int) -> Rect2:
	var distance := slot - _phase
	var anchor := _anchor_at(distance * SLOT_ANGLE)
	var height := size.y * lerpf(0.126, 0.142, _focus_weight(distance))
	var chart_count := _charts[posmod(slot, _titles.size())].size()
	var strip_width := _chart_pitch() * mini(CHARTS_PER_PAGE, chart_count)
	if chart_count > CHARTS_PER_PAGE:
		strip_width += _page_width()
	var left := anchor.x + 15.0
	var right := size.x - 22.0 - (_anchor_at(0.0).x - anchor.x) * 0.5
	return Rect2(left, anchor.y - height * 0.5, right - strip_width - left, height)


func _chart_pitch() -> float:
	return minf(52.0, size.x * 0.10)


func _page_width() -> float:
	return _chart_pitch() * 0.76


func _chart_cell(bar: Rect2, column: int) -> Rect2:
	var pitch := _chart_pitch()
	return Rect2(bar.end.x + column * pitch, bar.position.y, pitch, bar.size.y)


func _page_cell(bar: Rect2) -> Rect2:
	return Rect2(bar.end.x + CHARTS_PER_PAGE * _chart_pitch(), bar.position.y, _page_width(), bar.size.y)


func bar_rect(index: int) -> Rect2:
	if index < 0 or index >= _titles.size():
		return Rect2()
	var first := _first_slot()
	var offset := posmod(index - first, _titles.size())
	return _slot_rect(first + offset) if offset < MAX_VISIBLE else Rect2()


func diamond_rect(song_index: int, chart: int) -> Rect2:
	var bar := bar_rect(song_index)
	if not bar.has_area() or chart < 0 or chart >= _charts[song_index].size():
		return Rect2()
	var column := chart - _first_charts[song_index]
	return _chart_cell(bar, column) if column >= 0 and column < CHARTS_PER_PAGE else Rect2()


func overflow_rect(song_index: int) -> Rect2:
	var bar := bar_rect(song_index)
	return _page_cell(bar) if bar.has_area() and _charts[song_index].size() > CHARTS_PER_PAGE else Rect2()


func _target_at(point: Vector2) -> Vector2i:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return Vector2i(-1, BAR_TARGET)
	var first := _first_slot()
	for offset in mini(MAX_VISIBLE, _titles.size()):
		var slot := first + offset
		var bar := _slot_rect(slot)
		var index := posmod(slot, _titles.size())
		if point.x >= bar.end.x and point.y >= bar.position.y and point.y < bar.end.y:
			var column := floori((point.x - bar.end.x) / _chart_pitch())
			var chart := _first_charts[index] + column
			if column < CHARTS_PER_PAGE and chart < _charts[index].size():
				return Vector2i(index, chart)
			if _charts[index].size() > CHARTS_PER_PAGE and _page_cell(bar).has_point(point):
				return Vector2i(index, PAGE_TARGET)
		if bar.grow(3.0).has_point(point):
			return Vector2i(index, BAR_TARGET)
	return Vector2i(-1, BAR_TARGET)


func index_at(point: Vector2) -> int:
	return _target_at(point).x


func _focus_weight(distance: float) -> float:
	return 1.0 - smoothstep(0.0, 0.88, absf(distance))


func _edge_opacity(distance: float) -> float:
	return 1.0 - smoothstep(2.05, 2.50, absf(distance))


func _chart_color(chart: int) -> Color:
	return CHART_COLORS[chart] if chart >= 0 and chart < CHART_COLORS.size() else NEUTRAL


func _set_difficulty_color(animated: bool) -> void:
	var next := _chart_color(chart_index(selected))
	if next == _target_color and (animated or _color_change == null or not _color_change.is_running()):
		return
	if _color_change:
		_color_change.kill()
	_target_color = next
	var previous := _accent.colors
	if not animated or not is_visible_in_tree():
		_tint_dial(0.30, previous)
		return
	_color_change = create_tween()
	_color_change.tween_method(_tint_dial.bind(previous), 0.0, 0.30, 0.30)


func _tint_dial(elapsed: float, previous: PackedColorArray) -> void:
	# The first stop feeds the star; later stops sit progressively farther along the panel.
	# Retargeting samples every stop so a second quick tap continues the travelling light.
	var colors := PackedColorArray()
	for i in ACCENT_STOPS.size():
		var start: float = 0.18 * ACCENT_STOPS[i]
		var blend := smoothstep(start, start + 0.12, elapsed)
		colors.append(previous[i].lerp(_target_color, blend))
	_accent.colors = colors
	_star_flash = sin(PI * clampf(elapsed / 0.16, 0.0, 1.0))
	queue_redraw()


func _refresh() -> void:
	queue_redraw()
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
		panel.position = rect.position - Vector2.ONE * PANEL_MARGIN
		panel.size = rect.size + Vector2.ONE * PANEL_MARGIN * 2.0
		panel.modulate.a = opacity
		panel.material.set_shader_parameter("bar_size", rect.size)
		panel.material.set_shader_parameter("focus_amount", focus)
		panel.material.set_shader_parameter("playable", chart_index(song) >= 0)
		var inset := lerpf(24.0, 32.0, focus)
		label.text = _titles[song]
		label.add_theme_font_override("font", _selected_font if focus > 0.55 else _title_font)
		label.add_theme_font_size_override("font_size", roundi(lerpf(21.0, 24.0, focus)))
		label.position = rect.position + Vector2(inset, 0)
		label.size = rect.size - Vector2(inset + lerpf(18.0, 42.0, focus), 0)
		label.modulate = Color(Color("dce0ed").lerp(Color.WHITE, focus), opacity)


func _draw() -> void:
	if _titles.is_empty():
		return
	var accent := _accent.get_color(0)
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	for step in 73:
		var angle := lerpf(-1.03, 1.03, step / 72.0)
		points.append(_anchor_at(angle))
		colors.append(Color(accent, 0.88 * (1.0 - smoothstep(0.68, 1.03, absf(angle)))))
	draw_polyline_colors(points, colors, 1.35, true)
	var first := _first_slot()
	for offset in mini(MAX_VISIBLE, _titles.size()):
		var slot := first + offset
		var distance := slot - _phase
		var angle := distance * SLOT_ANGLE
		var point := _anchor_at(angle)
		var opacity := _edge_opacity(distance) * (1.0 - _focus_weight(distance))
		draw_line(point - Vector2.from_angle(angle) * 10.0, point, Color(accent, opacity * 0.78), 1.4, true)
		_draw_charts(_slot_rect(slot), posmod(slot, _titles.size()), distance)
	var at := _anchor_at(0.0)
	var radius := 22.0 + 4.0 * _star_flash
	draw_texture_rect(_halo, Rect2(at - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), false, Color(accent, 0.85))
	draw_circle(at, 4.6, accent, true, -1.0, true)
	var core := accent.lerp(Color.WHITE, 0.76 + 0.24 * _star_flash)
	draw_circle(at, 2.8, core, true, -1.0, true)
	var points_star := PackedVector2Array()
	for ray in 8:
		var length := 8.0 + _star_flash if ray % 2 == 0 else 1.65
		points_star.append(at + Vector2.from_angle(ray * TAU / 8.0) * length)
	draw_colored_polygon(points_star, Color(core, 0.85))


func _draw_charts(bar: Rect2, song: int, distance: float) -> void:
	var first := _first_charts[song]
	var count := mini(CHARTS_PER_PAGE, _charts[song].size() - first)
	if count == 0:
		return
	var opacity := _edge_opacity(distance)
	for column in count:
		var chart := first + column
		var cell := _chart_cell(bar, column)
		var accent := _chart_color(chart)
		var active := chart == chart_index(song) and song == selected
		var entry: Dictionary = _charts[song][chart]
		if not str(entry.get("error", "")).is_empty():
			accent = Color("807c88")
		_draw_diamond(cell, accent, active, entry.get("difficulty_level"), opacity)
	if _charts[song].size() > CHARTS_PER_PAGE:
		var at := _page_cell(bar).get_center()
		var ink := Color(Color("ece6f3"), opacity)
		for dot in [-1, 0, 1]:
			draw_circle(at + Vector2(dot * 5.0, 0), 1.6, ink, true, -1, true)


func _draw_diamond(cell: Rect2, accent: Color, active: bool, level: Variant, opacity: float) -> void:
	var at := cell.get_center()
	var radius := minf(cell.size.x, cell.size.y) * (0.445 if active else 0.33)
	if active:
		var glow_size := Vector2.ONE * radius * 3.7
		draw_texture_rect(_halo, Rect2(at - glow_size * 0.5, glow_size), false, Color(accent, opacity * 0.58))
	var points := PackedVector2Array([at + Vector2.UP * radius, at + Vector2.RIGHT * radius,
		at + Vector2.DOWN * radius, at + Vector2.LEFT * radius, at + Vector2.UP * radius])
	var fill := accent if active else Color("101522")
	draw_colored_polygon(points.slice(0, -1), Color(fill, opacity * (1.0 if active else 0.60)))
	draw_polyline(points, Color(accent, opacity), 1.5, true)
	var ink := Color(Color("171821") if active else accent, opacity)
	if level == null or str(level).strip_edges().is_empty():
		draw_line(at - Vector2(4, 0), at + Vector2(4, 0), ink, 2.0, true)
	else:
		var font_size := maxi(10, roundi(radius * 0.89))
		var baseline := (_level_font.get_ascent(font_size) - _level_font.get_descent(font_size)) * 0.5
		draw_string(_level_font, Vector2(cell.position.x, at.y + baseline), str(level), HORIZONTAL_ALIGNMENT_CENTER, cell.size.x, font_size, ink)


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


func _begin_pointer(pointer: int, point: Vector2) -> void:
	if _pointer != NO_POINTER:
		return
	_stop_snap()
	_pointer = pointer
	_press_position = point
	_pressed_at = Time.get_ticks_msec()
	_press_phase = _phase
	_pressed_target = _target_at(point)
	_dragged = false
	grab_focus()


func _move_pointer(pointer: int, point: Vector2) -> void:
	if _pointer != pointer:
		return
	if point.distance_to(_press_position) > DRAG_SLOP:
		_dragged = true
	if _dragged and _titles.size() > 1:
		var pitch := maxf(1.0, size.y * RADIUS_RATIO * sin(SLOT_ANGLE))
		_set_phase(_press_phase + (_press_position.y - point.y) / pitch)


func _end_pointer(pointer: int, point: Vector2, canceled: bool) -> void:
	if _pointer != pointer:
		return
	_move_pointer(pointer, point)
	_pointer = NO_POINTER
	if canceled:
		_select_slot(_destination, true)
	elif _dragged:
		_select_slot(roundi(_phase), true)
	elif _pressed_target.x >= 0 and _pressed_target == _target_at(point) and Time.get_ticks_msec() - _pressed_at <= MAX_TAP_MS:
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
	elif target.y == PAGE_TARGET:
		var next := _first_charts[song] + CHARTS_PER_PAGE
		_first_charts[song] = 0 if next >= _charts[song].size() else next
		select_index(song)
	elif str(_charts[song][target.y].get("error", "")).is_empty():
		select_chart(song, target.y)
	else:
		select_index(song)


func _get_tooltip(at_position: Vector2) -> String:
	var target := _target_at(at_position)
	if target.x < 0 or target.y == BAR_TARGET:
		return ""
	if target.y == PAGE_TARGET:
		return "다음 채보 보기"
	var entry: Dictionary = _charts[target.x][target.y]
	var name := str(entry.get("name", ""))
	var error := str(entry.get("error", ""))
	return name if error.is_empty() else "%s · %s" % [name, error]


func _update_accessible_name() -> void:
	accessibility_name = "곡 선택" if selected < 0 else "곡 선택 · " + _titles[selected]
	var chart := chart_index(selected)
	if chart >= 0:
		accessibility_name += " · " + str(_charts[selected][chart].get("name", ""))


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _pointer != NO_POINTER and (what == NOTIFICATION_APPLICATION_FOCUS_OUT or not is_visible_in_tree()):
			_pointer = NO_POINTER
			_set_phase(float(_destination))
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE and selected >= 0:
		var id := get_accessibility_element()
		DisplayServer.accessibility_update_set_role(id, DisplayServer.ROLE_SPIN_BUTTON)
		DisplayServer.accessibility_update_set_value(id, accessibility_name)
		DisplayServer.accessibility_update_add_action(id, DisplayServer.ACTION_INCREMENT, func(_data: Variant) -> void: move_selection(1))
		DisplayServer.accessibility_update_add_action(id, DisplayServer.ACTION_DECREMENT, func(_data: Variant) -> void: move_selection(-1))
		DisplayServer.accessibility_update_add_action(id, DisplayServer.ACTION_CLICK, func(_data: Variant) -> void: activated.emit(selected))
