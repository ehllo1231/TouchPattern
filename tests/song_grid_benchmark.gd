extends SceneTree

# The original 16-second excerpts start at 12%, 48% and 82% of each MP3.
# The additional set starts at 25%, 60% and 72%. Both use frozen 2 ms RMS
# measurements of prominent recurring bass attacks in the 35–155 Hz band.
# Offbeat attacks count in the tail. Nearest-beat error misses whole-beat slips.
const P90_LIMIT_MS := 5.0
const ADDITIONAL_P90_LIMIT_MS := 1.0
const ADDITIONAL_LANDMARKS := "res://tests/fixtures/song_drum_additional_landmarks.json"
const LANDMARKS := "res://tests/fixtures/song_drum_landmarks.json"

func _initialize() -> void:
	run.call_deferred()


func distances(timing: Dictionary, excerpts: Array) -> PackedFloat64Array:
	var errors := PackedFloat64Array()
	var seen := {} # Excerpts can overlap in short songs.
	for excerpt in excerpts:
		for time: float in excerpt:
			if seen.has(time):
				continue
			seen[time] = true
			var beat := roundf(TouchChart.seconds_to_beat(timing, time))
			errors.append(absf(TouchChart.beat_to_seconds(timing, beat) - time) * 1000.0)
	errors.sort()
	return errors


# Render a seeked editor preview near one landmark in each excerpt. Subtract
# the decoded music from the combined samples to locate the audible clap.
func preview_error(maker: ChartMaker, landmark: float) -> float:
	var beat := roundi(TouchChart.seconds_to_beat(maker.chart, landmark))
	maker.chart.phrases = [{"show_beat": beat, "response_beat": beat + 2, "length_beats": 2, "notes": [{"beat": 0, "cell": 0}]}]
	maker._refresh()
	maker._listen()
	var stream := maker.clock.player.stream as AudioStreamSynchronized
	if stream == null:
		return INF
	var start := TouchChart.beat_to_seconds(maker.chart, beat - 1)
	var expected := TouchChart.beat_to_seconds(maker.chart, beat) - start
	var rate := AudioServer.get_mix_rate()
	var mixed := stream.instantiate_playback()
	var plain := stream.get_sync_stream(0).instantiate_playback()
	mixed.start(start)
	plain.start(start)
	var count := ceili(rate * (expected + 0.1))
	var frames := mixed.mix_audio(1.0, count)
	var music := plain.mix_audio(1.0, count)
	var error := INF
	for i in mini(frames.size(), music.size()):
		if absf(frames[i].x - music[i].x) > 0.001:
			error = absf(i / rate - expected) * 1000.0
			break
	mixed.stop()
	plain.stop()
	maker._stop_preview()
	return error


# Separately measured before this detector was written: recurring drum
# waveforms cross-correlated in the original recording. Anchor numbering
# once, then score the same pulse identities all the way into the outro.
func indexed_errors(timing: Dictionary) -> PackedFloat64Array:
	var pulses: Array = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/sunset_drum_pulses.json"))
	var first := roundi(TouchChart.seconds_to_beat(timing, pulses[0][1]))
	var errors := PackedFloat64Array()
	for pulse: Array in pulses:
		errors.append(absf(TouchChart.beat_to_seconds(timing, first + int(pulse[0])) - float(pulse[1])) * 1000.0)
	errors.sort()
	return errors


func check_quarters(timing: Dictionary, numbered: bool, excerpt_p90: float) -> bool:
	if not numbered:
		return excerpt_p90 <= ADDITIONAL_P90_LIMIT_MS
	# Some bass rises here are separate from the numbered drum (104.404 s
	# vs 104.340438 s). Report both measurements and score all numbered hits.
	var indexed := indexed_errors(timing)
	var p99 := indexed[ceili(indexed.size() * 0.99) - 1]
	print("  %d numbered drum hits: P99 %.3f, max %.2f ms" % [indexed.size(), p99, indexed[-1]])
	return p99 < 1.0


