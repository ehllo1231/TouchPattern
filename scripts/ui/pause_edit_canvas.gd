extends "res://scripts/ui/layout_edit_canvas.gd"

const Sheet = preload("res://scripts/ui/pause_sheet.gd")
const PART_NAMES := {
	&"restart_icon": "Restart 문양",
	&"restart_text": "Restart 글씨",
	&"select_icon": "Select 문양",
	&"select_text": "Select 글씨",
}

var sheet: Sheet


func _design_transform() -> Transform2D:
	# The sheet lives in the device SubViewport. The frame fits that device into the editor.
	return frame.get_transform() * sheet.get_global_transform_with_canvas()


func part_bounds(part: StringName) -> Rect2:
	return _design_transform() * sheet.part_rect(part)


func _move_part(requested: Vector2) -> void:
	var offset := sheet.clamp_part_offset(selected, requested)
	if layout.pause_offset(selected).is_equal_approx(offset):
		return
	layout.set_pause_offset(selected, offset)
	_refresh()


func resize_selected(percent: float) -> void:
	if selected.is_empty():
		return
	layout.set_pause_scale(selected, percent)
	sheet.apply_gui_layout(layout)
	layout.set_pause_offset(selected, sheet.clamp_part_offset(selected, layout.pause_offset(selected)))
	_refresh()


func reset_selected() -> void:
	if selected.is_empty():
		return
	layout.set_pause_offset(selected, Vector2.ZERO)
	layout.set_pause_scale(selected, 100.0)
	_refresh()


func _refresh() -> void:
	sheet.apply_gui_layout(layout)
	queue_redraw()
	edited.emit()


func _parts() -> Array:
	return PART_NAMES.keys()


func _selected_offset() -> Vector2:
	return layout.pause_offset(selected)


func _clamp_offset(offset: Vector2) -> Vector2:
	return sheet.clamp_part_offset(selected, offset)
