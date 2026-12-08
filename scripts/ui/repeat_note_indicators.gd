extends Node2D

const STAR_SHADER := preload("res://scripts/ui/repeat_indicator_star.gdshader")
const Groups := preload("res://scripts/core/repeat_indicator_groups.gd")
const FADE_SECONDS := 0.035

class Group:
	var phrase_length: float
	var onsets := PackedFloat64Array()

class Lane:
	var starts := PackedFloat64Array()
	var groups: Dictionary[float, Group] = {}

var _lanes: Dictionary[int, Lane] = {}
var capacities := PackedInt32Array([0, 0, 0, 0])
var remaining_counts := PackedInt32Array([0, 0, 0, 0])
var fade_levels := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var last_light_levels := PackedFloat32Array([1.0, 1.0, 1.0, 1.0])
# Normalized travel; -1 is idle, 1 lets the contact light settle after arrival.
var travel_progress := PackedFloat64Array([-1.0, -1.0, -1.0, -1.0])
var _rim_progress := PackedFloat64Array([0.0, 0.0, 0.0, 0.0])
var _flights: Array[ColorRect] = []
var _layout: GuiLayout
var _phrase_lengths := PackedFloat64Array([4, 4, 4, 4])
@onready var _grid := get_parent() as GridPad


func _ready() -> void:
	var star_material := ShaderMaterial.new()
	star_material.shader = STAR_SHADER
	material = star_material
	for cell in 4:
		var flight := ColorRect.new()
		flight.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flight.material = star_material.duplicate()
		flight.hide()
		add_child(flight)
		_flights.append(flight)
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
			var cell := int(notes[run[0]].cell)
			if not _lanes.has(cell):
				_lanes[cell] = Lane.new()
			var lane := _lanes[cell]
			var start := float(phrase.show_beat)
			var group := Group.new()
			group.phrase_length = phrase.length_beats
			for note_index: int in run:
				var beat := start + float(notes[note_index].beat)
				group.onsets.append(TouchChart.beat_to_seconds(session.chart, beat))
			lane.groups[group.onsets[0]] = group
			lane.starts.append(group.onsets[0])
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
		var hit := group.onsets.bsearch(time, false) - 1
		# Only this hit owns its tail; a rest or an ordinary hit clears it.
		if hit == group.onsets.size() - 1 and demo_onsets[cell] != group.onsets[hit]:
			_set_cell(cell, 0, 0, 0.0)
		elif _layout.repeat_absorb_enabled:
			_show_absorption(cell, group, hit, time)
		else:
			_show_count(cell, group, hit, time, tile_strengths[cell])


func _show_absorption(cell: int, group: Group, hit: int, time: float) -> void:
	var onsets := group.onsets
	var future := onsets.size() - hit - 1
	var gap := INF
	if future > 0:
		gap = onsets[hit + 1] - onsets[hit]
	elif hit > 0:
		gap = onsets[hit] - onsets[hit - 1]
	var base_duration := _layout.repeat_travel_ms / 1000.0
	var travel_time := minf(base_duration, gap * 0.62)
	var finish := minf(base_duration * 1.52, gap * 0.93) if _layout.repeat_rim_percent > 0.0 else travel_time
	var age := time - onsets[hit]
	var slots := mini(onsets.size(), Groups.MAX_LIGHTS)
	var remaining := mini(future, slots)
	if age >= finish:
		_set_cell(cell, slots if remaining > 0 else 0, remaining, 0.0, 1.0, group.phrase_length)
		return
	var travel := clampf(age / travel_time, 0.0, 1.0)
	var contact := clampf(inverse_lerp(travel_time * 0.65, finish, age), 0.0, 1.0)
	_set_cell(cell, slots, remaining, 0.0, 1.0, group.phrase_length, travel, contact)


