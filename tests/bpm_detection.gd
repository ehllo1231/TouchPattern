extends SceneTree

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures.append(description)
		push_error("FAIL: " + description)


func clicks(bpm: float, seconds: float = 65.0, stereo: bool = false, subdivisions: bool = false, offset: float = 0.371) -> AudioStreamWAV:
	var rate := 8000
	var channels := 2 if stereo else 1
	var data := PackedByteArray()
	data.resize(int(ceil(seconds * rate)) * channels * 2)
	var step := 0.5 if subdivisions else 1.0
	var beat := maxf(0.0, ceilf(-offset * bpm / 60.0 / step) * step)
	while offset + beat * 60.0 / bpm + 0.05 < seconds:
		var start := int(round((offset + beat * 60.0 / bpm) * rate))
		var amplitude := 20000.0 if is_equal_approx(beat, roundf(beat)) else 5000.0
		for index in range(180):
			var value := int(amplitude * exp(-float(index) / 30.0) * sin(index * 1.3))
			data.encode_s16((start + index) * channels * 2, value)
			if stereo:
				data.encode_s16((start + index) * channels * 2 + 2, -value)
		beat += step
	var audio := AudioStreamWAV.new()
	audio.mix_rate = rate
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	audio.stereo = stereo
	audio.data = data
	return audio


func wait_for_analysis(maker: ChartMaker) -> void:
	var deadline := Time.get_ticks_msec() + 60000
	while maker._beat_analysis_thread != null and Time.get_ticks_msec() < deadline:
		await process_frame
	check(maker._beat_analysis_thread == null, "Background analysis finishes within 60 seconds")


func click(control: Control) -> void:
	await process_frame
	var position := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.global_position = position
		event.pressed = pressed
		root.push_input(event, true)
	await process_frame


