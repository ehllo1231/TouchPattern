extends "res://tests/eighth_note_playback.gd"

# Exercise both editor buttons on a populated chart. Keep the beat numbers
# independent of the analyzer: the first counted pulse here is chart beat 1.
const FOLDER := "res://Songs/夜明けごっこ/"
const FILES := ["夜明けごっこ (easy).json", "夜明けごっこ.json", "夜明けごっこ(hard).json"]

# Chart quarter -> source microseconds. Number the percussion by its neighbors
# where the bass part crosses it. These are local maxima of the dry 4.2–12 kHz
# rise measured with tools/measure_eighths.py (treble_envelope, quadratic peak).
# Leave the independent bass annotations intact, including the conflicting hits.
const PERCUSSION_US := {
	81: 34138451, 82: 34561845, 98: 41314365, 99: 41738364, 100: 42147365,
	178: 75100381, 179: 75533656, 180: 75958215, 181: 76372917, 182: 76799401,
	183: 77225922, 184: 77644703, 262: 110602246, 352: 148627739, 359: 151568605,
	360: 152002571, 564: 238196541, 588: 248334409, 589: 248763020,
}

# The Hard arrangement follows the drums more closely on the sixteenths.
# At beat 167 the earlier high-frequency edge precedes the kick.
const HARD_DRUMS_US := {
	40.5: 17042745, 41.0: 17249312, 77.0: 32450784,
	87.5: 36878205, 88.0: 37085669, 88.5: 37288810,
	145.0: 61159014, 146.0: 61573629, 147.0: 62014331, 148.0: 62434783,
	149.0: 62847194, 150.0: 63264245, 151.0: 63705488, 152.0: 64122113,
	153.0: 64547411, 154.0: 64969272, 155.0: 65388089, 156.0: 65815457,
	157.0: 66236146, 158.0: 66659550, 159.0: 67084151, 160.0: 67506504,
	161.0: 67925064, 162.0: 68353119, 163.0: 68774392, 164.0: 69189656,
	165.0: 69615230, 166.0: 70044947, 168.0: 70884223,
}


func hard_reference(common: Dictionary, chart: Dictionary, reference: Dictionary) -> Dictionary:
	# [chart beat, source microseconds] by passband in Hz. These are measured
	# from the dry Godot stereo mix (treble_envelope, quadratic peak), before
	# fitting the map. The 2.1–4.2 kHz band separates attacks from vocal edges.
	var extra: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(
			"res://tests/fixtures/yoake_hard_attacks_us.json"))
	var hits := HARD_DRUMS_US.duplicate()
	hits[167.0] = reference[167.0]
	for beat: int in PERCUSSION_US:
		if beat < chart.audio_end_beat:
			hits[float(beat)] = PERCUSSION_US[beat]
	for band: Array in extra.values():
		for hit: Array in band:
			check(not hits.has(hit[0]), "Duplicate Hard attack at %s" % hit[0])
			hits[hit[0]] = hit[1]
	check(hits.size() == 346, "Hard source attacks")
	for beat: float in hits:
		var us := TouchChart.beat_to_seconds(chart, beat) * 1e6
		check(absf(us - hits[beat]) < LIMIT_US, "Hard attack at beat %s" % beat)
	# Silent subdivisions are grid checks, never additional measured attacks.
	var grid := hits.duplicate()
	for beat in [1.0, 241.0]:
		grid[beat] = TouchChart.beat_to_seconds(common, beat) * 1e6
	var anchors := grid.keys()
	anchors.sort()
	for i in range(1, anchors.size()):
		var left: float = anchors[i - 1]
		var right: float = anchors[i]
		var pos := left + 0.25
		while pos < right:
			var expected := lerpf(grid[left], grid[right], inverse_lerp(left, right, pos))
			check(absf(TouchChart.beat_to_seconds(chart, pos) * 1e6 - expected) < LIMIT_US, "Hard grid at %s" % pos)
			pos += 0.25
	for beat in [149.5, 154.5, 155.5, 157.5, 162.5]:
		var midpoint: float = 0.5 * (hits[beat - 0.5] + hits[beat + 0.5])
		check(absf(TouchChart.beat_to_seconds(chart, beat) * 1e6 - midpoint) < LIMIT_US, "Hard subdivision at %s" % beat)
	for change in common.bpm_changes:
		var beat := float(change.beat)
		if beat > 1.0 and beat < 241.0:
			continue
		var diff := TouchChart.beat_to_seconds(chart, beat) - TouchChart.beat_to_seconds(common, beat)
		check(absf(diff * 1e6) < LIMIT_US, "Keep the shared boundary at beat %s" % beat)
	return hits