func _show_count(cell: int, group: Group, hit: int, time: float, tile_strength: float) -> void:
	var onsets := group.onsets
	var future := onsets.size() - hit - 1
	var include_current := _layout.repeat_include_current
	var slots := Groups.display_count(onsets.size(), include_current)
	var remaining := Groups.display_count(future + 1, include_current)
	var last_light := tile_strength if include_current and future == 0 else 1.0
	var fade := 0.0
	if remaining < slots:
		var duration := FADE_SECONDS
		if future > 0:
			duration = minf(duration, (onsets[hit + 1] - onsets[hit]) * 0.5)
		fade = 1.0 - smoothstep(onsets[hit], onsets[hit] + duration, time)
	if slots == 0 or last_light == 0.0 or (remaining == 0 and fade == 0.0):
		_set_cell(cell, 0, 0, 0.0)
	else:
		_set_cell(cell, slots, remaining, fade, last_light, group.phrase_length)


func show_preview(remaining_hits: int, phrase_length: float = 4.0, total_hits: int = 4) -> void:
	var include_current := _layout.repeat_counts_include_current()
	var slots := Groups.display_count(total_hits, include_current)
	var remaining := Groups.display_count(remaining_hits, include_current)
	for cell in 4:
		_set_cell(cell, slots, mini(remaining, slots), 0.0, 1.0, phrase_length)


func _set_cell(cell: int, slots: int, remaining: int, fade: float, last_light: float = 1.0, phrase_length: float = 4.0, travel: float = -1.0, contact: float = 0.0) -> void:
	if capacities[cell] == slots and remaining_counts[cell] == remaining and fade_levels[cell] == fade and last_light_levels[cell] == last_light and _phrase_lengths[cell] == phrase_length and travel_progress[cell] == travel and _rim_progress[cell] == contact:
		return
	capacities[cell] = slots
	remaining_counts[cell] = remaining
	fade_levels[cell] = fade
	last_light_levels[cell] = last_light
	_phrase_lengths[cell] = phrase_length
	travel_progress[cell] = travel
	_rim_progress[cell] = contact
	queue_redraw()


func clear() -> void:
	if capacities.count(0) == 4:
		return
	capacities.fill(0)
	remaining_counts.fill(0)
	fade_levels.fill(0.0)
	last_light_levels.fill(1.0)
	travel_progress.fill(-1.0)
	_rim_progress.fill(0.0)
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
		var flight := _flights[cell]
		flight.visible = travel_progress[cell] >= 0.0
		if flight.visible:
			var moving_slot := mini(solid, slots - 1)
			_draw_flight(cell, slot_center(cell, slots, moving_slot), star_size.x)
			# When the group exceeds the cap, refill its outer slot only after arrival.
			if solid == slots and travel_progress[cell] < 1.0:
				solid -= 1
		for slot in range(solid + int(fade_levels[cell] > 0.0)):
			var brightness := last_light_levels[cell] if slot < solid else fade_levels[cell]
			var center := slot_center(cell, slots, slot)
			draw_rect(Rect2(center - star_size * 0.5, star_size), Color(light_color(cell), brightness))


func _draw_flight(cell: int, origin: Vector2, star_width: float) -> void:
	var tile := _grid.cell_rect(cell)
	# Clamp to the nearest tile side. Inset to the luminous bevel in game_tile.gdshader.
	var rim := origin.clamp(tile.position + Vector2.ONE * 1.45, tile.end - Vector2.ONE * 1.45)
	var inward := origin.direction_to(rim)
	var tangent := Vector2(-inward.y, inward.x)
	var padding := star_width * 0.8
	var flight := _flights[cell]
	flight.rotation = inward.angle()
	flight.position = origin - (inward + tangent) * padding
	flight.size = Vector2(origin.distance_to(rim) + 2.0 * padding, 2.0 * padding)
	flight.color = light_color(cell)
	var shader := flight.material as ShaderMaterial
	shader.set_shader_parameter("quad_size", flight.size)
	shader.set_shader_parameter("progress", Vector2(travel_progress[cell], _rim_progress[cell]))
	shader.set_shader_parameter("intensity", Vector2(_layout.repeat_trail_percent, _layout.repeat_rim_percent) / 100.0)
