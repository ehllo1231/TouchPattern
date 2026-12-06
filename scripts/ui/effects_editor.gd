extends VBoxContainer

signal changed
signal seek_requested(beat: float)
signal listen_requested
signal stop_requested

var track := preload("res://scripts/ui/effects_timeline.gd").new()
var scroll := HScrollBar.new()
var choice := OptionButton.new()
var start := SpinBox.new()
var end := SpinBox.new()
var rate := SpinBox.new()
var detail_fields := {}
var samples := {}
var remove: Button
var restore: Button
var position_label := AppStyle.label("", 14, AppStyle.MINT)
var chart := {}
var audio_end := 0.0
var selected := -1


func _ready() -> void:
	add_theme_constant_override("separation", 14)
	var header := HBoxContainer.new()
	add_child(header)
	header.add_child(AppStyle.label("연출 타임라인", 20))
	header.add_child(position_label)
	var play := AppStyle.button("▶", func(): listen_requested.emit())
	play.tooltip_text = "여기부터 듣기"
	play.accessibility_name = play.tooltip_text
	header.add_child(play)
	var pause := AppStyle.button("⏸", func(): stop_requested.emit())
	pause.tooltip_text = "일시정지"
	pause.accessibility_name = pause.tooltip_text
	header.add_child(pause)
	var card := AppStyle.card()
	add_child(card)
	var column := VBoxContainer.new()
	card.add_child(column)
	column.add_child(track)
	column.add_child(scroll)
	var legend := HBoxContainer.new()
	column.add_child(legend)
	legend.add_child(AppStyle.label("시범", 13, GameGrid.VIOLET))
	legend.add_child(AppStyle.label("재현", 13, GameGrid.TEAL))
	legend.add_child(AppStyle.label("쉬기", 13, AppStyle.MUTED))
	legend.add_child(AppStyle.label("눈금을 눌러 위치 이동 · 구간 양 끝을 끌어 길이 조절", 13, AppStyle.MUTED))
	track.seek_requested.connect(func(beat: float): seek_requested.emit(beat))
	track.effect_selected.connect(select_effect)
	track.edge_moved.connect(func(index: int, key: String, beat: float): _edit(beat, key, index))
	scroll.value_changed.connect(func(value: float):
		track.first = value
		track.queue_redraw()
	)
	track.resized.connect(_update_scroll)
	var row := HBoxContainer.new()
	add_child(row)
	row.add_child(AppStyle.button("+ 눈 구간", _add))
	choice.custom_minimum_size.x = 215
	choice.item_selected.connect(func(index: int):
		select_effect(index)
		seek_requested.emit(chart.effects[index].start_beat)
	)
	row.add_child(choice)
	remove = AppStyle.button("구간 삭제", _remove)
	row.add_child(remove)
	var fields := HBoxContainer.new()
	add_child(fields)
	_field(fields, start, "시작 박", 0, 10000, 0.25, "start_beat")
	_field(fields, end, "끝 박", 0.25, 10000, 0.25, "end_beat")
	_field(fields, rate, "눈 발생량 (개/초)", 0.1, TouchChart.MAX_SNOW_RATE, 0.1, "rate")
	restore = AppStyle.button("시안값 복원", func(): _edit(TouchChart.DEFAULT_SNOW_RATE, "rate", selected))
	restore.size_flags_vertical = Control.SIZE_SHRINK_END
	fields.add_child(restore)
	var appearance := HBoxContainer.new()
	add_child(appearance)
	_detail(appearance, "밝기 최소 (%)", "brightness_min", 1)
	_detail(appearance, "밝기 최대 (%)", "brightness_max", 1)
	_detail(appearance, "크기 최소 (반경 px)", "size_min", 0.1)
	_detail(appearance, "크기 최대 (반경 px)", "size_max", 0.1)
	var wind := HBoxContainer.new()
	add_child(wind)
	_detail(wind, "X 바람 (px/초)", "wind_x", 1)
	_detail(wind, "Y 바람 (px/초)", "wind_y", 1)
	var direction := AppStyle.label("X + 오른쪽 / − 왼쪽     Y + 아래 / − 위", 13, AppStyle.MUTED)
	direction.size_flags_vertical = Control.SIZE_SHRINK_END
	wind.add_child(direction)


func _detail(row: Control, caption: String, key: String, increment: float) -> void:
	var spin := SpinBox.new()
	var limits: Array = TouchChart.SNOW_SETTINGS[key]
	detail_fields[key] = spin
	_field(row, spin, caption, limits[0], limits[1], increment, key)
	if key.begins_with("wind_"):
		return
	var is_size := key.begins_with("size_")
	var sample := SizeSample.new() if is_size else ColorRect.new()
	var side := 64.0 if is_size else 36.0
	sample.custom_minimum_size = Vector2.ONE * side
	sample.size_flags_vertical = Control.SIZE_SHRINK_END
	sample.tooltip_text = caption
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/ui/snow_swatch.gdshader")
	material.set_shader_parameter("side", side)
	sample.material = material
	samples[key] = material
	row.add_child(sample)