func check_claps(maker: ChartMaker, reference: Dictionary, label: String) -> void:
	var music := TouchChart.load_audio(TouchChart.audio_path(maker.chart, maker.chart_path))
	var beats := PackedFloat64Array()
	for phrase in maker.chart.phrases:
		for note in TouchChart.playable_notes(phrase):
			beats.append(phrase.show_beat + note.beat)
			beats.append(phrase.response_beat + note.beat)
	beats.sort()
	var claps := render(maker, music)
	var schedule := 0.0
	var worst := 0.0
	var measured := 0
	for i in mini(beats.size(), claps.size()):
		var time := TouchChart.beat_to_seconds(maker.chart, beats[i]) * 1e6
		schedule = maxf(schedule, absf(claps[i] - time))
		if reference.has(beats[i]):
			measured += 1
			worst = maxf(worst, absf(claps[i] - reference[beats[i]]))
	print("%s: %d/%d claps, max schedule %.4f ms, %d reference hits, max music %.4f ms" % [
		label, claps.size(), beats.size(), schedule / 1000, measured, worst / 1000])
	check(claps.size() == beats.size() and schedule < LIMIT_US, label + ": scheduled claps")
	check(measured > 0 and worst < LIMIT_US, label + ": numbered attacks")


func run() -> void:
	var maker := ChartMaker.new()
	maker.preferences_path = "user://tests/authored_timing_%d.cfg" % OS.get_process_id()
	maker.note_sounds.preferences_path = maker.preferences_path
	root.add_child(maker)
	maker.clock.player.volume_db = -80.0
	maker.note_sounds.set_enabled(true, false)
	maker.note_sounds.set_volume_percent(100, false)
	maker.auto_mode_check.button_pressed = true
	var bass := {}
	var refs: Array = JSON.parse_string(FileAccess.get_file_as_string(REFERENCES))["夜明けごっこ"]
	for hit: Array in refs:
		bass[1.0 + hit[0] * 0.5] = hit[1]
	var reference := bass.duplicate()
	for beat: int in PERCUSSION_US:
		reference[float(beat)] = PERCUSSION_US[beat]
	var common := {}
	for file: String in FILES:
		check(maker._load_chart(FOLDER + file), "Open " + file)
		var chart := maker.chart
		if common.is_empty():
			common = chart.duplicate(true)
		check(chart.bpm == common.bpm and chart.offset_seconds == common.offset_seconds, "Shared opening " + file)
		if chart.difficulty == "hard":
			check_claps(maker, hard_reference(common, chart, reference), file)
		else:
			check(TouchChart.same_bpm_changes(chart.get("bpm_changes", []), common.get("bpm_changes", [])), "Shared timing " + file)
			check_claps(maker, reference, file)

	# Recreate the fixed-tempo version in memory and reopen it like a user.
	maker._load_chart(FOLDER + FILES[1])
	var original := maker.chart.duplicate(true)
	var draft := original.duplicate(true)
	draft.erase("bpm_changes")
	draft.bpm = 142.021
	draft.offset_seconds = -0.078
	var scratch := "user://tests/fixed_song_%d.json" % OS.get_process_id()
	check(TouchChart.write(draft, maker.chart_path, scratch).is_empty(), "Save a fixed chart copy")
	check(maker._load_chart(scratch) and maker.variable_bpm_check.button_pressed, "Reopen ready to find sections")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(scratch))
	await analyze(maker, maker.offset_align_button)
	print("Fixed offset: ", maker.status_label.text)
	check(absf(maker.chart.offset_seconds - common.offset_seconds) < 0.0005, "Recover the opening pulse, not the average delay")
	check(maker.chart.bpm == draft.bpm and not maker.chart.has("bpm_changes"), "Fine adjustment only translates the grid")
	maker.offset_spin.value = draft.offset_seconds
	await analyze(maker, maker.bpm_find_button)
	print("Authored BPM: ", maker.status_label.text)
	check(maker.chart.phrases == original.phrases, "Keep the original placement")
	check(absf(maker.chart.offset_seconds - common.offset_seconds) < 0.0005, "Restore beat zero")
	var fitted := maker.chart.duplicate(true)
	var aligned := 0
	for beat: float in bass:
		if absf(TouchChart.beat_to_seconds(fitted, beat) * 1e6 - bass[beat]) < LIMIT_US:
			aligned += 1
	print("Bass alone: %d/%d within 1 ms" % [aligned, bass.size()])
	var worst := 0.0
	for beat: float in reference:
		worst = maxf(worst, absf(TouchChart.beat_to_seconds(fitted, beat) * 1e6 - reference[beat]))
	print("Full track: %d attacks, max %.4f ms" % [reference.size(), worst / 1000.0])
	check(worst < LIMIT_US, "Fit the same numbered attacks throughout the song")
	check_claps(maker, reference, "Rebuilt")
	await analyze(maker, maker.bpm_find_button)
	print("Repeat BPM: ", maker.status_label.text)
	check(maker.chart == fitted, "Repeated search keeps the calibrated chart")
	for shift in [0.037, -0.037]:
		maker.offset_spin.value = fitted.offset_seconds + shift
		await analyze(maker, maker.offset_align_button)
		print("Adjusted: ", maker.status_label.text)
		check(maker.chart == fitted, "Recover the same offset from %s ms" % (shift * 1000))
	maker.queue_free()
	await process_frame
	await create_timer(0.15).timeout
	quit(1 if failures else 0)
