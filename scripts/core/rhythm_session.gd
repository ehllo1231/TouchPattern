class_name RhythmSession
extends RefCounted

signal judged(kind: String, cell: int, error_ms: float)

enum Achievement { NONE, FULL_COMBO, ALL_PERFECT }

const PERFECT := 0.050
const GOOD := 0.100
const WINDOW := 0.150

const DIAMOND_LEAD_BEATS := 2.0

class DemoChord:
	var beat: float
	var cells: Array[int] = []

	func _init(chart_beat: float) -> void:
		beat = chart_beat

var chart: Dictionary
var _transition_beats := PackedFloat64Array()
var _approach_starts := PackedFloat64Array()
var _warning_beats := PackedFloat64Array()
var _warning_phrases := PackedInt32Array()
var start_beat := -INF
var end_beat := 0.0
var phrase_indices: Array[int] = []
var notes: Array[Dictionary] = []
var demo_times := PackedFloat64Array()
var demo_chords_at: Dictionary[float, DemoChord] = {}
var score := 0
var combo := 0
var max_combo := 0
var resolved := 0
var counts: Dictionary = {"PERFECT": 0, "GOOD": 0, "OK": 0, "MISS": 0}


func _init(data: Dictionary, from_beat: float = -INF, only_phrase: int = -1) -> void:
	chart = data
	start_beat = from_beat
	var sections: Array[Dictionary] = []
	for index in chart.phrases.size():
		var phrase: Dictionary = chart.phrases[index]
		var show_beat := float(phrase.show_beat)
		var included: bool = show_beat >= start_beat and (only_phrase < 0 or index == only_phrase)
		var resting: bool = phrase.get("rest", false)
		sections.append({"beat": show_beat, "kind": "wait" if resting else "demo", "included": included, "index": index})
		sections.append({"beat": float(phrase.response_beat), "kind": "wait" if resting else "response", "included": included})
		if not included:
			continue
		phrase_indices.append(index)
		end_beat = maxf(end_beat, float(phrase.response_beat) + float(phrase.length_beats))
		for note in TouchChart.playable_notes(phrase):
			var beat := show_beat + float(note.beat)
			var onset := TouchChart.beat_to_seconds(chart, beat)
			demo_times.append(onset)
			if not demo_chords_at.has(onset):
				demo_chords_at[onset] = DemoChord.new(beat)
			demo_chords_at[onset].cells.append(int(note.cell))
			notes.append({"time": TouchChart.beat_to_seconds(chart, float(phrase.response_beat) + float(note.beat)), "cell": int(note.cell), "done": false})
	demo_times.sort()
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)

	sections.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.beat < b.beat)
	var previous_length := 0
	for i in sections.size():
		var current := sections[i]
		if current.kind == "demo":
			var phrase: Dictionary = chart.phrases[current.index]
			var length := GuiLayout.palette_beats(phrase.length_beats)
			var length_changed := previous_length != 0 and length != 0 and length != previous_length
			if current.included and (length_changed or phrase.get("force_warning", false)):
				_warning_beats.append(current.beat)
				_warning_phrases.append(current.index)
			previous_length = length
		if i == 0:
			continue
		var previous := sections[i - 1]
		if current.included and current.kind != previous.kind and current.kind != "wait" and previous.kind != "wait":
			_transition_beats.append(current.beat)
			_approach_starts.append(maxf(previous.beat, current.beat - DIAMOND_LEAD_BEATS))


# If cue windows overlap, show the nearest demo whose warning is still lit.
func warning_phrase_at(beat: float, lead_beats: float, gap_beats: float) -> int:
	var next := _warning_beats.bsearch(beat + gap_beats + 0.0000001, false)
	if next < _warning_beats.size() and _warning_beats[next] - beat <= lead_beats + 0.0000001:
		return _warning_phrases[next]
	return -1


# x is incoming flight progress, y is beats since arrival. Negative means inactive.
func diamond_cue_at(beat: float) -> Vector2:
	var next := _transition_beats.bsearch(beat + 0.0000001, false)
	var cue := Vector2(-1, -1)
	if next > 0:
		cue.y = maxf(0, beat - _transition_beats[next - 1])
	if next < _transition_beats.size() and beat >= _approach_starts[next]:
		cue.x = inverse_lerp(_approach_starts[next], _transition_beats[next], beat)
	return cue


func advance(song_seconds: float) -> void:
	for note in notes:
		if not note.done and song_seconds > float(note.time) + WINDOW + 0.000001:
			note.done = true
			resolved += 1
			combo = 0
			counts.MISS += 1
			judged.emit("MISS", int(note.cell), 0.0)


func auto_play(song_seconds: float) -> void:
	for note in notes:
		if float(note.time) > song_seconds:
			break
		if not note.done:
			# Judge at the authored time even when a frame spans several notes.
			hit(int(note.cell), float(note.time))


func hit(cell: int, song_seconds: float) -> String:
	advance(song_seconds)
	var phase := phase_at(song_seconds)
	if phase.kind == "wait" and phase.index >= 0:
		return "IGNORED"
	var nearest: Dictionary = {}
	var distance := WINDOW + 0.000001
	for note in notes:
		var difference := absf(song_seconds - float(note.time))
		if not note.done and int(note.cell) == cell and difference <= distance:
			nearest = note
			distance = difference
	if not nearest.is_empty():
		nearest.done = true
		resolved += 1
		combo += 1
		max_combo = maxi(max_combo, combo)
		var kind := "PERFECT" if distance <= PERFECT + 0.000001 else ("GOOD" if distance <= GOOD + 0.000001 else "OK")
		score += {"PERFECT": 1000, "GOOD": 700, "OK": 400}[kind]
		counts[kind] += 1
		judged.emit(kind, cell, (song_seconds - float(nearest.time)) * 1000.0)
		return kind
	if phase.kind == "response":
		combo = 0
		counts.MISS += 1
		judged.emit("MISS", cell, 0.0)
		return "MISS"
	return "IGNORED"


func achievement() -> Achievement:
	# A stray tap can add a MISS without consuming a note, even after the last hit.
	if notes.is_empty() or resolved != notes.size() or counts.MISS != 0:
		return Achievement.NONE
	return Achievement.ALL_PERFECT if counts.PERFECT == notes.size() else Achievement.FULL_COMBO


func accuracy() -> float:
	var denominator: int = counts.PERFECT + counts.GOOD + counts.OK + counts.MISS
	return 100.0 * float(score) / float(denominator * 1000) if denominator > 0 else 100.0


func phase_at(song_seconds: float) -> Dictionary:
	var beat := TouchChart.seconds_to_beat(chart, song_seconds)
	for index in phrase_indices:
		var phrase: Dictionary = chart.phrases[index]
		var length := float(phrase.length_beats)
		for kind in ["demo", "response"]:
			var start := float(phrase.show_beat if kind == "demo" else phrase.response_beat)
			if beat >= start and beat < start + length:
				return {"kind": "wait" if phrase.get("rest", false) else kind, "index": index, "song_beat": beat, "beat": beat - start, "progress": (beat - start) / length}
	return {"kind": "complete" if beat >= end_beat else "wait", "index": -1, "song_beat": beat, "beat": beat, "progress": 0.0}


func demos_between(from_seconds: float, to_seconds: float) -> Array[int]:
	var cells: Array[int] = []
	var i := demo_times.bsearch(from_seconds, false)
	while i < demo_times.size() and demo_times[i] <= to_seconds:
		var chord := demo_chords_at[demo_times[i]]
		cells.append_array(chord.cells)
		i += chord.cells.size()
	return cells

