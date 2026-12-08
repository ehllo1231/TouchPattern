extends Control

signal selection_changed(index: int)
signal settled(index: int)
signal activated(index: int)

const MAX_VISIBLE := 5
const SLOT_ANGLE := 0.405
const DRAG_SLOP := 8.0
const MAX_TAP_MS := 500
const NO_POINTER := -2
const MOUSE_POINTER := -1
const TITLE_FONT := preload("res://assets/fonts/NotoSansKR.ttf")

var selected := -1
var _titles := PackedStringArray()
var _labels: Array[Label] = []
# A continuous, unwrapped slot lets a gesture cross the last song without jumping.
var _phase := 0.0
var _destination := 0
var _snap: Tween
var _pointer := NO_POINTER
var _press_position := Vector2.ZERO
var _pressed_at := 0
var _press_phase := 0.0
var _press_index := -1
var _dragged := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	accessibility_description = "위아래로 돌려 곡 선택, 선택한 곡을 눌러 열기"
	var font := FontVariation.new()
	font.base_font = TITLE_FONT
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 480}
	for slot in MAX_VISIBLE:
		var label := Label.new()
		label.add_theme_font_override("font", font)
		label.add_theme_font_size_override("font_size", 21)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.clip_text = true
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(label)
		_labels.append(label)
	resized.connect(_refresh)
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	_refresh()


func set_titles(titles: PackedStringArray) -> void:
	_stop_snap()
	_pointer = NO_POINTER
	_titles = titles.duplicate()
	selected = 0 if not titles.is_empty() else -1
	_destination = 0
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


func _select_slot(slot: int, animated: bool) -> void:
	_stop_snap()
	_pointer = NO_POINTER
	_destination = slot
	var index := posmod(slot, _titles.size())
	if index != selected:
		selected = index
		_update_accessible_name()
		selection_changed.emit(index)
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
	var radius := size.y * 0.54
	return Vector2(size.x * 0.20 + radius * (cos(angle) - 1.0), size.y * 0.5 + radius * sin(angle))


func _slot_rect(slot: int) -> Rect2:
	var anchor := _anchor_at((slot - _phase) * SLOT_ANGLE)
	var height := size.y * 0.127
	return Rect2(anchor + Vector2(12.0, -height * 0.5), Vector2(size.x * 0.72, height))


func bar_rect(index: int) -> Rect2:
	if index < 0 or index >= _titles.size():
		return Rect2()
	var first := _first_slot()
	var offset := posmod(index - first, _titles.size())
	return _slot_rect(first + offset) if offset < MAX_VISIBLE else Rect2()


func index_at(point: Vector2) -> int:
	if not Rect2(Vector2.ZERO, size).has_point(point):
		return -1
	var first := _first_slot()
	for offset in mini(MAX_VISIBLE, _titles.size()):
		var slot := first + offset
		if _slot_rect(slot).grow(3.0).has_point(point):
			return posmod(slot, _titles.size())
	return -1


func _focus_weight(distance: float) -> float:
	return 1.0 - smoothstep(0.0, 0.88, absf(distance))


func _edge_opacity(distance: float) -> float:
	return 1.0 - smoothstep(2.05, 2.50, absf(distance))


func _refresh() -> void:
	queue_redraw()
	var first := _first_slot()
	for i in _labels.size():
		var label := _labels[i]
		label.visible = i < _titles.size()
		if not label.visible:
			continue
		var slot := first + i
		var distance := slot - _phase
		var rect := _slot_rect(slot)
		label.text = _titles[posmod(slot, _titles.size())]
		label.position = rect.position + Vector2(18, 0)
		label.size = rect.size - Vector2(54, 0)
		var ink := Color("f1ecfa").lerp(Color("191820"), _focus_weight(distance))
		label.modulate = Color(ink, _edge_opacity(distance))


