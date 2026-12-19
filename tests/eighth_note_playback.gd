extends SceneTree

# godot --headless --path . --script tests/eighth_note_playback.gd -- [--prefill] [--report new.json] [--charts new_dir] [song folders ...]
# Use --dump-dry new_dir instead to prepare audio for tools/measure_eighths.py.
# Every clap is checked against the chart. Only independently measured attacks
# in the dry music can be checked against the recording, including offbeats.
const REFERENCES := "res://tests/fixtures/song_eighths_us.json"
const LIMIT_US := 1000.0
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, detail: String) -> void:
	if not ok:
		failures += 1
		push_error(detail)


func songs_on_disk() -> Dictionary:
	# Include uncharted songs, and do not assume the audio has the folder's name.
	var songs := {"First Echo": "res://assets/audio/first_echo.wav"}
	for folder in DirAccess.get_directories_at(SongLibrary.ROOT):
		var dir := SongLibrary.ROOT.path_join(folder)
		for file in DirAccess.get_files_at(dir):
			if file.get_extension().to_lower() in ["wav", "ogg", "mp3"]:
				check(not songs.has(folder), "Ambiguous audio in " + folder)
				songs[folder] = dir.path_join(file)
	return songs


func dump_dry(song: String, music: AudioStream, out_dir: String) -> Dictionary:
	var rate := AudioServer.get_mix_rate()
	var scale := NoteSounds.source_seconds_per_mix_second(music, rate)
	var frames := ceili(music.get_length() * rate / scale)
	var file := FileAccess.open(out_dir.path_join(song + ".f32"), FileAccess.WRITE)
	if file == null:
		check(false, "Cannot create dry recording: " + song)
		return {}
	var playback := music.instantiate_playback()
	playback.start()
	for start in range(0, frames, 8192):
		var block := playback.mix_audio(1.0, mini(8192, frames - start))
		if not file.store_buffer(block.to_byte_array()):
			check(false, "Cannot write dry recording: " + song)
			break
	playback.stop()
	return {"duration": music.get_length(), "ratio": scale, "rate": rate}


func analyze(maker: ChartMaker, button: Button) -> void:
	button.pressed.emit()
	check(maker._beat_analysis_thread != null, "Analysis did not start: " + maker.status_label.text)
	while maker._beat_analysis_thread != null:
		await process_frame
	check(maker.status_label.get_theme_color("font_color") != AppStyle.RED, maker.status_label.text)


func fill_eighths(maker: ChartMaker, first: int, last: int) -> void:
	maker.chart.phrases = []
	for index in range(first, last + 1, 16):
		# Demo notes are always mirrored in the response. With an odd
		# in-song count, the final answer falls at or beyond music EOF.
		var pairs := ceili(mini(last - index + 1, 16) * 0.5)
		var notes := []
		for i in pairs:
			notes.append({"beat": i * 0.5, "cell": 0})
		maker.chart.phrases.append({"show_beat": index * 0.5, "response_beat": (index + pairs) * 0.5, "length_beats": pairs * 0.5, "notes": notes})
	# At high BPM the last interval can be shorter than the clap. Leave
	# room for its decay so the maker keeps it in the synchronized stream.
	var end := TouchChart.end_beat(maker.chart)
	if TouchChart.beat_to_seconds(maker.chart, end) - TouchChart.beat_to_seconds(maker.chart, last * 0.5) < maker.note_sounds.config.sound.get_length():
		maker.chart.phrases.append({"show_beat": end, "response_beat": end + 1, "length_beats": 1, "notes": [], "rest": true})
	maker._refresh()


# At full preview gain the tail falls below 0.2 by 70 ms. Re-arm before
# short sixteenths, then locate the onset with a two-ms matched filter.
# This works through a preceding clap tail and never consults the grid.
func locate_attack(pcm: PackedFloat32Array, trigger: int, template: PackedVector2Array) -> int:
	var best := -INF
	var onset := trigger
	var lookback := template.size() >> 1
	for start in range(maxi(0, trigger - lookback), trigger + 1):
		var score := 0.0
		for j in template.size():
			score += pcm[start + j] * template[j].x
		if score > best:
			best = score
			onset = start
	return onset


