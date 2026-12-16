extends SceneTree

# The indexed references describe independent measurements in the dry music.
# Bass and treble attack landmarks cover measurable quarters, including rests
# only in the separate all-clap scheduling comparison.
const PURE := "res://tests/fixtures/pure_pulse_quarters_us.json"
const MALF := "res://tests/fixtures/malf_quarter_attacks_us.json"
const SUNSET := "res://tests/fixtures/sunset_drum_pulses.json"
const BASS := "res://tests/fixtures/song_quarter_bass_us.json"

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		push_error(detail)


func p99(errors: PackedFloat64Array) -> float:
	if errors.is_empty():
		return INF
	errors.sort()
	return errors[ceili(0.99 * errors.size()) - 1]


func analyze(maker: ChartMaker, button: Button) -> void:
	button.pressed.emit()
	while maker._beat_analysis_thread != null:
		await process_frame


func fill_quarters(maker: ChartMaker, first: int, last: int) -> void:
	# Continue past EOF when needed so the last complete in-song clap is
	# scheduled even when it falls in the middle of a pattern.
	maker.chart.phrases = []
	for start in range(first, last + 1, 8):
		var notes := []
		for beat in 4:
			notes.append({"beat": beat, "cell": 0})
		maker.chart.phrases.append({"show_beat": start, "response_beat": start + 4, "length_beats": 4, "notes": notes})
	maker._refresh()


func render(maker: ChartMaker, duration: float) -> Dictionary:
	var first := maxi(0, ceili(TouchChart.seconds_to_beat(maker.chart, 0.0)))
	var last := ceili(TouchChart.seconds_to_beat(maker.chart, duration)) - 1
	fill_quarters(maker, first, last)
	maker._listen(true)
	var stream := maker.clock.player.stream as AudioStreamSynchronized
	var times := PackedFloat64Array()
	if stream != null:
		var mix := stream.instantiate_playback()
		var dry := stream.get_sync_stream(0).instantiate_playback()
		var rate := AudioServer.get_mix_rate()
		var frames := ceili(duration * rate)
		var clap_frames := ceili(maker.note_sounds.config.sound.get_length() * rate)
		mix.start()
		dry.start()
		var ignore_before := 0
		for start in range(0, frames, 8192):
			var count := mini(8192, frames - start)
			var mixed := mix.mix_audio(1.0, count)
			var music := dry.mix_audio(1.0, count)
			for i in range(maxi(0, ignore_before - start), mini(mixed.size(), music.size())):
				if start + i >= ignore_before and absf(mixed[i].x - music[i].x) > 0.001:
					times.append((start + i) / rate)
					ignore_before = start + i + clap_frames
		mix.stop()
		dry.stop()
	maker._stop_preview()
	check(times.size() == last - first + 1, "Expected %d claps, rendered %d" % [last - first + 1, times.size()])
	return {"times": times, "first": first, "last": last}


func score_indexed(label: String, output: Dictionary, hits: Array) -> float:
	var errors := PackedFloat64Array()
	for hit: Array in hits:
		var i := int(hit[0]) - int(output.first)
		if i >= 0 and i < output.times.size():
			errors.append(absf(output.times[i] * 1000.0 - float(hit[1]) / 1000.0))
	check(errors.size() == hits.size(), "%s: covered %d/%d numbered attacks" % [label, errors.size(), hits.size()])
	var error := p99(errors)
	print("%s: %d numbered attacks, rendered clap P99 %.3f ms" % [label, errors.size(), error])
	return error


func indexed_attacks(song: String, chart: Dictionary, to_source: float) -> Array:
	var hits := []
	match song:
		"Frenzied Rite":
			return JSON.parse_string(FileAccess.get_file_as_string(PURE))
		"MAL-F":
			var refs: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MALF))
			return refs.body + refs.outro
		"First Echo":
			# tools/generate_sample.py schedules 68 drum beats at 112 BPM.
			for beat in 68:
				var frame := roundi(44100.0 * beat * 60.0 / 112.0)
				hits.append([beat, roundi(frame * 1000000.0 / 44100.0)])
		_:
			var measured: Array
			if song == "해가 지는 게 아쉬웠는데":
				var pulses: Array = JSON.parse_string(FileAccess.get_file_as_string(SUNSET))
				for pulse: Array in pulses:
					measured.append([int(pulse[0]), roundi(pulse[1] * 1000000.0)])
			else:
				var bass: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BASS))
				measured = bass.get(song, [])
			if not measured.is_empty():
				# Fix the number only once at the first independently measured
				# pulse. A later whole-beat slip is counted as an error.
				var first: Array = measured[0]
				var anchor := roundi(TouchChart.seconds_to_beat(chart, float(first[1]) * 0.000001)) - int(first[0])
				for hit: Array in measured:
					hits.append([anchor + int(hit[0]), roundi(hit[1] / to_source)])
	return hits