func _draw() -> void:
	if _titles.is_empty():
		return
	var center := Vector2(size.x * 0.20 - size.y * 0.54, size.y * 0.5)
	var radius := size.y * 0.54
	draw_arc(center, radius, -1.17, 1.17, 80, Color("c9c3db8c"), 1.2, true)
	for tick in range(-14, 15):
		var angle := tick * SLOT_ANGLE / 5.0
		var unit := Vector2.from_angle(angle)
		var point := _anchor_at(angle)
		var major := tick % 5 == 0
		draw_line(point - unit * (11.0 if major else 4.0), point - unit * 2.0, Color("d0c9dcac") if major else Color("bab3cb60"), 1.2, true)
	var first := _first_slot()
	for offset in mini(MAX_VISIBLE, _titles.size()):
		var slot := first + offset
		_draw_bar(_slot_rect(slot), slot - _phase)


func _draw_bar(rect: Rect2, distance: float) -> void:
	var focus := _focus_weight(distance)
	var opacity := _edge_opacity(distance)
	var a := rect.position
	var b := rect.end
	var cut := rect.size.y * 0.25
	var outline := PackedVector2Array([
		a, Vector2(b.x - cut, a.y), Vector2(b.x, a.y + cut), b,
		Vector2(a.x + cut, b.y), Vector2(a.x, b.y - cut), a
	])
	var face := Color("1a1926e8").lerp(Color("deddea"), focus)
	var edge := Color("777383c2").lerp(Color("f1effe"), focus)
	draw_colored_polygon(outline.slice(0, -1), Color(face, face.a * opacity))
	draw_polyline(outline, Color(edge, edge.a * opacity), 1.0, true)
	var anchor := Vector2(a.x - 12, rect.get_center().y)
	draw_line(anchor, anchor + Vector2(12, 0), Color(edge, opacity * 0.8), 1.2, true)
	draw_circle(anchor, 2.0 + 1.0 * focus, Color(edge, opacity), true, -1.0, true)
	if focus > 0.0:
		var tip := Vector2(b.x - 19.0, rect.get_center().y)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-7, -5), tip + Vector2(-7, 5)]), Color(Color("302d43"), focus))
	if has_focus() and absf(distance) < 0.01:
		draw_line(a + Vector2(cut, rect.size.y), b, Color("b0ebe4"), 2.0, true)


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
	elif event.is_action_pressed("ui_down", true) or event.is_action_pressed("ui_right", true):
		move_selection(1)
	elif event.is_action_pressed("ui_up", true) or event.is_action_pressed("ui_left", true):
		move_selection(-1)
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
	_press_index = index_at(point)
	_dragged = false
	grab_focus()


func _move_pointer(pointer: int, point: Vector2) -> void:
	if _pointer != pointer:
		return
	if point.distance_to(_press_position) > DRAG_SLOP:
		_dragged = true
	if _dragged and _titles.size() > 1:
		var pitch := maxf(1.0, size.y * 0.54 * sin(SLOT_ANGLE))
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
	elif _press_index >= 0 and _press_index == index_at(point) and Time.get_ticks_msec() - _pressed_at <= MAX_TAP_MS:
		if _press_index == selected and is_equal_approx(_phase, _destination):
			activated.emit(selected)
		else:
			select_index(_press_index)
	else:
		_select_slot(_destination, true)


func _update_accessible_name() -> void:
	accessibility_name = "곡 선택" if selected < 0 else "곡 선택 · " + _titles[selected]


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if _pointer != NO_POINTER and (what == NOTIFICATION_APPLICATION_FOCUS_OUT or not is_visible_in_tree()):
			_pointer = NO_POINTER
			_set_phase(float(_destination))
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE and selected >= 0:
		var id := get_accessibility_element()
		DisplayServer.accessibility_update_set_role(id, DisplayServer.ROLE_SPIN_BUTTON)
		DisplayServer.accessibility_update_set_value(id, _titles[selected])
		DisplayServer.accessibility_update_add_action(id, DisplayServer.ACTION_INCREMENT, func(_data: Variant) -> void: move_selection(1))
		DisplayServer.accessibility_update_add_action(id, DisplayServer.ACTION_DECREMENT, func(_data: Variant) -> void: move_selection(-1))
		DisplayServer.accessibility_update_add_action(id, DisplayServer.ACTION_CLICK, func(_data: Variant) -> void: activated.emit(selected))