func _run() -> void:
	for bpm in [87.654, 116.123, 143.789, 30.0, 300.0]:
		var started := Time.get_ticks_msec()
		# Supply a rough range for extreme tempos to resolve musical half/double-time.
		var hint: float = bpm if bpm == 30.0 or bpm == 300.0 else 120.0
		var result := BpmDetector.new().analyze(clicks(bpm, 65.0, true, true), hint)
		print("Synthetic %.3f BPM -> %s (%d ms)" % [bpm, str(result), Time.get_ticks_msec() - started])
		check(str(result.error).is_empty(), "Stereo click track %.3f BPM is detected" % bpm)
		if result.has("bpm"):
			check(absf(float(result.bpm) - bpm) <= 0.006, "Fractional tempo %.3f stays within 0.006 BPM with subdivisions and opposite-phase stereo" % bpm)
	var silence := clicks(112.0, 10.0)
	var silent_data := silence.data
	silent_data.fill(0)
	silence.data = silent_data
	check(not str(BpmDetector.new().analyze(silence).error).is_empty(), "Silence produces an error instead of an invented BPM")
	var quiet := clicks(116.123)
	var quiet_data := quiet.data
	for index in range(0, quiet_data.size(), 2):
		quiet_data.encode_s16(index, int(quiet_data.decode_s16(index) * 0.003))
	quiet.data = quiet_data
	var quiet_result := BpmDetector.new().analyze(quiet)
	check(str(quiet_result.error).is_empty() and absf(float(quiet_result.get("bpm", 0.0)) - 116.123) <= 0.006, "Quiet audio is normalized before estimating tempo")
	check(not str(BpmDetector.new().analyze(clicks(120.0, 2.0)).error).is_empty(), "Too-short audio is rejected")
	check(not str(BpmDetector.new().analyze(null).error).is_empty(), "Missing audio is rejected")
	var cancelled := BpmDetector.new()
	cancelled.cancel()
	check(cancelled.analyze(clicks(120.0)).error == "cancelled", "Cancellation stops offline decoding")
	var shifted := clicks(116.123, 12.0, true, true)
	for hint in [0.324, 0.428, 0.371 + 4.0 * 60.0 / 116.123 - 0.047]:
		var result := BpmDetector.new().align_offset(shifted, 116.123, hint)
		var expected: float = 0.371 + roundf((hint - 0.371) * 116.123 / 60.0) * 60.0 / 116.123
		check(str(result.error).is_empty() and absf(float(result.get("offset_seconds", INF)) - expected) <= 0.005, "Alignment recovers the intended beat within 5 ms from %.3fs: %s" % [hint, str(result)])
	var negative := BpmDetector.new().align_offset(clicks(120.0, 12.0, false, false, -0.100), 120.0, -0.047)
	check(str(negative.error).is_empty() and absf(float(negative.get("offset_seconds", INF)) + 0.100) <= 0.005, "Alignment preserves a negative beat-zero offset: " + str(negative))
	# The percussion enters after 52 silent beats. Keep the chart's beat
	# numbering while recovering the same phase from the later attacks.
	var late := clicks(120.0, 38.0, false, false, 26.371)
	var late_alignment := BpmDetector.new().align_offset(late, 120.0, 0.408)
	check(absf(late_alignment.get("offset_seconds", INF) - 0.371) < 0.001, "Late percussion recovers a 37 ms shift to within 1 ms")
	check(not str(BpmDetector.new().align_offset(silence, 116.123, 0.324).error).is_empty(), "Alignment declines silent audio")
	var distant := BpmDetector.new().align_offset(clicks(120.0, 12.0), 120.0, 0.235)
	check(not str(distant.error).is_empty() and absf(distant.get("suggested_offset", INF) - 0.371) <= 0.005, "A distant pulse is offered for confirmation")
	var inconsistent := BpmDetector.new().align_offset(shifted, 127.0, 0.324)
	check(not inconsistent.has("suggested_offset"), "An inconsistent tempo cannot suggest a larger move")
	check(not str(inconsistent.error).is_empty(), "Alignment declines an inconsistent beat grid")
	var competing: Array[Vector2] = []
	for beat in range(12):
		competing.append(Vector2(beat * 0.5 + 0.320, 1.0))
		competing.append(Vector2(beat * 0.5 + 0.400, 1.0))
	check(is_nan(BpmDetector.new()._offset_shift(competing, 0.5, 0.360)), "Two equally strong nearby grids are ambiguous")
	# A user chart's starting BPM is not a reference tempo for its whole recording.
	var reference_tracks := {
		"res://assets/audio/first_echo.wav": 112.0,
		"res://Songs/Electric Dreams/Electric Dreams.mp3": 117.97,
		# 398 independently measured attacks span 483 eighths at 250 ms
		# per eighth. The opening interval alone would suggest 122 BPM.
		"res://Songs/Keep Me Jumping/Keep Me Jumping.mp3": 120.0,
		"res://Songs/夜明けごっこ/夜明けごっこ.mp3": 142.021,
	}
	for audio_path: String in reference_tracks:
		var started := Time.get_ticks_msec()
		var result := BpmDetector.new().analyze(TouchChart.load_audio(audio_path))
		print("Reference %s -> %s (%d ms)" % [audio_path.get_file(), str(result), Time.get_ticks_msec() - started])
		check(str(result.error).is_empty(), "Reference WAV/MP3 music can be analyzed: " + audio_path)
		if result.has("bpm"):
			check(absf(float(result.bpm) - float(reference_tracks[audio_path])) < 1.0, "Whole-song tempo agrees with the reference within 1 BPM: " + audio_path)
	root.content_scale_size = Vector2i(480, 900)
	root.size = Vector2i(1100, 900)
	var maker := ChartMaker.new()
	maker.theme = AppStyle.make_theme()
	root.add_child(maker)
	maker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	var path := "user://tests/bpm_detection_%d.wav" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	check(clicks(116.123).save_to_wav(path) == OK, "Test audio is saved for the actual file loader")
	maker._set_audio(path)
	maker.bpm_spin.value = 99.0
	maker.dirty = false
	var original_offset: float = maker.chart.offset_seconds
	var original_notes: Array = maker.chart.phrases.duplicate(true)
	await click(maker.bpm_find_button)
	check(maker._beat_analysis_thread != null and maker.bpm_find_button.disabled, "Clicking the button starts background analysis and prevents duplicate jobs")
	var title := "Edited during analysis"
	maker.title_edit.text = title
	maker.title_edit.text_changed.emit(title)
	await wait_for_analysis(maker)
	check(absf(maker.bpm_spin.value - 116.123) <= 0.006 and is_equal_approx(float(maker.chart.bpm), maker.bpm_spin.value), "The button applies the detected fractional BPM to the field and chart")
	check(maker.bpm_spin.get_line_edit().text.get_slice(".", 1).length() == 3, "Detected BPM displays three decimal places")
	check(maker.dirty and maker.chart.title == title, "Analysis keeps the UI usable and marks the BPM change as unsaved")
	check(maker.chart.offset_seconds == original_offset and maker.chart.phrases == original_notes, "Only BPM changes; offset and authored notes are preserved")
	var saved := "user://tests/bpm_detection_%d.json" % OS.get_process_id()
	var measured_bpm := maker.bpm_spin.value
	maker.offset_spin.get_line_edit().grab_focus()
	await process_frame
	maker.offset_spin.get_line_edit().text = "0.425"
	maker.dirty = false
	await click(maker.offset_align_button)
	check(maker._beat_analysis_thread != null and maker.bpm_find_button.disabled and maker.offset_align_button.disabled, "The offset button starts analysis and locks both actions until it finishes")
	await wait_for_analysis(maker)
	var aligned_offset := float(maker.chart.offset_seconds)
	check(absf(aligned_offset - 0.371) <= 0.005 and is_equal_approx(aligned_offset, maker.offset_spin.value), "Alignment applies the detected offset to the field and chart")
	check("0.425" in maker.status_label.text and "ms" in maker.status_label.text, "Alignment starts from the current typed offset and reports the change")
	check(maker.dirty and maker.chart.bpm == measured_bpm and maker.chart.phrases == original_notes, "Alignment marks the offset as unsaved and preserves BPM and notes")
	maker.offset_spin.get_line_edit().release_focus()
	maker._listen()
	var actual_beat_time := 0.371 + 8.0 * 60.0 / 116.123
	check(maker.playtest.session != null and maker.playtest.session.hit(0, actual_beat_time) == "PERFECT", "The linked playtest judges the corrected audio beat as PERFECT")
	maker._stop_preview()
	maker._save_to(saved)
	var saved_chart: Dictionary = TouchChart.read(saved).chart
	check(is_equal_approx(float(saved_chart.bpm), measured_bpm), "Detected decimal BPM survives saving and reloading")
	check(is_equal_approx(float(saved_chart.offset_seconds), aligned_offset), "Aligned offset survives saving and reloading")
	maker.offset_spin.value = 0.2
	maker.offset_align_button.pressed.emit()
	await wait_for_analysis(maker)
	var prompt := maker.find_children("*", "ConfirmationDialog", false, false).filter(func(dialog: Window) -> bool: return dialog.visible)
	check(prompt.size() == 1 and is_equal_approx(float(maker.chart.offset_seconds), 0.2), "A wider alignment waits for confirmation")
	if prompt.size() == 1:
		prompt[0].confirmed.emit()
		prompt[0].hide()
		check(absf(float(maker.chart.offset_seconds) - 0.371) <= 0.005, "Confirming applies the wider offset")
	maker.offset_align_button.pressed.emit()
	maker.offset_spin.value = 0.310
	await wait_for_analysis(maker)
	check(is_equal_approx(float(maker.chart.offset_seconds), 0.310), "A manual offset edit supersedes an in-flight alignment")
	maker.offset_align_button.pressed.emit()
	maker.bpm_spin.value = 120.0
	await wait_for_analysis(maker)
	check(is_equal_approx(float(maker.chart.offset_seconds), 0.310), "Editing BPM supersedes an in-flight alignment")
	maker._find_bpm()
	maker.bpm_spin.value = 101.234
	await wait_for_analysis(maker)
	check(is_equal_approx(float(maker.chart.bpm), 101.234), "A manual BPM edit supersedes an in-flight result")
	maker._find_bpm()
	maker._load_chart(TouchChart.SAMPLE)
	await wait_for_analysis(maker)
	check(is_equal_approx(float(maker.chart.bpm), 112.0), "Loading another chart discards the old audio analysis")
	maker._find_bpm()
	maker._set_audio(path)
	await wait_for_analysis(maker)
	check(is_equal_approx(float(maker.chart.bpm), 112.0), "Replacing audio discards the previous analysis")
	maker.chart.audio = "user://tests/missing_bpm_audio.mp3"
	maker._find_bpm()
	check(maker._beat_analysis_thread == null and is_equal_approx(float(maker.chart.bpm), 112.0), "Missing audio leaves the existing BPM intact")
	check(silence.save_to_wav(path) == OK, "A silent audio fixture can be loaded by the maker")
	maker._set_audio(path)
	maker._find_bpm()
	await wait_for_analysis(maker)
	check(is_equal_approx(float(maker.chart.bpm), 112.0) and not maker.bpm_find_button.disabled, "Analysis failure keeps the previous BPM and restores the button")
	maker.offset_spin.value = 0.321
	maker.dirty = false
	maker.offset_align_button.pressed.emit()
	await wait_for_analysis(maker)
	check(is_equal_approx(float(maker.chart.offset_seconds), 0.321) and not maker.dirty and not maker.offset_align_button.disabled, "An uncertain alignment leaves the offset intact and restores the button")
	maker._set_audio(path)
	maker._find_bpm()
	maker.queue_free()
	await process_frame
	check(not is_instance_valid(maker), "Closing the maker cancels and joins the worker")
	for file in [path, saved]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	print("BPM detection: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