func render(maker: ChartMaker, music: AudioStream) -> PackedFloat64Array:
	maker._listen(true)
	var stream := maker.clock.player.stream as AudioStreamSynchronized
	var times := PackedFloat64Array()
	if stream == null:
		maker._stop_preview()
		return times
	var rate := AudioServer.get_mix_rate()
	var scale := NoteSounds.source_seconds_per_mix_second(music, rate)
	var clap := maker.note_sounds.config.sound.instantiate_playback()
	clap.start()
	var template := clap.mix_audio(1.0, roundi(rate * 0.002))
	clap.stop()
	var audible := 0
	while audible < template.size() and absf(template[audible].x) <= 0.001:
		audible += 1
	var mix := stream.instantiate_playback()
	var dry := stream.get_sync_stream(0).instantiate_playback()
	mix.start()
	dry.start()
	var pcm := PackedFloat32Array()
	var song_frames := ceili(TouchChart.audio_end_seconds(maker.chart, music.get_length()) * rate / scale)
	var frames := song_frames + template.size() * 2
	pcm.resize(frames)
	for start in range(0, frames, 8192):
		var count := mini(8192, frames - start)
		var mixed := mix.mix_audio(1.0, count)
		var plain := dry.mix_audio(1.0, count)
		for j in mixed.size():
			pcm[start + j] = mixed[j].x - (plain[j].x if j < plain.size() else 0.0)
	mix.stop()
	dry.stop()
	maker._stop_preview()
	var i := 0
	while i < frames - template.size():
		if absf(pcm[i]) > 0.2:
			var onset := locate_attack(pcm, i, template)
			if onset >= song_frames:
				break
			times.append((onset + audible) * scale * 1000000.0 / rate)
			i = onset + roundi(0.070 * rate)
		else:
			i += 1
	return times


func measure(maker: ChartMaker, music: AudioStream, label: String, hits: Array, anchor: int) -> Dictionary:
	var first := maxi(0, ceili(2.0 * TouchChart.seconds_to_beat(maker.chart, 0.0)))
	var last := ceili(2.0 * TouchChart.seconds_to_beat(maker.chart, music.get_length())) - 1
	var grid := PackedFloat64Array()
	for i in range(first, last + 1):
		grid.append(TouchChart.beat_to_seconds(maker.chart, i * 0.5) * 1000000.0)
	fill_eighths(maker, first, last)
	var claps := render(maker, music)
	var worst_schedule := 0.0
	for i in mini(grid.size(), claps.size()):
		worst_schedule = maxf(worst_schedule, absf(claps[i] - grid[i]))
	var errors := PackedFloat64Array()
	var missing := PackedInt32Array()
	var within := 0
	var offbeats := 0
	var worst_index := -1
	var worst := 0.0
	for hit: Array in hits:
		var index := int(hit[0]) + anchor - first
		if index < 0 or index >= claps.size():
			missing.append(int(hit[0]))
			continue
		offbeats += int(hit[0]) % 2
		var error := absf(claps[index] - float(hit[1]))
		errors.append(error)
		if error < LIMIT_US:
			within += 1
		if error > worst:
			worst = error
			worst_index = int(hit[0])
	errors.sort()
	var p99 := errors[ceili(0.99 * errors.size()) - 1] if not errors.is_empty() else -1.0
	print("%s: %d/%d claps, max grid %.4f ms; music %d/%d within 1 ms, %d offbeats, P99 %.4f ms, max %.4f ms at eighth %d" % [
		label, claps.size(), grid.size(), worst_schedule * 0.001, within, hits.size(),
		offbeats, p99 * 0.001, worst * 0.001, worst_index
	])
	check(not grid.is_empty() and claps.size() == grid.size() and worst_schedule < LIMIT_US, label + ": bad clap count or scheduling")
	check(missing.is_empty(), label + ": missing numbered attacks " + str(missing))
	check(offbeats > 0 and offbeats < errors.size(), label + ": need measured quarters and offbeats")
	check(worst < LIMIT_US, label + ": measured attack error exceeds limit")
	return {
		"bpm": maker.chart.bpm, "bpm_changes": maker.chart.get("bpm_changes", []),
		"offset_seconds": maker.chart.offset_seconds, "first_eighth": first, "anchor_eighths": anchor,
		"post_roll_answers": grid.size() % 2,
		"grid_us": grid, "claps_us": claps, "max_schedule_us": worst_schedule,
		"attacks": hits.size(), "offbeats": offbeats, "within_1ms": within, "missing": missing,
		"p99_us": p99, "max_us": worst, "worst_eighth": worst_index
	}


