extends SceneTree

# Read just one chart. Do not expose credits, free-text notes or other versions.
# -- <chart>                   Print the playable structure in chronological order.
# -- <chart> --record <sha256> Capture a separate real-time AUTO run of that revision.

var _auto_claps := 0


func _initialize() -> void:
	_run.call_deferred()


func _fail(message: String) -> void:
	printerr(message)
	quit(1)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 and not (args.size() == 3 and args[1] == "--record"):
		_fail("Usage: chart_review.gd -- <chart.json> [--record <sha256>]")
		return
	var path := args[0].replace("\\", "/")
	if not path.is_absolute_path():
		path = "res://".path_join(path)
	var result := TouchChart.read(path)
	if not result.error.is_empty():
		_fail(result.error)
		return
	var hash_value := FileAccess.get_sha256(path)
	if args.size() == 1:
		_inspect(result.chart, hash_value)
		quit()
	elif hash_value.is_empty() or hash_value != args[2]:
		_fail("채보가 달라졌습니다. 구조를 다시 확인하세요.")
	else:
		await _record(path, hash_value)


func _inspect(chart: Dictionary, hash_value: String) -> void:
	print("sha256=", hash_value)
	print("difficulty=", chart.get("difficulty", "-"), " level=", chart.get("difficulty_level", "-"),
		" bpm=", chart.bpm, " offset_s=", chart.offset_seconds, " audio_end_beat=", chart.get("audio_end_beat", "-"))
	print("pattern\tshow_s\tplay_s\tend_s\tbeats\tinputs\tinputs/s\tpeak_1s\tmin_ms\tbeat:tile")
	var indices := range(chart.phrases.size())
	indices.sort_custom(func(a, b): return chart.phrases[a].show_beat < chart.phrases[b].show_beat)
	for index in indices:
		var phrase: Dictionary = chart.phrases[index]
		var show := TouchChart.beat_to_seconds(chart, phrase.show_beat)
		var start := TouchChart.beat_to_seconds(chart, phrase.response_beat)
		var end := TouchChart.beat_to_seconds(chart, phrase.response_beat + phrase.length_beats)
		var notes := TouchChart.playable_notes(phrase).duplicate()
		notes.sort_custom(func(a, b): return a.beat < b.beat)
		var times := PackedFloat64Array()
		var sequence := PackedStringArray()
		var shortest := INF
		var left := 0
		var peak := 0
		for note in notes:
			var time := TouchChart.beat_to_seconds(chart, phrase.response_beat + note.beat)
			if not times.is_empty():
				shortest = minf(shortest, time - times[-1])
			times.append(time)
			# Half-open one-second windows, so both ends of a 1 s gap never count together.
			while time - times[left] >= 1.0 - 0.000001:
				left += 1
			peak = maxi(peak, times.size() - left)
			sequence.append("%s:%d" % [note.beat, int(note.cell) + 1])
		var pattern := "rest" if phrase.get("rest", false) else "empty"
		if not sequence.is_empty():
			pattern = " ".join(sequence)
		print("%d\t%.3f\t%.3f\t%.3f\t%s\t%d\t%.2f\t%d\t%s\t%s" % [
			index + 1, show, start, end, phrase.length_beats, notes.size(),
			notes.size() / (end - start), peak, "%.1f" % (shortest * 1000) if is_finite(shortest) else "-", pattern])


func _record(path: String, hash_value: String) -> void:
	var player := PlayerView.new()
	player.initial_path = path
	player.theme = AppStyle.make_theme()
	player.auto_mode = true
	player.save_best_record = false
	root.add_child(player)
	if player.chart.is_empty() or player.session.notes.is_empty():
		_fail("음원이나 연주 노트를 불러올 수 없습니다.")
		return
	# Use the game's default clap gain and neutral timing without writing preferences.
	player.av_offset_ms = 0.0
	var sounds := player.note_sounds
	sounds.set_enabled(true, false)
	sounds.set_volume_percent(db_to_linear(sounds.config.volume_db) * 100.0 / NoteSounds.MAX_GAIN, false)
	sounds.played.connect(func(source: StringName):
		if source == &"input":
			_auto_claps += 1
	)
	var recorder := AudioEffectRecord.new()
	var slot := AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0, recorder)
	recorder.set_recording_active(true)
	player._start()
	var deadline := Time.get_ticks_msec() + ceili((player._run_end_seconds() + 15.0) * 1000)
	while player.state == "playing" and Time.get_ticks_msec() < deadline:
		await process_frame
	await create_timer(0.15).timeout
	recorder.set_recording_active(false)
	var wav := recorder.get_recording()
	AudioServer.remove_bus_effect(0, slot)
	if player.state != "finished" or wav == null or wav.get_length() <= 0 or _auto_claps == 0:
		_fail("AUTO 재생 또는 박수 녹음이 완전하지 않습니다.")
		return
	if FileAccess.get_sha256(path) != hash_value:
		_fail("녹음 도중 채보가 바뀌었습니다.")
		return
	var output := FileAccess.create_temp(FileAccess.WRITE, "rinner-auto-", "wav", true)
	if output == null:
		_fail("임시 WAV를 만들 수 없습니다.")
		return
	var destination := output.get_path_absolute()
	output.close()
	if wav.save_to_wav(destination) != OK:
		_fail("WAV 저장에 실패했습니다.")
		return
	print("sha256=", hash_value, " seconds=%.3f" % wav.get_length(), " auto_claps=", _auto_claps)
	print("wav=", destination)
	quit()