class SizeSample extends ColorRect:
	func _make_custom_tooltip(_text: String) -> Object:
		var radius := float(material.get_shader_parameter("radius"))
		var enlarged := ColorRect.new()
		var side := maxf(40.0, ceilf(radius * 4 * 2.8))
		enlarged.custom_minimum_size = Vector2.ONE * side
		enlarged.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		enlarged.material = material.duplicate()
		enlarged.material.set_shader_parameter("radius", radius * 4)
		enlarged.material.set_shader_parameter("side", side)
		var column := VBoxContainer.new()
		column.add_child(AppStyle.label("반경 %.1fpx · 4배 확대" % radius, 13))
		column.add_child(enlarged)
		return column


func apply_focused_field() -> void:
	for field in [start, end, rate] + detail_fields.values():
		if field.get_line_edit().has_focus():
			field.apply()


func _field(row: Control, spin: SpinBox, label: String, minimum: float, maximum: float, step: float, key: String) -> void:
	var field := VBoxContainer.new()
	row.add_child(field)
	field.add_child(AppStyle.label(label, 13, AppStyle.MUTED))
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step
	spin.allow_greater = key in ["start_beat", "end_beat"]
	spin.custom_minimum_size.x = 130
	field.add_child(spin)
	spin.value_changed.connect(func(value: float): _edit(value, key, selected))


func bind_chart(data: Dictionary) -> void:
	chart = data
	track.chart = chart
	select_effect(0)


func select_effect(index: int) -> void:
	var effects: Array = chart.get("effects", [])
	selected = clampi(index, 0, effects.size()-1) if not effects.is_empty() else -1
	track.selected = selected
	choice.clear()
	for effect in effects:
		choice.add_item("눈   %s – %s박" % [effect.start_beat, effect.end_beat])
	if selected >= 0:
		choice.select(selected)
		var effect: Dictionary = effects[selected]
		start.set_value_no_signal(effect.start_beat)
		end.set_value_no_signal(effect.end_beat)
		rate.set_value_no_signal(effect.rate)
	else:
		start.set_value_no_signal(0)
		end.set_value_no_signal(4)
		choice.add_item("눈 구간 없음")
		rate.set_value_no_signal(TouchChart.DEFAULT_SNOW_RATE)
	var settings: Dictionary = effects[selected] if selected >= 0 else {}
	for key in detail_fields:
		var value := TouchChart.snow_value(settings, key)
		detail_fields[key].set_value_no_signal(value)
		if key.begins_with("brightness_"):
			samples[key].set_shader_parameter("brightness", value / 100.0)
		elif key.begins_with("size_"):
			samples[key].set_shader_parameter("radius", value)
	for field in [start, end, rate] + detail_fields.values():
		field.editable = selected >= 0
	choice.disabled = selected < 0
	remove.disabled = selected < 0
	restore.disabled = selected < 0
	_update_scroll()
	track.queue_redraw()


func _update_scroll() -> void:
	scroll.page = maxf(1, (track.size.x - 32) / track.PX)
	var last := TouchChart.end_beat(chart) if chart.has("phrases") else 0.0
	for effect in chart.get("effects", []):
		last = maxf(last, effect.end_beat)
	scroll.max_value = maxf(scroll.page, maxf(maxf(last, audio_end), track.cursor) + 8)


func set_cursor(beat: float, follow: bool = true) -> void:
	track.cursor = maxf(0, beat)
	position_label.text = "%.2f박" % track.cursor
	if follow and (track.cursor < scroll.value or track.cursor >= scroll.value + scroll.page):
		_update_scroll()
		scroll.value = maxf(0, track.cursor - 2)
	track.queue_redraw()


func _add() -> void:
	var beat := maxf(0, snappedf(track.cursor, 0.25))
	if not chart.has("effects"):
		chart.effects = []
	chart.effects.append({"type": "snow", "start_beat": beat, "end_beat": beat + 4, "rate": TouchChart.DEFAULT_SNOW_RATE})
	select_effect(chart.effects.size()-1)
	changed.emit()


func _remove() -> void:
	if selected < 0:
		return
	chart.effects.remove_at(selected)
	if chart.effects.is_empty():
		chart.erase("effects")
	select_effect(selected)
	changed.emit()


func _edit(value: float, key: String, index: int) -> void:
	if index < 0:
		return
	var effect: Dictionary = chart.effects[index]
	if key == "start_beat":
		value = clampf(value, 0, maxf(0, effect.end_beat - 0.25))
	elif key == "end_beat":
		value = maxf(value, effect.start_beat + 0.25)
	# Move the opposite endpoint along when a range is collapsed past it.
	elif key.ends_with("_min"):
		var other := key.trim_suffix("_min") + "_max"
		if value > TouchChart.snow_value(effect, other):
			effect[other] = value
	elif key.ends_with("_max"):
		var other := key.trim_suffix("_max") + "_min"
		if value < TouchChart.snow_value(effect, other):
			effect[other] = value
	if effect.get(key) == value:
		select_effect(index)
		return
	effect[key] = value
	select_effect(index)
	changed.emit()
