class_name PatternTimeline
extends Control

signal note_toggled(beat: float, cell: int)
signal triplet_edit_requested(group: Dictionary, remove: bool)
signal repeat_selection_changed

const PatternGrid = preload("res://scripts/ui/pattern_grid.gd")
const RepeatIndicators = preload("res://scripts/core/repeat_indicator_groups.gd")
const SongTime = preload("res://scripts/ui/editor_song_time.gd")

var phrase: Dictionary = {"length_beats": 4.0, "notes": []}
var song_time: SongTime
var response_selected := false
var snap := 4:
	set(value):
		snap = value
		_cancel_drag()
		queue_redraw()
var _drag_start := -1.0
var _drag_end := -1.0
var _scroll_x := 0.0
var playhead := -1.0
var preview_highlights: Dictionary = {}
var repeat_editing := false
var repeat_selection: Array[int] = []
var repeat_counts: Dictionary[int, int] = {}
var _repeat_include_current := true
const LEFT := 48.0
const TOP := 34.0
const MIN_ROW := 38.0


func _ready() -> void:
	custom_minimum_size = Vector2(600, 226)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	get_window().focus_exited.connect(_cancel_drag)


func set_phrase(data: Dictionary) -> void:
	_cancel_drag()
	phrase = data
	mouse_default_cursor_shape = Control.CURSOR_ARROW if phrase.get("rest", false) else Control.CURSOR_POINTING_HAND
	clear_preview()
	refresh_repeat_notes()
	custom_minimum_size.x = maxf(600.0, float(phrase.length_beats) * 120.0 + LEFT + 16.0)
	queue_redraw()


func refresh_repeat_notes() -> void:
	_update_repeat_counts()
	repeat_selection.clear()
	repeat_selection_changed.emit()


func apply_gui_layout(layout: GuiLayout) -> void:
	var include_current := layout.repeat_counts_include_current()
	if _repeat_include_current != include_current:
		_repeat_include_current = include_current
		_update_repeat_counts()


func _update_repeat_counts() -> void:
	repeat_counts = RepeatIndicators.remaining_counts(TouchChart.playable_notes(phrase), _repeat_include_current)
	queue_redraw()


func set_repeat_editing(enabled: bool) -> void:
	_cancel_drag()
	repeat_editing = enabled
	repeat_selection.clear()
	repeat_selection_changed.emit()
	queue_redraw()


func clear_preview() -> void:
	playhead = -1.0
	preview_highlights.clear()
	queue_redraw()


func set_scroll_offset(offset: float) -> void:
	_scroll_x = floorf(offset)
	queue_redraw()


func _visible_end() -> float:
	var scroll := get_parent() as ScrollContainer
	return _scroll_x + scroll.size.x if scroll != null else size.x


func _draw() -> void:
	var length := float(phrase.length_beats)
	var width := (size.x - LEFT - 16.0) / length
	var row := _row_height()
	var font := get_theme_default_font()
	for cell in range(4):
		var rect := Rect2(LEFT, TOP + row * cell, size.x - LEFT - 16.0, row - 4.0)
		draw_style_box(AppStyle.box(Color("0b1320"), 6), rect)
	var bottom := TOP + 4.0 * row - 4.0
	var grid := PatternGrid.new(phrase, snap)
	for beat in grid.ticks:
		var x := LEFT + beat * width
		var is_beat := is_equal_approx(beat, roundf(beat))
		draw_line(Vector2(x, TOP), Vector2(x, bottom), AppStyle.LINE if is_beat else Color("182234"), 1.0)
	_draw_ruler(width, bottom)
	var notes := TouchChart.playable_notes(phrase)
	for index in range(notes.size()):
		var note: Dictionary = notes[index]
		var cell := int(note.cell)
		var rect := _note_rect(note, grid.spans[index], width, row)
		var selected := index in repeat_selection
		var fill := AppStyle.box(AppStyle.CELLS[cell], 6)
		if selected:
			fill.bg_color = AppStyle.CELLS[cell].darkened(0.55)
			fill.border_color = AppStyle.CELLS[cell]
			fill.set_border_width_all(2)
		draw_style_box(fill, rect)
		var strength := float(preview_highlights.get(index, 0.0))
		if strength > 0.0:
			var outline := AppStyle.box(Color.TRANSPARENT, 8, Color(AppStyle.TEXT, strength))
			outline.set_border_width_all(3)
			draw_style_box(outline, rect.grow(3.0))
	for index in repeat_counts:
		if index >= notes.size():
			continue
		var rect := _note_rect(notes[index], grid.spans[index], width, row)
		_draw_count(index, rect, font)
	if playhead >= 0.0 and playhead < length:
		var x := LEFT + playhead * width
		draw_line(Vector2(x, TOP), Vector2(x, TOP + 4.0 * row), AppStyle.TEXT, 2.0)
	_draw_guides(font, row)


