extends "res://scripts/ui/layout_edit_canvas.gd"

const ResultScreen = preload("res://scripts/ui/result_screen.gd")
var screen: ResultScreen


func _init() -> void:
	lock_shift_drag = true
	multi_select = true


func _parts() -> Array:
	return ResultScreen.PART_NAMES.keys()


func _design_transform() -> Transform2D:
	return frame.get_transform() * screen.board_transform()


func part_bounds(part: StringName) -> Rect2:
	return _design_transform() * screen.part_rect(part)


func _set_selection(next: Array[StringName]) -> void:
	super._set_selection(_include_hidden_award(next))


func _include_hidden_award(parts: Array[StringName]) -> Array[StringName]:
	if not screen.part_rect(&"achievement").has_area():
		# A hidden award belongs to a whole layout, never a partial marquee.
		parts.erase(&"achievement")
		if parts.size() == ResultScreen.PART_NAMES.size() - 1:
			parts.append(&"achievement")
	return parts


func prune_selection() -> void:
	end_drag()
	_hovered = &""
	selected_parts = _include_hidden_award(selected_parts)
	selection_changed.emit()
	queue_redraw()


func _part_offset(part: StringName) -> Vector2:
	return layout.result_offsets.get(part, Vector2.ZERO)


func _clamp_offset(part: StringName, offset: Vector2) -> Vector2:
	return screen.clamp_part_offset(part, offset)


func _set_offset(part: StringName, offset: Vector2) -> void:
	if offset.is_zero_approx():
		layout.result_offsets.erase(part)
	else:
		layout.result_offsets[part] = offset


func resize_selected(pixels: float) -> void:
	if selected_parts.size() != 1:
		return
	if is_equal_approx(pixels, screen.default_part_size(selected)):
		layout.result_sizes.erase(selected)
	else:
		layout.result_sizes[selected] = pixels
	refresh()


func reset_selected() -> void:
	for part in selected_parts:
		layout.result_sizes.erase(part)
		layout.result_offsets.erase(part)
		if part == &"rank":
			layout.result_rank_reflection = true
	refresh()


func refresh() -> void:
	screen.apply_gui_layout(layout)
	queue_redraw()
	edited.emit()
