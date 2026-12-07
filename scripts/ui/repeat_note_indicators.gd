extends Node2D

const STAR_SHADER := preload("res://scripts/ui/repeat_indicator_star.gdshader")
const Groups := preload("res://scripts/core/repeat_indicator_groups.gd")
const FADE_SECONDS := 0.035

# Slot zero follows the final tile glow. Every other slot goes dark at a note onset.
class Group:
	var phrase_length: float
	var off_times := PackedFloat64Array()

class Lane:
	var starts := PackedFloat64Array()
	var groups: Dictionary[float, Group] = {}

var _lanes: Dictionary[int, Lane] = {}
var capacities := PackedInt32Array([0, 0, 0, 0])
var remaining_counts := PackedInt32Array([0, 0, 0, 0])
var fade_levels := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var last_light_levels := PackedFloat32Array([1.0, 1.0, 1.0, 1.0])
var _layout: GuiLayout
var _phrase_lengths := PackedFloat64Array([4, 4, 4, 4])
@onready var _grid := get_parent() as GridPad


func _ready() -> void:
	var star_material := ShaderMaterial.new()
	star_material.shader = STAR_SHADER
	material = star_material
	_grid.resized.connect(queue_redraw)


func apply_layout(layout: GuiLayout) -> void:
	_layout = layout
	queue_redraw()


func configure(session: RhythmSession) -> void:
	clear()
	_lanes.clear()
	for index in session.phrase_indices:
		var phrase: Dictionary = session.chart.phrases[index]
		var notes := TouchChart.playable_notes(phrase)
		for run: Array in Groups.runs(notes):
			if run.size() < 2:
				continue
			var cell := int(notes[run[0]].cell)
			if not _lanes.has(cell):
				_lanes[cell] = Lane.new()
			var lane := _lanes[cell]
			var start := float(phrase.show_beat)
			var onset := TouchChart.beat_to_seconds(session.chart, start + float(notes[run[0]].beat))
			var group := Group.new()
			group.phrase_length = phrase.length_beats
			for slot in mini(run.size(), Groups.MAX_LIGHTS) - 1:
				var beat := start + float(notes[run[-1 - slot]].beat)
				group.off_times.append(TouchChart.beat_to_seconds(session.chart, beat))
			lane.groups[onset] = group
			lane.starts.append(onset)
	for lane: Lane in _lanes.values():
		lane.starts.sort()


func show_at(time: float, demo_onsets: PackedFloat64Array, tile_strengths: PackedFloat32Array) -> void:
	for cell: int in _lanes:
		var lane := _lanes[cell]
		var index := lane.starts.bsearch(time, false) - 1
		if index < 0:
			_set_cell(cell, 0, 0, 0.0)
			continue
		var group := lane.groups[lane.starts[index]]
		var stops := group.off_times
		var slots := stops.size() + 1
		var remaining := 1
		while remaining < slots and time < stops[remaining - 1]:
			remaining += 1
		var last_light := 1.0
		if remaining == 1:
			# A later, unmarked hit on this tile must not relight the last star.
			if demo_onsets[cell] != stops[0] or tile_strengths[cell] <= 0.0:
				_set_cell(cell, 0, 0, 0.0)
				continue
			last_light = tile_strengths[cell]
		var fade := 0.0
		if remaining < slots:
			var onset := stops[remaining - 1]
			var duration := FADE_SECONDS
			if remaining > 1:
				duration = minf(duration, (stops[remaining - 2] - onset) * 0.5)
			fade = 1.0 - smoothstep(onset, onset + duration, time)
		_set_cell(cell, slots, remaining, fade, last_light, group.phrase_length)


func show_preview(remaining: int, phrase_length: float = 4.0) -> void:
	for cell in 4:
		_set_cell(cell, Groups.MAX_LIGHTS, clampi(remaining, 0, Groups.MAX_LIGHTS), 0.0, 1.0, phrase_length)


func _set_cell(cell: int, slots: int, remaining: int, fade: float, last_light: float = 1.0, phrase_length: float = 4.0) -> void:
	if capacities[cell] == slots and remaining_counts[cell] == remaining and fade_levels[cell] == fade and last_light_levels[cell] == last_light and _phrase_lengths[cell] == phrase_length:
		return
	capacities[cell] = slots
	remaining_counts[cell] = remaining
	fade_levels[cell] = fade
	last_light_levels[cell] = last_light
	_phrase_lengths[cell] = phrase_length
	queue_redraw()


func clear() -> void:
	if capacities.count(0) == 4:
		return
	capacities.fill(0)
	remaining_counts.fill(0)
	fade_levels.fill(0.0)
	last_light_levels.fill(1.0)
	queue_redraw()


func slot_center(cell: int, slots: int, slot: int) -> Vector2:
	var rect := _grid.cell_rect(cell)
	var outward := Vector2.UP if cell < 2 else Vector2.DOWN
	var along := Vector2.RIGHT
	if _layout.repeat_orientation == VERTICAL:
		outward = Vector2.LEFT if cell % 2 == 0 else Vector2.RIGHT
		along = Vector2.DOWN
	if not _layout.repeat_from_end(cell):
		along = -along
	var midpoint := rect.get_center() + outward * rect.size.x * 0.65
	var offset := (float(slot) - (slots - 1) * 0.5) * rect.size.x * 0.20
	return midpoint + along * offset


func light_color(cell: int) -> Color:
	return _layout.demo_light_color(_phrase_lengths[cell])


func _draw() -> void:
	for cell in range(4):
		var slots := capacities[cell]
		var solid := remaining_counts[cell]
		var star_size := Vector2.ONE * _grid.cell_rect(cell).size.x * 0.20
		for slot in range(solid + int(fade_levels[cell] > 0.0)):
			var brightness := last_light_levels[cell] if slot < solid else fade_levels[cell]
			var center := slot_center(cell, slots, slot)
			draw_rect(Rect2(center - star_size * 0.5, star_size), Color(light_color(cell), brightness))
