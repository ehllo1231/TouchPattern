@abstract
extends Control

signal selection_changed
signal edited

var frame: SubViewportContainer
var layout: GuiLayout
var lock_shift_drag := false
var multi_select := false
var selected_parts: Array[StringName] = []
var selected: StringName:
	get:
		return &"" if selected_parts.is_empty() else selected_parts[0]
var _hovered: StringName = &""
var _dragging := false
var _drag_axis := -1
var _press_point := Vector2.ZERO
var _saved_offsets: Dictionary[StringName, Vector2] = {}
var _selecting := false
var _marquee := Rect2()
var _previous_selection: Array[StringName] = []


func _ready() -> void:
	focus_mode = Control.FOCUS_CLICK
	mouse_exited.connect(func() -> void:
		_hovered = &""
		queue_redraw()
	)
	visibility_changed.connect(end_drag)
	get_window().focus_exited.connect(end_drag)


func select(part: StringName) -> void:
	end_drag()
	var next: Array[StringName] = []
	if not part.is_empty():
		next.append(part)
	_set_selection(next)


func _set_selection(next: Array[StringName]) -> void:
	if next == selected_parts:
		return
	selected_parts = next
	queue_redraw()
	selection_changed.emit()


func end_drag() -> void:
	_dragging = false
	_drag_axis = -1
	if _selecting:
		_selecting = false
		queue_redraw()


func _pick(point: Vector2) -> StringName:
	if not multi_select and not selected.is_empty() and part_bounds(selected).has_point(point):
		return selected
	var nearest: StringName = &""
	var distance := INF
	for part: StringName in _parts():
		var rect := part_bounds(part)
		if not rect.has_area() or not rect.grow(5.0).has_point(point):
			continue
		# Ink beats the selection margin, including when a small icon is next to text.
		var rank := point.distance_to(rect.get_center())
		if not rect.has_point(point):
			rank += size.length()
		if rank < distance or (is_equal_approx(rank, distance) and part == selected):
			distance = rank
			nearest = part
	return nearest


func _in_rect(rect: Rect2) -> Array[StringName]:
	var hits: Array[StringName] = []
	for part: StringName in _parts():
		var bounds := part_bounds(part)
		if bounds.has_area() and rect.intersects(bounds):
			hits.append(part)
	return hits


func _begin_drag(event: InputEventMouseButton) -> void:
	end_drag()
	_press_point = event.position
	var part := _pick(event.position)
	if multi_select and part.is_empty():
		_selecting = true
		_marquee = Rect2(_press_point, Vector2.ZERO)
		_previous_selection = selected_parts
		_set_selection([])
		return
	if multi_select and event.is_command_or_control_pressed():
		var next := selected_parts.duplicate()
		if next.has(part):
			next.erase(part)
		else:
			next.append(part)
		_set_selection(next)
		return
	if not selected_parts.has(part):
		select(part)
	if not selected_parts.is_empty():
		_save_offsets()
		_dragging = true


func _save_offsets() -> void:
	_saved_offsets.clear()
	for part in selected_parts:
		_saved_offsets[part] = _part_offset(part)


func _move_by(delta: Vector2) -> void:
	# Every part must travel the same distance, even if one hits the board edge.
	# Measure from the initial visible positions so reversing never distorts a group.
	var origins: Dictionary[StringName, Vector2] = {}
	for part in selected_parts:
		var origin := _clamp_offset(part, _saved_offsets[part])
		origins[part] = origin
		delta = _clamp_offset(part, origin + delta) - origin
	var changed := false
	for part in selected_parts:
		var offset := _saved_offsets[part] if delta.is_zero_approx() else origins[part] + delta
		if not offset.is_equal_approx(_part_offset(part)):
			_set_offset(part, offset)
			changed = true
	if changed:
		refresh()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin_drag(event)
		else:
			end_drag()
		accept_event()
	elif event is InputEventMouseMotion:
		if not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			end_drag()
		elif _selecting:
			_marquee = Rect2(_press_point, event.position - _press_point).abs()
			_set_selection(_in_rect(_marquee))
		elif _dragging:
			var delta := _design_transform().affine_inverse().basis_xform(event.position - _press_point)
			if lock_shift_drag and event.shift_pressed:
				if _drag_axis < 0 and not delta.is_zero_approx():
					_drag_axis = Vector2.AXIS_X if absf(delta.x) >= absf(delta.y) else Vector2.AXIS_Y
				if _drag_axis >= 0:
					delta[1 - _drag_axis] = 0.0
			else:
				_drag_axis = -1
			_move_by(delta.round())
		_hovered = &"" if _selecting else (selected if _dragging else _pick(event.position))
		mouse_default_cursor_shape = Control.CURSOR_MOVE if not _hovered.is_empty() else Control.CURSOR_ARROW
		queue_redraw()
	elif event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			if _dragging:
				_move_by(Vector2.ZERO)
				end_drag()
			elif _selecting:
				end_drag()
				_set_selection(_previous_selection)
			else:
				select(&"")
			accept_event()
		elif multi_select and event.keycode == KEY_A and event.is_command_or_control_pressed():
			end_drag()
			_set_selection(_in_rect(Rect2(Vector2.ZERO, size)))
			accept_event()
		elif not selected_parts.is_empty() and event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			end_drag()
			var directions := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
			_save_offsets()
			_move_by(directions[event.keycode] * (10 if event.shift_pressed else 1))
			accept_event()


func _draw() -> void:
	if frame == null:
		return
	if _selecting:
		draw_rect(_marquee, Color(AppStyle.MINT, 0.10))
		draw_rect(_marquee, Color(AppStyle.MINT, 0.8), false, 1.0)
	elif not _hovered.is_empty() and not selected_parts.has(_hovered):
		draw_rect(_outline(_hovered), Color(AppStyle.MINT, 0.45), false, 1.0)
	for part in selected_parts:
		if part_bounds(part).has_area():
			draw_rect(_outline(part), AppStyle.MINT, false, 1.5)


func _outline(part: StringName) -> Rect2:
	return part_bounds(part).grow(4.0).intersection(Rect2(Vector2.ZERO, size).grow(-1.0))


@abstract func _parts() -> Array
@abstract func _design_transform() -> Transform2D
@abstract func part_bounds(part: StringName) -> Rect2
@abstract func _part_offset(part: StringName) -> Vector2
@abstract func _clamp_offset(part: StringName, offset: Vector2) -> Vector2
@abstract func _set_offset(part: StringName, offset: Vector2) -> void
@abstract func refresh() -> void
