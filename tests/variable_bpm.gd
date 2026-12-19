extends SceneTree

const OFFSET := 0.371
const RATE := 8000
var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)


func click_track(tempos: Array, beats_per_section: int = 32, omit_beats: bool = false, quiet_from: int = -1) -> AudioStreamWAV:
	var data := PackedByteArray()
	var time := OFFSET
	var song_beat := 0
	for bpm: float in tempos:
		for beat in range(beats_per_section):
			var period := 60.0 / bpm
			data.resize(ceili((time + period) * RATE) * 2)
			var pattern_beat := song_beat if beats_per_section == 1 else beat
			for subdivision in range(2 if pattern_beat % 8 < 4 else 1):
				if omit_beats and pattern_beat % 7 == 2 and subdivision == 0:
					continue
				var start := roundi((time + subdivision * period * 0.5) * RATE)
				var amplitude := 24000 if subdivision == 0 else 6000
				if quiet_from >= 0 and song_beat >= quiet_from:
					amplitude = roundi(amplitude * 0.12)
				for i in range(100):
					data.encode_s16(2 * (start + i), int(amplitude * exp(-i / 18.0) * sin(i * 1.3)))
			time += period
			song_beat += 1
	var audio := AudioStreamWAV.new()
	audio.mix_rate = RATE
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	audio.data = data
	return audio


func check_ramp(start: float, finish: float, sparse_outro: bool) -> void:
	var tempos: Array = []
	var expected := PackedFloat64Array()
	var time := OFFSET
	for beat in range(96):
		var progress := clampf((beat - 56.0) / 26.0, 0.0, 1.0)
		var tempo := lerpf(start, finish, progress)
		tempos.append(tempo)
		expected.append(time)
		time += 60.0 / tempo
	var audio := click_track(tempos, 1, sparse_outro, 56 if sparse_outro else -1)
	var result := BpmDetector.new().analyze_changes(audio, start, OFFSET)
	if start == finish:
		check(result.get("error", "") == "" and result.get("bpm_changes", [1]).is_empty(), "A quiet outro with rests alone does not create a slowdown")
		return
	check(result.get("error", "") == "" and result.get("bpm_changes", []).size() >= 2, "Find a gradual tempo change: " + str(result))
	if not result.has("bpm"):
		return
	result.offset_seconds = OFFSET
	var worst := 0.0
	for beat in expected.size():
		worst = maxf(worst, absf(TouchChart.beat_to_seconds(result, beat) - expected[beat]))
	check(worst < 0.035, "Worst quarter-note error in %s to %s BPM ramp: %.4fs, %s" % [start, finish, worst, result])
	check(absf(result.bpm - start) < 0.15 and not result.bpm_changes.is_empty() and absf(result.bpm_changes[-1].bpm - finish) < 0.25, "Keep stable tempos on both sides of the ramp")


func wait_for_analysis(maker: ChartMaker) -> void:
	var deadline := Time.get_ticks_msec() + 30000
	while maker._beat_analysis_thread != null and Time.get_ticks_msec() < deadline:
		await process_frame
	check(maker._beat_analysis_thread == null, "Analysis completes")


func check_drum_timing() -> void:
	var fixed := {"bpm": 120.0, "offset_seconds": 0.0}
	var points: Array[Vector2] = []
	var drums: Array[Vector2] = []
	for i in 33:
		var time := i * 0.5
		drums.append(Vector2(time, 0.04))
		if i == 8:
			time -= 0.065
		elif i == 13 or (i >= 18 and i < 25):
			time += 0.030
		points.append(Vector2(i, time))
	var bass := BpmDetector.NewSongGrid.from_times(points, 0.0002)
	var sparse := BpmDetector.Competition._check_drum_intervals(bass, fixed, drums.slice(6, 11), 16.0, 0.0)
	check(sparse == bass, "A handful of cymbal hits cannot move the beat")
	var timing := BpmDetector.Competition._check_drum_intervals(bass, fixed, drums, 16.0, 0.0)
	check(absf(TouchChart.beat_to_seconds(timing, 8) - 4.0) < 0.001, "Use the steady drum pulse at a short-long reversal")
	check(absf(TouchChart.beat_to_seconds(timing, 13) - 6.53) < 0.001, "Keep an isolated small accent")
	check(absf(TouchChart.beat_to_seconds(timing, 21) - 10.5) < 0.001, "Keep time through a sustained bass displacement")