# Keep the benchmark oracle reproducible without decoder or MP3 seek offsets.
func dump_dry_audio(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var song := TouchChart.load_audio("res://Songs/Frenzied Rite/Frenzied Rite.mp3")
	var dry := song.instantiate_playback()
	var frames := roundi(song.get_length() * AudioServer.get_mix_rate())
	dry.start()
	for start in range(0, frames, 8192):
		var block := dry.mix_audio(1.0, mini(8192, frames - start))
		file.store_buffer(block.to_byte_array())
	dry.stop()
	return file.get_error() == OK


func run() -> void:
	if AudioServer.get_mix_rate() != 44100:
		push_error("The frozen dry recording annotations use a 44100 Hz output clock.")
		quit(1)
		return
	var filter := OS.get_cmdline_user_args()
	if filter.size() == 2 and filter[0] == "--dump-dry":
		quit(0 if dump_dry_audio(filter[1]) else 1)
		return
	var maker := ChartMaker.new()
	root.add_child(maker)
	maker.note_sounds.set_enabled(true, false)
	maker.note_sounds.set_volume_percent(100.0, false)
	maker.auto_mode_check.button_pressed = true
	var bass: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(BASS))
	var songs := PackedStringArray(bass.keys())
	songs.append_array(["First Echo", "MAL-F", "Frenzied Rite", "해가 지는 게 아쉬웠는데"])
	for requested in filter:
		check(songs.has(requested), "Unknown benchmark song: " + requested)
	for song in songs:
		if not filter.is_empty() and not filter.has(song):
			continue
		var path := "res://Songs/%s/%s.mp3" % [song, song]
		if song == "First Echo":
			path = "res://assets/audio/first_echo.wav"
		if song == "The Descent Loop" and filter.is_empty() and not FileAccess.file_exists(path):
			print("Archived benchmark audio not installed: ", path)
			continue
		var music := TouchChart.load_audio(path)
		if music == null:
			check(false, "Missing music: " + path)
			continue
		maker._new_chart()
		maker._set_audio(path)
		# Reproduce the saved Frenzied Rite draft's single quarter-note test.
		maker.chart.phrases[0].notes = [{"beat": 0.0, "cell": 0}]
		await analyze(maker, maker.bpm_find_button)
		print(song, " auto: ", maker.status_label.text)
		for stage: String in ["auto", "fine"]:
			if stage == "fine":
				# Offset-only recovery must work on a non-empty draft. A failed
				# or skipped fine adjustment will leave the claps 37 ms late.
				maker.offset_spin.value = float(maker.chart.offset_seconds) + 0.037
				await analyze(maker, maker.offset_align_button)
				print(song, " fine: ", maker.status_label.text)
			var output := render(maker, music.get_length())
			# Chart seconds refer to positions in the source. The two stems
			# share the source-rate resampler, so compare on that clock.
			var to_source := NoteSounds.source_seconds_per_mix_second(music, AudioServer.get_mix_rate())
			var grid_errors := PackedFloat64Array()
			for i in output.times.size():
				var expected := TouchChart.beat_to_seconds(maker.chart, output.first + i)
				grid_errors.append(absf(output.times[i] * to_source - expected) * 1000.0)
			var label := "%s %s" % [song, stage]
			var schedule_error := p99(grid_errors)
			print("%s: claps %d/%d, source-clock schedule P99 %.3f ms" % [label, output.times.size(), output.last - output.first + 1, schedule_error])
			check(schedule_error < 1.0, label + " quarter-note scheduling P99 exceeds 1 ms")
			var hits := indexed_attacks(song, maker.chart, to_source)
			if not hits.is_empty():
				var recording_error := score_indexed(label, output, hits)
				check(recording_error < 1.0, label + " measured P99 exceeds 1 ms")
	maker.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	quit(1 if failures else 0)