func _draw_count(index: int, rect: Rect2, font: Font) -> void:
	var center := rect.get_center()
	var selected := index in repeat_selection
	var note: Dictionary = phrase.notes[index]
	var ink := AppStyle.TEXT if selected else AppStyle.BG
	# Draw above the blocks, independently of their click area. One eighth
	# of a beat divided by three can leave just five pixels between hits.
	if rect.size.x < 9.0:
		if rect.size.x < 5.6:
			center.y += -6 if roundi(float(note.beat) * 24) % 2 == 0 else 6
		var color: Color = AppStyle.CELLS[int(note.cell)]
		draw_rect(Rect2(center - Vector2(4, 6), Vector2(8, 12)), color.darkened(0.55) if selected else color)
	draw_string(font, center + Vector2(-6, 4), str(repeat_counts[index]), HORIZONTAL_ALIGNMENT_CENTER, 12, 12, ink)


func _draw_guides(font: Font, row: float) -> void:
	# Keep lane labels and drag feedback in the viewport on long patterns.
	if _scroll_x > 0:
		draw_rect(Rect2(_scroll_x, 0, LEFT, TOP + row * 4.0), AppStyle.PANEL)
	for cell in 4:
		draw_string(font, Vector2(_scroll_x + 12, TOP + row * (cell + 0.5) + 5.0), AppStyle.KEYS[cell], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, AppStyle.CELLS[cell])
	var origin := Vector2(_scroll_x + LEFT, TOP + 4.0 * row + 24.0)
	var hint := "빈칸은 쉼표 · 같은 박자에 여러 칸을 찍으면 동시치기"
	if phrase.get("rest", false):
		hint = "쉬기 · 총 %s박 대기" % str(2.0 * float(phrase.length_beats)).trim_suffix(".0")
	elif repeat_editing:
		hint = "한 타 또는 같은 칸의 연속 노트를 선택 · 숫자는 이 타에 표시할 별빛 수"
		if not repeat_selection.is_empty():
			hint = "%d개 선택 · 빈칸을 클릭하면 선택 취소 · 숫자는 이 타에 표시할 별빛 수" % repeat_selection.size()
	elif _drag_start >= 0.0:
		hint = "끝 눈금까지 드래그  ·  Esc 취소"
		if _drag_start != _drag_end:
			var start := minf(_drag_start, _drag_end)
			var end := maxf(_drag_start, _drag_end)
			hint = "%s ~ %s박  ·  %s박을 3등분  ·  Esc 취소" % [start, end, end - start]
			if overlaps_triplet(start, end):
				hint = "기존 셋잇단과 겹쳐요 · 괄호를 우클릭해 해제한 뒤 다시 나눠 주세요."
	else:
		draw_string(font, origin + Vector2(265, 0), "셋잇단  ·  위 눈금 드래그로 적용, 괄호 우클릭으로 해제", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, AppStyle.VIOLET)
	draw_string(font, origin, hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, AppStyle.MUTED)


