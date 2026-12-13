extends RefCounted

# Local beats for every cell boundary, including the end of the phrase.
# The overview uses song-aligned ticks, the editor uses pattern-aligned ticks.
var ticks := PackedFloat64Array()
var spans := PackedFloat64Array()


func _init(phrase: Dictionary, snap: int, origin: float = 0.0) -> void:
	var length := float(phrase.length_beats)
	var start := 0.0
	for group: Dictionary in phrase.get("triplets", []):
		_regular_ticks(start, group.start_beat, snap, origin)
		var step := (float(group.end_beat) - float(group.start_beat)) / 3.0
		for i in 3:
			ticks.append(float(group.start_beat) + i * step)
		start = group.end_beat
	_regular_ticks(start, length, snap, origin)
	ticks.append(length)
	_measure_notes(phrase.notes)


func _regular_ticks(start: float, end: float, snap: int, origin: float) -> void:
	if start >= end:
		return
	ticks.append(start)
	var tick := floori((origin + start) * snap + 0.000001) + 1
	while float(tick) / snap - origin < end - 0.000001:
		ticks.append(float(tick) / snap - origin)
		tick += 1


func slot_at(beat: float) -> int:
	return clampi(ticks.bsearch(beat + 0.000001) - 1, 0, ticks.size() - 2)


# A preserved off-grid note must not cover the next note or the next slot.
func _measure_notes(notes: Array) -> void:
	spans.resize(notes.size())
	var order := range(notes.size())
	order.sort_custom(func(a: int, b: int) -> bool: return notes[a].beat > notes[b].beat)
	var next := [INF, INF, INF, INF]
	for index: int in order:
		var beat := float(notes[index].beat)
		var cell := int(notes[index].cell)
		spans[index] = minf(next[cell], ticks[slot_at(beat) + 1]) - beat
		next[cell] = beat