func run() -> void:
	check_drum_timing()
	# The pickup is longer than the following beats. Reconstruct the silent
	# lead-in without moving any of the measured pulses or double-shifting it.
	var measured := {"offset_seconds": 0.38, "bpm": 100.0, "bpm_changes": [{"beat": 1.0, "bpm": 120.0}, {"beat": 9.5, "bpm": 130.0}]}
	var authored := {"offset_seconds": -0.10, "bpm": 120.0}
	var anchored := BpmDetector.NewSongGrid.on_chart(measured, authored, 0.0)
	check(absf(anchored.offset_seconds + 0.120) < 0.0005, "An uneven pickup does not define the silent beat before it")
	for pulse in [0.0, 1.0, 9.5, 22.0]:
		check(absf(TouchChart.beat_to_seconds(anchored, pulse + 1.0) - TouchChart.beat_to_seconds(measured, pulse)) < 0.001, "Retain attack time at %s" % pulse)
	var later := BpmDetector.NewSongGrid.on_chart(measured, {"offset_seconds": 1.48, "bpm": 120.0}, 0.0)
	check(later.bpm == 120.0 and later.bpm_changes[0].beat == 7.5 and measured.bpm_changes[0].beat == 1.0, "Trim earlier sections without mutating the source map")
	var chart := {"offset_seconds": -0.13, "bpm": 120.0, "bpm_changes": [{"beat": 3.5, "bpm": 150}, {"beat": 9, "bpm": 80}]}
	for point: Vector2 in [Vector2(-1, -0.63), Vector2(3.5, 1.62), Vector2(5, 2.22), Vector2(9, 3.82), Vector2(10, 4.57)]:
		check(absf(TouchChart.beat_to_seconds(chart, point.x) - point.y) < 0.00001, "Piecewise time at beat %s" % point.x)
		check(absf(TouchChart.seconds_to_beat(chart, point.y) - point.x) < 0.00001, "Inverse at time %s" % point.y)
	for malformed in [null, {}, [4], [{"beat": 0, "bpm": 100}], [{"beat": 8, "bpm": 0}], [{"beat": 8, "bpm": 100}, {"beat": 8, "bpm": 140}]]:
		check(not TouchChart.validate_bpm_changes(malformed).is_empty(), "Malformed timing is rejected")
	var detector := BpmDetector.new()
	check(not detector.analyze(click_track([92, 92, 92]), 92).get("grid_drifts", true), "A constant offset does not imply drift")
	check(detector.analyze(click_track([93, 92, 92, 92]), 92).get("grid_drifts", false), "Fixed BPM analysis flags a drifting grid even for a small tempo change")
	var steady := BpmDetector.new().analyze_changes(click_track([116.123, 116.123]), 112, OFFSET)
	check(steady.get("bpm_changes", [1]).is_empty() and absf(steady.get("bpm", 0.0) - 116.123) < 0.015, "Steady fractional tempo with varying subdivisions: " + str(steady))
	check_ramp(80.6, 80.6, true)
	check_ramp(80.6, 75.0, true)
	check_ramp(92.0, 120.0, false)
	for tempo: float in [60.0, 124.0, 130.0, 240.0]:
		var short_run := BpmDetector.new().analyze_changes(click_track([120, tempo, 120], 8), 120, OFFSET + 0.025)
		var points: Array = short_run.get("bpm_changes", [])
		check(points.size() == 2 and points[0].beat == 8 and absf(points[0].bpm - tempo) < 0.1 and points[1].beat == 16, "Detect short accented changes from a rough offset: " + str(short_run))
	var sparse := BpmDetector.new().analyze_changes(click_track([120, 130, 120], 32, true), 120, OFFSET)
	var sparse_changes: Array = sparse.get("bpm_changes", [])
	check(sparse_changes.size() == 2 and absf(sparse_changes[0].beat - 32) <= 0.25 and absf(sparse_changes[1].beat - 64) <= 0.25, "Local windows find changes across rests: " + str(sparse))
	var half_changes := [{"beat": 32.5, "bpm": 130.0}, {"beat": 64.5, "bpm": 120.0}]
	var audio := click_track([120, 130, 120])
	var half_offset := OFFSET - 0.25
	var aligned := detector.align_offset(audio, 120.0, half_offset + 0.05, half_changes, 0.5)
	check(absf(float(aligned.get("offset_seconds", INF)) - half_offset) < 0.005, "Alignment follows pattern-relative downbeats across tempo changes")
	var half_map := detector.analyze_changes(audio, 120.0, half_offset, [], 0.5)
	check(absf(half_map.bpm_changes[0].beat - 32.5) < 0.001, "Detected boundaries return to chart beat coordinates")
	# Alternating played intervals have the same two-beat average as a
	# constant tempo. A coarse fit must not erase the intermediate attacks.
	var played_tempos: Array = []
	var played_changes: Array = []
	for i in range(64):
		var tempo := 120.0 if i % 2 == 0 else 125.0
		played_tempos.append(tempo)
		if i > 0:
			played_changes.append({"beat": float(i) + 0.5, "bpm": tempo})
	var retained := detector.analyze_changes(click_track(played_tempos, 1), 120.0, half_offset, played_changes, 0.5)
	check(retained.get("kept_timing", false) and retained.bpm_changes == played_changes, "Reanalysis preserves the closer authored pulse map")
	var wrong_map := detector.analyze_changes(audio, 120.0, half_offset, [{"beat":32.5, "bpm":121.0}], 0.5)
	check(not wrong_map.get("kept_timing", false) and absf(float(wrong_map.bpm_changes[0].bpm) - 130.0) < 0.04, "A better half-beat grid still replaces an inaccurate map")
	var path := "user://tests/variable_bpm_%d.wav" % OS.get_process_id()
	var saved := path.get_basename() + ".json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	check(audio.save_to_wav(path) == OK, "Create tempo-changing audio")
	root.size = Vector2i(1100, 900)
	var maker := ChartMaker.new()
	maker.chart = {"phrases": [{"show_beat": 3.5, "response_beat": 7.5, "notes": [{"beat": 0}, {"beat": 1}, {"beat": 2}]}]}
	check(maker._pattern_pulse_phase() == 0.5, "Whole-beat notes follow the fractional pattern start")
	maker.chart.phrases[0].response_beat = 8.0
	check(maker._pattern_pulse_phase() == 0.0, "Mixed start phases keep the song grid")
	root.add_child(maker)
	maker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	maker._set_audio(path)
	maker.offset_spin.value = OFFSET
	var notes: Array = maker.chart.phrases.duplicate(true)
	maker.variable_bpm_check.button_pressed = true
	maker.bpm_find_button.pressed.emit()
	await wait_for_analysis(maker)
	var changes: Array = maker.chart.get("bpm_changes", [])
	print("Detected ", maker.chart.bpm, " BPM and changes ", changes)
	check(absf(maker.chart.bpm - 120) < 0.02 and changes.size() == 2, "Find initial BPM and two changes")
	if changes.size() == 2:
		check(changes[0].beat == 32 and absf(changes[0].bpm - 130) < 0.04, "Find 130 BPM at beat 32")
		check(changes[1].beat == 64 and absf(changes[1].bpm - 120) < 0.04, "Find the return at beat 64")
	check(maker.chart.phrases == notes and absf(maker.chart.offset_seconds - OFFSET) < 0.00001 and maker.dirty, "Applying preserves notes and offset")
	maker._save_to(saved)
	maker._load_chart(saved)
	check(maker.variable_bpm_check.button_pressed and TouchChart.same_bpm_changes(maker.chart.get("bpm_changes", []), changes), "The chart reloads with its tempo changes")
	maker.bpm_find_button.pressed.emit()
	maker.offset_spin.value = OFFSET + 0.02
	await wait_for_analysis(maker)
	check(TouchChart.same_bpm_changes(maker.chart.get("bpm_changes", []), changes) and is_equal_approx(maker.offset_spin.value, OFFSET + 0.02), "Editing the beat-zero anchor discards an in-flight tempo map")
	maker.offset_spin.value = OFFSET
	var downbeat := OFFSET + 32 * 0.5 + 16 * 60.0 / 130.0
	maker.selected = 5
	maker._listen()
	check(maker.playtest.session.hit(1, downbeat) == "PERFECT", "The linked player judges the real downbeat after a change")
	maker._stop_preview()
	maker.tempo_list_button.pressed.emit()
	var dialog = maker.get_child(-1)
	check(dialog.visible and dialog.rows.get_child_count() == changes.size() + 1, "The section list shows saved beat and BPM rows")
	if changes.size() == 2:
		dialog.rows.get_child(1).get_node("Beat").value = 64
		dialog._apply()
		check(dialog.visible and dialog.message.visible and TouchChart.same_bpm_changes(maker.chart.bpm_changes, changes), "A duplicate beat keeps the dialog open and the chart intact")
		dialog.rows.get_child(1).get_node("Beat").value = 32
		dialog.rows.get_child(1).get_node("BPM").value = 135
		dialog._apply()
		check(maker.chart.bpm_changes[0].bpm == 135, "A corrected section is applied")
	else:
		dialog.hide()
	var before_toggle: Array = maker.chart.get("bpm_changes", []).duplicate(true)
	maker.variable_bpm_check.button_pressed = false
	check(maker.chart.get("bpm_changes", []) == before_toggle, "Changing analysis mode alone does not erase timing")
	maker.bpm_find_button.pressed.emit()
	await wait_for_analysis(maker)
	check(not maker.chart.has("bpm_changes"), "Successful fixed-tempo analysis replaces variable timing")
	maker._select_phrase(0)
	maker.show_spin.value = 4.0
	maker.offset_spin.value = 57.999
	maker._set_tempos(120.0, [{"beat": 4, "bpm": 60}])
	check(maker.show_time_label.text.ends_with("0:59") and maker.song_time.ruler_time(5) == "1:00", "Ruler times cross a minute at the offset and section tempo")
	maker.offset_spin.value = 58.0
	check(maker.show_time_label.text.ends_with("1:00") and maker.song_time.ruler_time(5) == "1:01", "Editing the offset refreshes previously drawn timestamps")
	maker._select_phrase(0, true)
	check(maker.timeline.response_selected and maker.effects.position_label.text.ends_with("1:04"), "The response selection uses its own song position")
	maker._set_tempos(120.0, [{"beat": 4, "bpm": 120}])
	check(maker.song_time.ruler_time(5) == "1:00" and maker.effects.position_label.text.ends_with("1:02"), "Changing a section refreshes the ruler and stationary effects cursor")
	maker.offset_spin.value = -10.0
	check(maker.show_time_label.text.ends_with("0:00"), "Beats before audio starts show the beginning of the track")
	maker.queue_free()
	await process_frame
	for file in [path, saved]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	print("Variable BPM: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
