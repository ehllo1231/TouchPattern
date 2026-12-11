extends SceneTree

# The reference is frozen from the 44.1 kHz dry render before changing the
# detector: 362 strong 4.2–12 kHz rises and 39 numbered outro attack edges.
# Values are output-clock microseconds, including MP3 resampling.
const SONG := "res://Songs/MAL-F/MAL-F.mp3"
const REFERENCE := "res://tests/fixtures/malf_quarter_attacks_us.json"

func _initialize() -> void:
	run.call_deferred()


func quarter_patterns() -> Array:
	var phrases := []
	for start in range(0, 460, 8):
		var length := mini(4, (460 - start) >> 1)
		var notes := []
		for i in length:
			notes.append({"beat": i, "cell": 0})
		phrases.append({"show_beat": start, "response_beat": start + length, "length_beats": length, "notes": notes})
	return phrases


func check_preview(maker: ChartMaker, label: String) -> bool:
	maker.chart.phrases = quarter_patterns()
	maker._refresh()
	maker._listen(true)
	var stream := maker.clock.player.stream as AudioStreamSynchronized
	if stream == null:
		return false
	var mix := stream.instantiate_playback()
	var dry := stream.get_sync_stream(0).instantiate_playback()
	mix.start()
	dry.start()
	var times := PackedFloat64Array()
	var last := -44100
	var frames := ceili(stream.get_sync_stream(0).get_length() * 44100)
	for start in range(0, frames, 8192):
		var count := mini(8192, frames - start)
		var a := mix.mix_audio(1.0, count)
		var b := dry.mix_audio(1.0, count)
		for i in mini(a.size(), b.size()):
			if start + i - last > 8820 and absf(a[i].x - b[i].x) > 0.001:
				last = start + i
				times.append(last / 44100.0)
	mix.stop()
	dry.stop()
	maker._stop_preview()
	if times.size() != 460:
		printerr(label, ": expected 460 claps, got ", times.size())
		return false
	var refs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(REFERENCE))
	var passed := true
	for section: String in refs:
		var errors := PackedFloat64Array()
		var within := 0
		for hit: Array in refs[section]:
			var error := absf(times[int(hit[0])] - float(hit[1]) * 0.000001) * 1000.0
			errors.append(error)
			if error <= 1.0:
				within += 1
		errors.sort()
		var p90 := errors[ceili(0.9 * errors.size()) - 1]
		print("%s %s: %d/%d within 1 ms, P90 %.3f ms, max %.3f ms" % [label, section, within, errors.size(), p90, errors[-1]])
		passed = passed and p90 <= 1.0
	return passed


func find_bpm(maker: ChartMaker) -> void:
	maker.bpm_find_button.pressed.emit()
	while maker._beat_analysis_thread != null:
		await process_frame


# Reopen the analyzer on the map it just produced, then move the same
# numbered pulse to half-beat chart coordinates without moving the music.
func recheck_map(maker: ChartMaker) -> bool:
	var bpm := float(maker.chart.bpm)
	var original_offset := float(maker.chart.offset_seconds)
	var original_changes: Array = maker.chart.bpm_changes.duplicate(true)
	var original_phrases: Array = maker.chart.phrases.duplicate(true)
	for phase: float in [0.0, 0.5]:
		var changes: Array = original_changes.duplicate(true)
		var phrases: Array = original_phrases.duplicate(true)
		for change in changes:
			change.beat += phase
		for phrase in phrases:
			phrase.show_beat += phase
			phrase.response_beat += phase
		maker.chart.phrases = phrases
		maker._set_tempos(bpm, changes)
		maker.offset_spin.value = original_offset - phase * 60.0 / bpm
		var offset := float(maker.chart.offset_seconds)
		await find_bpm(maker)
		if maker.chart.bpm != bpm or maker.chart.offset_seconds != offset or maker.chart.phrases != phrases or not TouchChart.same_bpm_changes(maker.chart.bpm_changes, changes):
			printerr("Repeated analysis changed the calibrated map at phase ", phase)
			return false
		if not "유지" in maker.status_label.text:
			printerr("Repeated analysis did not confirm the existing grid: ", maker.status_label.text)
			return false
	# Delete the sections and verify the button really repairs the shifted
	# map, including the slowing outro, at the same authored beat numbers.
	var blank_offset := float(maker.chart.offset_seconds)
	var shifted_phrases: Array = maker.chart.phrases.duplicate(true)
	maker._set_tempos(bpm, [])
	await find_bpm(maker)
	var original := {"bpm": bpm, "offset_seconds": original_offset, "bpm_changes": original_changes}
	var errors := PackedFloat64Array()
	for beat in 459:
		var expected := TouchChart.beat_to_seconds(original, beat)
		var fitted := TouchChart.beat_to_seconds(maker.chart, beat + 0.5)
		errors.append(absf(fitted - expected))
	errors.sort()
	var tail := errors[ceili(0.99 * errors.size()) - 1]
	print("Rebuilt half-beat map: ", maker.status_label.text, ", P99 ", tail * 1000.0, " ms")
	return maker.chart.offset_seconds == blank_offset and maker.chart.phrases == shifted_phrases and tail < 0.001


func run() -> void:
	if AudioServer.get_mix_rate() != 44100 or not FileAccess.file_exists(SONG):
		printerr("This recording benchmark needs MAL-F.mp3 and a 44100 Hz mixer.")
		quit(1)
		return
	var maker := ChartMaker.new()
	root.add_child(maker)
	maker.note_sounds.set_enabled(true, false)
	maker.note_sounds.set_volume_percent(100.0, false)
	maker._new_chart()
	maker.auto_mode_check.button_pressed = true
	maker._set_audio(SONG)
	maker.chart.phrases = quarter_patterns().slice(0, 3)
	var scratch := "user://malf_quarters_%d.json" % OS.get_process_id()
	maker._save_to(scratch)
	var loaded := maker._load_chart(scratch)
	var draft: Array = maker.chart.phrases.duplicate(true)
	maker.variable_bpm_check.button_pressed = false
	await find_bpm(maker)
	var fixed_ok: bool = absf(maker.chart.bpm - 155.0) < 0.1 and maker.chart.offset_seconds == 0.0 and not maker.chart.has("bpm_changes")
	print("Fixed mode: %.3f BPM" % float(maker.chart.bpm))
	loaded = maker._load_chart(scratch) and loaded
	DirAccess.remove_absolute(ProjectSettings.globalize_path(scratch))
	await find_bpm(maker)
	var intact: bool = loaded and maker.chart.phrases == draft
	var passed := check_preview(maker, "auto") and intact and fixed_ok
	var kept := await recheck_map(maker)
	passed = passed and kept
	var authored := SONG.get_basename() + ".json"
	if FileAccess.file_exists(authored):
		var saved_ok := maker._load_chart(authored) and check_preview(maker, "saved")
		passed = passed and saved_ok
	maker.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	quit(0 if passed else 1)
