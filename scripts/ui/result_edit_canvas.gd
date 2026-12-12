extends "res://scripts/ui/layout_edit_canvas.gd"

const ResultScreen = preload("res://scripts/ui/result_screen.gd")
var screen: ResultScreen


func _init() -> void:
	lock_shift_drag = true


func _parts() -> Array:
	return ResultScreen.PART_NAMES.keys()


func _design_transform() -> Transform2D:
	return frame.get_transform() * screen.board_transform()


func part_bounds(part: StringName) -> Rect2:
	return _design_transform() * screen.part_rect(part)


func _selected_offset() -> Vector2:
	return layout.result_offsets.get(selected, Vector2.ZERO)


func _clamp_offset(offset: Vector2) -> Vector2:
	return screen.clamp_part_offset(selected, offset)


func _move_part(requested: Vector2) -> void:
	var offset := _clamp_offset(requested)
	if offset.is_equal_approx(_selected_offset()):
		return
	if offset.is_zero_approx():
		layout.result_offsets.erase(selected)
	else:
		layout.result_offsets[selected] = offset
	refresh()


func resize_selected(pixels: float) -> void:
	if selected.is_empty():
		return
	if is_equal_approx(pixels, screen.default_part_size(selected)):
		layout.result_sizes.erase(selected)
	else:
		layout.result_sizes[selected] = pixels
	refresh()


func reset_selected() -> void:
	layout.result_sizes.erase(selected)
	layout.result_offsets.erase(selected)
	if selected == &"rank":
		layout.result_rank_reflection = true
	refresh()


func refresh() -> void:
	screen.apply_gui_layout(layout)
	queue_redraw()
	edited.emit()