func _draw_ruler(width: float, bottom: float) -> void:
	var length := float(phrase.length_beats)
	var font := get_theme_default_font()
	var visible_end := _visible_end()
	for tick in range(floori(length * snap) + 1):
		var beat := float(tick) / snap
		var x := LEFT + beat * width
		var major := tick % snap == 0
		draw_line(Vector2(x, TOP - (8 if major else 4)), Vector2(x, TOP), AppStyle.MUTED if major else AppStyle.LINE)
		if not major:
			continue
		var label := str(int(beat))
		if song_time != null and not song_time.chart.is_empty():
			var start := float(phrase.response_beat if response_selected else phrase.show_beat)
			label += "  ·  " + song_time.ruler_time(start + beat)
		var label_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var label_x := minf(x + 3.0, size.x - label_width)
		if label_x >= _scroll_x + LEFT and label_x + label_width <= visible_end:
			draw_string(font, Vector2(label_x, 14.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, AppStyle.MUTED)
	if phrase.get("rest", false):
		return
	for group: Dictionary in phrase.get("triplets", []):
		_draw_triplet(group.start_beat, group.end_beat, width, bottom, AppStyle.VIOLET)
	if _drag_start >= 0.0:
		var start := minf(_drag_start, _drag_end)
		var end := maxf(_drag_start, _drag_end)
		var ink := AppStyle.RED if overlaps_triplet(start, end) else AppStyle.MINT
		var x := LEFT + _drag_start * width
		draw_line(Vector2(x, 18), Vector2(x, bottom), ink, 2.0)
		if _drag_start != _drag_end:
			_draw_triplet(start, end, width, bottom, ink)


func _draw_triplet(start: float, end: float, width: float, bottom: float, ink: Color) -> void:
	var left := LEFT + start * width
	var right := LEFT + end * width
	var center := (left + right) * 0.5
	draw_rect(Rect2(left, TOP, right - left, bottom - TOP), Color(ink, 0.08))
	for i in 4:
		var x := lerpf(left, right, i / 3.0)
		draw_line(Vector2(x, TOP), Vector2(x, bottom), Color(ink, 0.5 if i == 0 or i == 3 else 0.35))
	for side: int in [-1, 1]:
		var x := center + side * ((right - left) * 0.5 - 1.5)
		draw_line(Vector2(x, 25), Vector2(x, 32), ink)
		if right - left > 20.0:
			draw_line(Vector2(x, 25), Vector2(center + side * 7, 25), ink)
	draw_rect(Rect2(center - 5, 18, 10, 16), AppStyle.PANEL)
	draw_string(get_theme_default_font(), Vector2(center - 6, 30), "3", HORIZONTAL_ALIGNMENT_CENTER, 12, 12, ink)


func _note_rect(note: Dictionary, beats: float, width: float, row: float) -> Rect2:
	var span := beats * width
	var inset := minf(3.0, span * 0.15)
	return Rect2(LEFT + float(note.beat) * width + inset, TOP + int(note.cell) * row + 6.0, maxf(1.0, span - 2.0 * inset), row - 16.0)


func _note_at(point: Vector2, grid := PatternGrid.new(phrase, snap)) -> int:
	var width := (size.x - LEFT - 16.0) / float(phrase.length_beats)
	var row := _row_height()
	for index in phrase.notes.size():
		var note: Dictionary = phrase.notes[index]
		if _note_rect(note, grid.spans[index], width, row).has_point(point):
			return index
	return -1


func _get_tooltip(at_position: Vector2) -> String:
	if at_position.x < _scroll_x + LEFT:
		return ""
	if at_position.y < TOP and at_position.x >= LEFT and _drag_start < 0.0 and not repeat_editing and not phrase.get("rest", false):
		return "눈금 사이를 드래그해 세 칸으로 나눠요. 괄호를 우클릭하면 노트는 그대로 두고 격자만 해제해요."
	if repeat_counts.is_empty():
		return ""
	var index := _note_at(at_position)
	return "연타 표시 · 이번 타에 별빛 %d개" % repeat_counts[index] if repeat_counts.has(index) else ""


func _select_repeat_at(point: Vector2) -> void:
	var hit := _note_at(point)
	if hit < 0:
		repeat_selection.clear()
	elif hit in repeat_selection:
		repeat_selection.erase(hit)
	else:
		repeat_selection.append(hit)
	repeat_selection_changed.emit()
	queue_redraw()


func _row_height() -> float:
	return maxf(MIN_ROW, (size.y - TOP - 40.0) / 4.0)


func _beat_at(x: float) -> float:
	return (x - LEFT) / (size.x - LEFT - 16.0) * float(phrase.length_beats)


func _ruler_beat(x: float) -> float:
	var length := float(phrase.length_beats)
	var beat := _beat_at(x)
	var nearest := snappedf(beat, 1.0 / snap)
	return length if absf(beat - length) < absf(beat - nearest) else clampf(nearest, 0.0, length)


func overlaps_triplet(start: float, end: float) -> bool:
	for group: Dictionary in phrase.get("triplets", []):
		if start < group.end_beat and end > group.start_beat:
			return true
	return false


func _cancel_drag() -> void:
	if _drag_start >= 0.0:
		_drag_start = -1.0
		queue_redraw()


func _input(event: InputEvent) -> void:
	if _drag_start >= 0.0 and event.is_action_pressed("ui_cancel"):
		_cancel_drag()
		get_viewport().set_input_as_handled()


func _ruler_input(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_LEFT:
		_drag_start = _ruler_beat(event.position.x)
		_drag_end = _drag_start
		queue_redraw()
	else:
		var beat := _beat_at(event.position.x)
		for group: Dictionary in phrase.get("triplets", []):
			if beat >= group.start_beat and beat < group.end_beat:
				triplet_edit_requested.emit(group, true)
				break


func _gui_input(event: InputEvent) -> void:
	if phrase.get("rest", false):
		return
	if _drag_start >= 0.0 and event is InputEventMouseMotion:
		_drag_end = _ruler_beat(event.position.x)
		queue_redraw()
		accept_event()
		return
	if not event is InputEventMouseButton:
		return
	if event.button_index != MOUSE_BUTTON_LEFT and event.button_index != MOUSE_BUTTON_RIGHT:
		return
	var point: Vector2 = event.position
	if _drag_start >= 0.0:
		var start := _drag_start
		var end := _ruler_beat(point.x)
		_cancel_drag()
		var inside := Rect2(Vector2.ZERO, size).has_point(point) and point.x >= _scroll_x + LEFT - 6 and point.x < _visible_end()
		if not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and start != end and inside:
			triplet_edit_requested.emit({"start_beat": minf(start, end), "end_beat": maxf(start, end)}, false)
		accept_event()
		return
	if not event.pressed or (_scroll_x > 0.0 and point.x < _scroll_x + LEFT):
		return
	if point.y < TOP and point.x >= LEFT - 6 and point.x <= size.x - 10 and not repeat_editing:
		_ruler_input(event)
		accept_event()
		return
	var row := _row_height()
	if point.x < LEFT or point.y < TOP or point.y >= TOP + row * 4.0:
		return
	if repeat_editing:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_select_repeat_at(point)
		accept_event()
		return
	if point.x >= size.x - 16.0:
		return
	var cell := int((point.y - TOP) / row)
	var grid := PatternGrid.new(phrase, snap)
	var hit := _note_at(point, grid)
	var beat := float(phrase.notes[hit].beat) if hit >= 0 else grid.ticks[grid.slot_at(_beat_at(point.x))]
	note_toggled.emit(beat, cell)
	accept_event()

