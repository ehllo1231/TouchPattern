extends Control

signal edited(points: PackedVector2Array)

var points := PackedVector2Array()
var period := 2.0
var selected := -1


func _init() -> void:
	custom_minimum_size = Vector2(240, 154)
	mouse_filter = Control.MOUSE_FILTER_PASS


func configure(new_points: PackedVector2Array, new_period: float) -> void:
	points = new_points.duplicate()
	period = new_period
	queue_redraw()


func _plot() -> Rect2:
	return Rect2(43, 13, size.x - 58, size.y - 41)


func _position(point: Vector2) -> Vector2:
	var plot := _plot()
	return plot.position + Vector2(point.x, 1.0 - point.y) * plot.size


func _draw() -> void:
	if points.size() != 3:
		return
	var font := get_theme_default_font()
	var plot := _plot()
	draw_rect(plot, AppStyle.PANEL)
	for beat in range(int(period) + 1):
		var bottom := _position(Vector2(beat / period, 0))
		draw_line(bottom, Vector2(bottom.x, plot.position.y), AppStyle.LINE)
		draw_string(font, bottom + Vector2(-14, 19), "%d박" % beat, HORIZONTAL_ALIGNMENT_CENTER, 28, 12, AppStyle.MUTED)
	for percent in [0, 50, 100]:
		var left := _position(Vector2(0, percent / 100.0))
		draw_line(left, Vector2(plot.end.x, left.y), AppStyle.LINE)
		draw_string(font, Vector2(0, left.y + 4), "%d%%" % percent, HORIZONTAL_ALIGNMENT_RIGHT, 36, 12, AppStyle.MUTED)
	var line := PackedVector2Array([_position(Vector2(0, points[0].y))])
	for point in points:
		line.append(_position(point))
	line.append(_position(Vector2(1, points[2].y)))
	draw_polyline(line, GameGrid.VIOLET, 2, true)
	for index in range(3):
		draw_circle(_position(points[index]), 6, AppStyle.TEXT if index == selected else GameGrid.VIOLET, true, -1, true)

	if selected >= 0:
		var point := points[selected]
		var caption := "%.2f박 · %d%%" % [point.x * period, roundi(point.y * 100)]
		var y := plot.end.y - 8 if point.y > 0.5 else plot.position.y + 16
		draw_string(font, Vector2(plot.position.x, y), caption, HORIZONTAL_ALIGNMENT_CENTER, plot.size.x, 13, AppStyle.TEXT)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var nearest := 15.0
			for index in range(points.size()):
				var distance := _position(points[index]).distance_to(event.position)
				if distance < nearest:
					selected = index
					nearest = distance
		else:
			selected = -1
		queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion and selected >= 0:
		var relative: Vector2 = (event.position - _plot().position) / _plot().size
		var step := 0.05 / period
		var minimum := minf(points[selected].x, points[selected - 1].x + step) if selected > 0 else 0.0
		var maximum := maxf(points[selected].x, points[selected + 1].x - step) if selected < 2 else 1.0
		var x := clampf(snappedf(relative.x * period, 0.05) / period, minimum, maximum)
		points[selected] = Vector2(x, clampf(snappedf(1.0 - relative.y, 0.01), 0, 1))
		edited.emit(points.duplicate())
		queue_redraw()
		accept_event()


func _get_tooltip(at_position: Vector2) -> String:
	for point in points:
		if _position(point).distance_to(at_position) < 15:
			return "%.2f박 · %d%%" % [point.x * period, roundi(point.y * 100)]
	return ""
