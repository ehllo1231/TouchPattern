extends ConfirmationDialog

signal applied(initial_bpm: float, changes: Array)

var rows := VBoxContainer.new()
var message := Label.new()


func edit(chart: Dictionary) -> void:
	title = "구간 BPM"
	ok_button_text = "적용"
	cancel_button_text = "취소"
	dialog_hide_on_ok = false
	exclusive = true
	var column := VBoxContainer.new()
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	for caption in ["시작 박", "BPM"]:
		var label := AppStyle.label(caption, 14)
		label.custom_minimum_size.x = 130
		header.add_child(label)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(390, 210)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(scroll)
	scroll.add_child(rows)
	_add_row(0.0, float(chart.bpm), true)
	for change in chart.get("bpm_changes", []):
		_add_row(change.beat, change.bpm)
	column.add_child(AppStyle.button("구간 추가", func() -> void:
		var last := rows.get_child(-1)
		_add_row(last.get_node("Beat").value + 4.0, last.get_node("BPM").value)
		scroll.ensure_control_visible.call_deferred(rows.get_child(-1))
	))
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_color_override("font_color", AppStyle.RED)
	message.hide()
	column.add_child(message)
	confirmed.connect(_apply)
	visibility_changed.connect(func() -> void:
		if not visible:
			queue_free()
	)
	popup_centered(Vector2i(440, 385))


func _add_row(beat: float, bpm: float, initial: bool = false) -> void:
	var row := HBoxContainer.new()
	rows.add_child(row)
	var position_input := SpinBox.new()
	position_input.name = "Beat"
	position_input.step = 0.001
	position_input.allow_greater = true
	position_input.value = beat
	position_input.editable = not initial
	position_input.custom_minimum_size.x = 130
	row.add_child(position_input)
	var tempo := SpinBox.new()
	tempo.name = "BPM"
	tempo.min_value = 30
	tempo.max_value = 300
	tempo.step = 0.001
	tempo.value = bpm
	tempo.custom_minimum_size.x = 130
	row.add_child(tempo)
	if not initial:
		row.add_child(AppStyle.button("삭제", func() -> void:
			rows.remove_child(row)
			row.queue_free()
		))


func _apply() -> void:
	var changes: Array = []
	for row in rows.get_children():
		var beat: SpinBox = row.get_node("Beat")
		var bpm: SpinBox = row.get_node("BPM")
		for field: SpinBox in [beat, bpm]:
			if field.get_line_edit().has_focus():
				field.apply()
		if row.get_index() > 0:
			changes.append({"beat": beat.value, "bpm": bpm.value})
	changes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.beat < b.beat)
	var error := TouchChart.validate_bpm_changes(changes)
	if not error.is_empty():
		message.text = error
		message.show()
		return
	applied.emit(rows.get_child(0).get_node("BPM").value, changes)
	hide()
