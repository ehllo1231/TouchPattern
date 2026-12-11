class_name PatternTimeline
extends Control

signal note_toggled(beat: float, cell: int)
signal repeat_selection_changed

const RepeatIndicators = preload("res://scripts/core/repeat_indicator_groups.gd")
const SongTime = preload("res://scripts/ui/editor_song_time.gd")

var phrase: Dictionary = {"length_beats": 4.0, "notes": []}
var song_time: SongTime
var response_selected := false
var snap := 4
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


func set_phrase(data: Dictionary) -> void:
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
	repeat_editing = enabled
	repeat_selection.clear()
	repeat_selection_changed.emit()
	queue_redraw()


func clear_preview() -> void:
	playhead = -1.0
	preview_highlights.clear()
	queue_redraw()


func _draw() -> void:
	var length := float(phrase.length_beats)
	var width := (size.x - LEFT - 16.0) / length
	var row := _row_height()
	var font := get_theme_default_font()
	for cell in range(4):
		var rect := Rect2(LEFT, TOP + row * cell, size.x - LEFT - 16.0, row - 4.0)
		draw_style_box(AppStyle.box(Color("0b1320"), 6), rect)
		draw_string(font, Vector2(12, TOP + row * cell + row / 2.0 + 5.0), AppStyle.KEYS[cell], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, AppStyle.CELLS[cell])
	for tick in range(int(ceil(length * snap)) + 1):
		var beat := float(tick) / float(snap)
		if beat > length:
			continue
		var x := LEFT + beat * width
		var is_beat := tick % snap == 0
		draw_line(Vector2(x, TOP), Vector2(x, TOP + 4.0 * row - 4.0), AppStyle.LINE if is_beat else Color("182234"), 1.0)
		if is_beat:
			var label := str(int(beat))
			if song_time != null and not song_time.chart.is_empty():
				var start := float(phrase.response_beat if response_selected else phrase.show_beat)
				label += "  ·  " + song_time.ruler_time(start + beat)
			var label_x := minf(x + 3.0, size.x - font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
			draw_string(font, Vector2(label_x, 23.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, AppStyle.MUTED)
	var notes := TouchChart.playable_notes(phrase)
	for index in range(notes.size()):
		var note: Dictionary = notes[index]
		var cell := int(note.cell)
		var rect := _note_rect(note, width, row)
		var selected := index in repeat_selection
		var fill := AppStyle.box(AppStyle.CELLS[cell], 6)
		if selected:
			fill.bg_color = AppStyle.CELLS[cell].darkened(0.55)
			fill.border_color = AppStyle.CELLS[cell]
			fill.set_border_width_all(2)
		draw_style_box(fill, rect)
		if repeat_counts.has(index):
			var baseline := Vector2(rect.position.x, rect.get_center().y + 4.0)
			draw_string(font, baseline, str(repeat_counts[index]), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, 12, AppStyle.TEXT if selected else AppStyle.BG)
		var strength := float(preview_highlights.get(index, 0.0))
		if strength > 0.0:
			var outline := AppStyle.box(Color.TRANSPARENT, 8, Color(AppStyle.TEXT, strength))
			outline.set_border_width_all(3)
			draw_style_box(outline, rect.grow(3.0))
	if playhead >= 0.0 and playhead < length:
		var x := LEFT + playhead * width
		draw_line(Vector2(x, TOP - 6.0), Vector2(x, TOP + 4.0 * row), AppStyle.TEXT, 2.0)
	var hint := "쉬기 · 총 %s박 대기" % str(2.0 * length).trim_suffix(".0") if phrase.get("rest", false) else "빈칸은 쉼표 · 같은 박자에 여러 칸을 찍으면 동시치기"
	if repeat_editing and not phrase.get("rest", false):
		hint = "한 타 또는 같은 칸의 연속 노트를 선택 · 숫자는 이 타에 표시할 별빛 수"
		if not repeat_selection.is_empty():
			hint = "%d개 선택 · 빈칸을 클릭하면 선택 취소 · 숫자는 이 타에 표시할 별빛 수" % repeat_selection.size()
	draw_string(font, Vector2(LEFT, TOP + 4.0 * row + 24.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, AppStyle.MUTED)


func _note_rect(note: Dictionary, width: float, row: float) -> Rect2:
	return Rect2(LEFT + float(note.beat) * width + 3.0, TOP + int(note.cell) * row + 6.0, maxf(8.0, width / float(snap) - 6.0), row - 16.0)


func _note_at(point: Vector2) -> int:
	var width := (size.x - LEFT - 16.0) / float(phrase.length_beats)
	var row := _row_height()
	var hit := -1
	var latest_beat := -INF
	for index in phrase.notes.size():
		var note: Dictionary = phrase.notes[index]
		if float(note.beat) > latest_beat and _note_rect(note, width, row).has_point(point):
			hit = index
			latest_beat = float(note.beat)
	return hit


func _get_tooltip(at_position: Vector2) -> String:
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


func _gui_input(event: InputEvent) -> void:
	if phrase.get("rest", false) or not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index != MOUSE_BUTTON_LEFT and event.button_index != MOUSE_BUTTON_RIGHT:
		return
	var point: Vector2 = event.position
	var length := float(phrase.length_beats)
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
	var beat := floorf((point.x - LEFT) / (size.x - LEFT - 16.0) * length * snap) / float(snap)
	note_toggled.emit(beat, cell)
	accept_event()