func run() -> void:
	var maker := ChartMaker.new()
	root.add_child(maker)
	maker.note_sounds.set_enabled(true, false)
	maker.note_sounds.set_volume_percent(100.0, false)
	var references: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LANDMARKS))
	var additional: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ADDITIONAL_LANDMARKS))
	var failed := false
	for song: String in references:
		var path := "res://Songs/%s/%s.mp3" % [song, song]
		if not FileAccess.file_exists(path):
			if song == "The Descent Loop":
				print("Archived benchmark audio not installed: ", path)
				continue
			printerr("Missing benchmark audio: ", path)
			failed = true
			continue
		maker._new_chart()
		maker._set_audio(path)
		var fixed := BpmDetector.new().analyze(TouchChart.load_audio(path), maker.bpm_spin.value)
		if not fixed.has("bpm"):
			failed = true
			continue
		fixed.offset_seconds = 0.0
		maker.bpm_find_button.pressed.emit()
		while maker._beat_analysis_thread != null:
			await process_frame
		var old := distances(fixed, references[song])
		var now := distances(maker.chart, references[song])
		var upper := now.size() >> 1
		var lower := (now.size() - 1) >> 1
		var old_median := (old[lower] + old[upper]) * 0.5
		var new_median := (now[lower] + now[upper]) * 0.5
		var tail := ceili(0.9 * now.size()) - 1
		print("%s (%d landmarks) median %.1f -> %.1f ms, P90 %.1f -> %.1f ms" % [song, now.size(), old_median, new_median, old[tail], now[tail]])
		var extra := distances(maker.chart, additional[song])
		var extra_tail := ceili(extra.size() * 0.9) - 1
		var extra_p90 := extra[extra_tail]
		print("  Additional excerpts (%d landmarks) P90 %.2f ms" % [extra.size(), extra_p90])
		var numbered := song == "해가 지는 게 아쉬웠는데"
		if not check_quarters(maker.chart, numbered, extra_p90):
			failed = true
		var initial := float(maker.chart.offset_seconds)
		maker.offset_align_button.pressed.emit()
		while maker._beat_analysis_thread != null:
			await process_frame
		var aligned := distances(maker.chart, references[song])
		var aligned_extra := distances(maker.chart, additional[song])
		print("  BPM + fine alignment: offset %.3f -> %.3f s, P90 %.2f / %.2f ms (%s)" % [initial, maker.chart.offset_seconds, aligned[tail], aligned_extra[extra_tail], maker.status_label.text])
		if not check_quarters(maker.chart, numbered, aligned_extra[extra_tail]) or aligned[tail] > P90_LIMIT_MS:
			failed = true
		# A failed/no-op fine adjustment could otherwise pass on an already
		# accurate grid. Perturb the offset alone and recover the same map.
		var aligned_offset := float(maker.chart.offset_seconds)
		maker.offset_spin.value = aligned_offset + 0.037
		maker.offset_align_button.pressed.emit()
		while maker._beat_analysis_thread != null:
			await process_frame
		var recovered := distances(maker.chart, additional[song])
		print("  Recovery from +37 ms: residual %.2f ms, P90 %.3f ms" % [(maker.chart.offset_seconds - aligned_offset) * 1000.0, recovered[extra_tail]])
		if not check_quarters(maker.chart, numbered, recovered[extra_tail]) or absf(maker.chart.offset_seconds - aligned_offset) > 0.0005:
			failed = true
		var worst_preview := 0.0
		for excerpt: Array in references[song]:
			worst_preview = maxf(worst_preview, preview_error(maker, excerpt[excerpt.size() >> 1]))
		print("  Preview clap vs chart at three seeks, max %.3f ms" % worst_preview)
		if worst_preview >= 1.0 or now[tail] > P90_LIMIT_MS or not TouchChart.validate(maker.chart, false).is_empty():
			failed = true
	maker.queue_free()
	await process_frame
	# The audio thread releases the last stopped preview on subsequent mixes.
	await create_timer(0.5).timeout
	quit(1 if failed else 0)
