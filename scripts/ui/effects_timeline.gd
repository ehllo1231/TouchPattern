extends Control

signal seek_requested(beat: float)
signal effect_selected(index: int)
signal edge_moved(index: int, key: String, beat: float)

const PX := 26.0
const LEFT := 16.0
const ROW := Rect2(0, 41, 0, 32)
const SongTime = preload("res://scripts/ui/editor_song_time.gd")
var song_time: SongTime
var chart := {}
var selected := -1
var cursor := 0.0
var first := 0.0
var drag_key := ""


func _init() -> void:
	custom_minimum_size.y = 132
	clip_contents = true


func _x(beat: float) -> float:
	return LEFT + (beat - first) * PX


func _rect(effect: Dictionary) -> Rect2:
	return Rect2(_x(effect.start_beat), ROW.position.y, (effect.end_beat - effect.start_beat) * PX, ROW.size.y)


func _ruler_text(beat: int) -> String:
	return "%d  ·  %s" % [beat, song_time.ruler_time(beat)]


func _ruler_text_rect(beat: int, label: String) -> Rect2:
	var width := get_theme_default_font().get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
	var rect := Rect2(_x(beat) + 2, 6, width, 20)
	return rect if rect.position.x >= 0 and rect.end.x <= size.x else Rect2()


func _seek_beat_at(point: Vector2) -> float:
	var beat := first + (point.x - LEFT) / PX
	if point.y < 26 and song_time != null and not song_time.chart.is_empty():
		var major := floori(beat / 4) * 4
		if major >= 0 and _ruler_text_rect(major, _ruler_text(major)).has_point(point):
			return float(major)
	return maxf(0, snappedf(beat, 0.25))


func _draw() -> void:
	var font := get_theme_default_font()
	for beat in range(floori(first), ceili(first + size.x / PX) + 1):
		var x := _x(beat)
		draw_line(Vector2(x, 26), Vector2(x, 115), AppStyle.LINE)
		if beat % 4 == 0 and song_time != null and not song_time.chart.is_empty():
			var label := _ruler_text(beat)
			var rect := _ruler_text_rect(beat, label)
			if rect.has_area():
				draw_string(font, Vector2(rect.position.x, 22), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, AppStyle.MUTED)
	var effects: Array = chart.get("effects", [])
	for index in effects.size():
		if index != selected:
			_draw_effect(_rect(effects[index]), false)
	if selected >= 0 and selected < effects.size():
		_draw_effect(_rect(effects[selected]), true)
	for phrase in chart.get("phrases", []):
		for key in ["show_beat", "response_beat"]:
			var rect := Rect2(_x(phrase[key]), 91, phrase.length_beats * PX, 10)
			var color := GameGrid.VIOLET if key == "show_beat" else GameGrid.TEAL
			draw_rect(rect, AppStyle.MUTED if phrase.get("rest", false) else color)
	var x := _x(cursor)
	draw_line(Vector2(x, 25), Vector2(x, 116), AppStyle.TEXT, 1.5)
	draw_colored_polygon(PackedVector2Array([Vector2(x-4,25), Vector2(x+4,25), Vector2(x,31)]), AppStyle.TEXT)


func _draw_effect(rect: Rect2, active: bool) -> void:
	draw_rect(rect, Color("364759") if active else AppStyle.LINE)
	draw_rect(rect, AppStyle.MINT if active else AppStyle.MUTED, false, 1.5)
	if rect.size.x > 28:
		draw_string(get_theme_default_font(), Vector2(maxf(rect.position.x, 0) + 8, rect.position.y + 22), "눈", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, AppStyle.TEXT)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and drag_key != "":
		var beat := maxf(0, snappedf(first + (event.position.x - LEFT) / PX, 0.25))
		edge_moved.emit(selected, drag_key, beat)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var effects: Array = chart.get("effects", [])
			var order := range(effects.size())
			order.reverse()
			if selected >= 0:
				order.erase(selected)
				order.push_front(selected)
			for i in order:
				var rect := _rect(effects[i])
				if rect.grow(3).has_point(event.position):
					effect_selected.emit(i)
					var left := absf(event.position.x - rect.position.x)
					var right := absf(event.position.x - rect.end.x)
					if minf(left, right) <= 7:
						drag_key = "start_beat" if left < right else "end_beat"
					return
			seek_requested.emit(_seek_beat_at(event.position))
		else:
			drag_key = ""
		accept_event()