func run() -> void:
	print("Playback driver ", AudioServer.get_driver_name(), ", ", AudioServer.get_mix_rate(), " Hz")
	var args := OS.get_cmdline_user_args()
	var prefill := args.has("--prefill")
	args.erase("--prefill")
	var path := ""
	var out_dir := ""
	var dumping := false
	while args.size() >= 2 and args[0] in ["--report", "--dump-dry", "--charts"]:
		var target := args[1] if args[1].is_absolute_path() else "res://".path_join(args[1])
		target = ProjectSettings.globalize_path(target).simplify_path()
		if FileAccess.file_exists(target) or DirAccess.dir_exists_absolute(target):
			push_error("Choose a new output path: " + target)
			quit(1)
			return
		if args[0] == "--report":
			path = target
		else:
			out_dir = target
			dumping = args[0] == "--dump-dry"
		args = args.slice(2)
	if not out_dir.is_empty():
		if DirAccess.make_dir_recursive_absolute(out_dir) != OK:
			push_error("Cannot create " + out_dir)
			quit(1)
			return
		if dumping:
			path = out_dir.path_join("manifest.json")
	if dumping and AudioServer.get_mix_rate() != 44100:
		push_error("Use a 44.1 kHz mixer for the dry recording benchmark.")
		quit(1)
		return
	var refs: Dictionary = {}
	if not dumping and FileAccess.file_exists(REFERENCES):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(REFERENCES))
		if not parsed is Dictionary:
			push_error("Invalid reference data: " + REFERENCES)
			quit(1)
			return
		refs = parsed
	var songs := songs_on_disk()
	for requested in args:
		check(songs.has(requested), "Unknown song: " + requested)
	var maker := ChartMaker.new()
	maker.preferences_path = "user://tests/eighths_%d.cfg" % OS.get_process_id()
	maker.note_sounds.preferences_path = maker.preferences_path
	root.add_child(maker)
	# Sample the synchronized stream directly without playing the offline
	# benchmark through the connected device.
	maker.clock.player.volume_db = -80.0
	maker.note_sounds.set_enabled(true, false)
	maker.note_sounds.set_volume_percent(100, false)
	maker.auto_mode_check.button_pressed = true
	var report := {}
	for song: String in songs:
		if not args.is_empty() and not args.has(song):
			continue
		var before := failures
		var music := TouchChart.load_audio(songs[song])
		if music == null:
			check(false, "Cannot load " + str(songs[song]))
			continue
		if dumping:
			report[song] = dump_dry(song, music, out_dir)
			report[song].path = songs[song]
			continue
		var hits: Array = refs.get(song, [])
		maker._new_chart()
		maker._set_audio(songs[song])
		# A draft first filled at the default BPM can finish in a partial
		# phrase. Refill after analysis to cover the actual length in beats.
		if prefill:
			fill_eighths(maker, 0, ceili(2.0 * TouchChart.seconds_to_beat(maker.chart, music.get_length())) - 1)
			check(maker._needs_initial_grid(), song + ": draft did not qualify for initial analysis")
		var original: Array = maker.chart.phrases.duplicate(true)
		await analyze(maker, maker.bpm_find_button)
		check(maker.chart.phrases == original, song + ": automatic analysis changed draft notes")
		print(song, " auto: ", maker.status_label.text)
		# A quiet intro can shift beat zero by whole quarters. Fix this shift
		# once, preserving quarter/offbeat parity and all later beat numbers.
		var anchor := 0
		if not hits.is_empty():
			var first_beat := TouchChart.seconds_to_beat(maker.chart, float(hits[0][1]) * 0.000001)
			anchor = 2 * roundi(first_beat - int(hits[0][0]) * 0.5)
		var automatic := measure(maker, music, song + " auto", hits, anchor)
		var draft: Array = maker.chart.phrases.duplicate(true)
		maker.offset_spin.value = float(maker.chart.offset_seconds) + 0.037
		await analyze(maker, maker.offset_align_button)
		print(song, " fine: ", maker.status_label.text)
		check(maker.chart.phrases == draft, song + ": fine analysis changed notes")
		var fine := measure(maker, music, song + " fine", hits, anchor)
		if not out_dir.is_empty():
			var chart := maker.chart.duplicate(true)
			chart.title = song
			chart.audio = ProjectSettings.globalize_path(songs[song])
			var error := TouchChart.write(chart, "", out_dir.path_join(song + ".json"))
			check(error.is_empty(), song + ": " + error)
		report[song] = {"auto": automatic, "fine": fine, "passed": failures == before,
			"mix_rate": AudioServer.get_mix_rate(), "driver": AudioServer.get_driver_name(), "prefill": prefill}
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE) if not FileAccess.file_exists(path) else null
		check(file != null and file.store_string(JSON.stringify(report)), "Cannot write report " + path)
	maker.queue_free()
	await process_frame
	await create_timer(0.5).timeout
	quit(1 if failures else 0)
