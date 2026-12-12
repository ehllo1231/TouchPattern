@abstract
extends Control

signal selection_changed
signal edited

var frame: SubViewportContainer
var layout: GuiLayout
var lock_shift_drag := false
var selected: StringName = &""
var _hovered: StringName = &""
var _dragging := false
var _drag_axis := -1
var _press_point := Vector2.ZERO
var _start_offset := Vector2.ZERO
var _saved_offset := Vector2.ZERO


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
	selected = part
	queue_redraw()
	selection_changed.emit()


func end_drag() -> void:
	_dragging = false
	_drag_axis = -1


func _pick(point: Vector2) -> StringName:
	if not selected.is_empty() and part_bounds(selected).has_point(point):
		return selected
	var nearest: StringName = &""
	var distance := INF
	for part: StringName in _parts():
		var rect := part_bounds(part)
		if not rect.grow(5.0).has_point(point):
			continue
		# Ink beats the selection margin, including when a small icon is next to text.
		var rank := point.distance_to(rect.get_center())
		if not rect.has_point(point):
			rank += size.length()
		if rank < distance or (is_equal_approx(rank, distance) and part == selected):
			distance = rank
			nearest = part
	return nearest


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			select(_pick(event.position))
			if not selected.is_empty():
				_press_point = _design_transform().affine_inverse() * event.position
				_saved_offset = _selected_offset()
				_start_offset = _clamp_offset(_saved_offset)
				_dragging = true
		else:
			end_drag()
		accept_event()
	elif event is InputEventMouseMotion:
		if _dragging and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			var point: Vector2 = _design_transform().affine_inverse() * event.position
			var delta := point - _press_point
			if lock_shift_drag and event.shift_pressed:
				if _drag_axis < 0 and not delta.is_zero_approx():
					_drag_axis = Vector2.AXIS_X if absf(delta.x) >= absf(delta.y) else Vector2.AXIS_Y
				if _drag_axis >= 0:
					delta[1 - _drag_axis] = 0.0
			else:
				_drag_axis = -1
			_move_part((_start_offset + delta).round())
		else:
			end_drag()
		_hovered = selected if _dragging else _pick(event.position)
		mouse_default_cursor_shape = Control.CURSOR_MOVE if not _hovered.is_empty() else Control.CURSOR_ARROW
		queue_redraw()
	elif event is InputEventKey and event.pressed and not selected.is_empty():
		if event.keycode == KEY_ESCAPE:
			if _dragging:
				_move_part(_saved_offset)
				end_drag()
			else:
				select(&"")
			accept_event()
		elif event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			var directions := {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}
			var offset := _clamp_offset(_selected_offset())
			_move_part(offset + directions[event.keycode] * (10 if event.shift_pressed else 1))
			accept_event()


func _draw() -> void:
	if frame == null:
		return
	if not _hovered.is_empty() and _hovered != selected:
		draw_rect(part_bounds(_hovered).grow(4.0), Color(AppStyle.MINT, 0.45), false, 1.0)
	if not selected.is_empty():
		draw_rect(part_bounds(selected).grow(4.0), AppStyle.MINT, false, 1.5)


@abstract func _parts() -> Array
@abstract func _design_transform() -> Transform2D
@abstract func part_bounds(part: StringName) -> Rect2
@abstract func _selected_offset() -> Vector2
@abstract func _clamp_offset(offset: Vector2) -> Vector2
@abstract func _move_part(offset: Vector2) -> void
