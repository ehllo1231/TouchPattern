extends Node2D

const STAR_SHADER := preload("res://scripts/ui/repeat_indicator_star.gdshader")
const Groups := preload("res://scripts/core/repeat_indicator_groups.gd")
const FADE_SECONDS := 0.035
# Tile order is top-left, top-right, bottom-left, bottom-right. Slot zero
# stays lit longest, so each direction points toward the first star to go dark.
const OUTWARD := [Vector2.LEFT, Vector2.UP, Vector2.DOWN, Vector2.RIGHT]
const ALONG := [Vector2.UP, Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]

# Each lane contains only authored groups. The last note extinguishes slot zero.
class Lane:
	var starts := PackedFloat64Array()
	var off_times: Array[PackedFloat64Array] = []

var _phrases: Dictionary[int, Dictionary] = {}
var capacities := PackedInt32Array([0, 0, 0, 0])
var remaining_counts := PackedInt32Array([0, 0, 0, 0])
var fade_levels := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var tint := Color.WHITE:
	set(value):
		if tint != value:
			tint = value
			queue_redraw()
@onready var _grid := get_parent() as GridPad


func _ready() -> void:
	var star_material := ShaderMaterial.new()
	star_material.shader = STAR_SHADER
	material = star_material
	_grid.resized.connect(queue_redraw)


func configure(session: RhythmSession) -> void:
	clear()
	_phrases.clear()
	for index in session.phrase_indices:
		var phrase: Dictionary = session.chart.phrases[index]
		var notes := TouchChart.playable_notes(phrase)
		for run: Array in Groups.runs(notes):
			if not _phrases.has(index):
				_phrases[index] = {}
			var cell := int(notes[run[0]].cell)
			var lanes := _phrases[index]
			if not lanes.has(cell):
				lanes[cell] = Lane.new()
			var lane: Lane = lanes[cell]
			var start := float(phrase.show_beat)
			lane.starts.append(TouchChart.beat_to_seconds(session.chart, start + float(notes[run[0]].beat)))
			var stops := PackedFloat64Array()
			for slot in mini(run.size() - 1, Groups.MAX_LIGHTS):
				var beat := start + float(notes[run[-1 - slot]].beat)
				stops.append(TouchChart.beat_to_seconds(session.chart, beat))
			lane.off_times.append(stops)


func show_at(phrase_index: int, time: float) -> void:
	if not _phrases.has(phrase_index):
		clear()
		return
	var lanes := _phrases[phrase_index]
	for cell in range(4):
		var lane: Lane = lanes.get(cell)
		var group := lane.starts.bsearch(time, false) - 1 if lane != null else -1
		if group < 0:
			_set_cell(cell, 0, 0, 0.0)
			continue
		var stops := lane.off_times[group]
		var remaining := 0
		while remaining < stops.size() and time < stops[remaining]:
			remaining += 1
		var fade := 0.0
		if remaining < stops.size():
			var onset := stops[remaining]
			var duration := FADE_SECONDS
			if remaining > 0:
				duration = minf(duration, (stops[remaining - 1] - onset) * 0.5)
			fade = 1.0 - smoothstep(onset, onset + duration, time)
		_set_cell(cell, stops.size(), remaining, fade)


func _set_cell(cell: int, slots: int, remaining: int, fade: float) -> void:
	if capacities[cell] == slots and remaining_counts[cell] == remaining and fade_levels[cell] == fade:
		return
	capacities[cell] = slots
	remaining_counts[cell] = remaining
	fade_levels[cell] = fade
	queue_redraw()


func clear() -> void:
	if capacities.count(0) == 4:
		return
	capacities.fill(0)
	remaining_counts.fill(0)
	fade_levels.fill(0.0)
	queue_redraw()


func slot_center(cell: int, slots: int, slot: int) -> Vector2:
	var rect := _grid.cell_rect(cell)
	var midpoint: Vector2 = rect.get_center() + OUTWARD[cell] * rect.size.x * 0.65
	var offset := (float(slot) - (slots - 1) * 0.5) * rect.size.x * 0.20
	return midpoint + ALONG[cell] * offset


func _draw() -> void:
	for cell in range(4):
		var slots := capacities[cell]
		var solid := remaining_counts[cell]
		var star_size := Vector2.ONE * _grid.cell_rect(cell).size.x * 0.20
		for slot in range(solid + int(fade_levels[cell] > 0.0)):
			var brightness := 1.0 if slot < solid else fade_levels[cell]
			var center := slot_center(cell, slots, slot)
			draw_rect(Rect2(center - star_size * 0.5, star_size), Color(tint, brightness))
