extends SceneTree

const SongPreview = preload("res://scripts/ui/song_preview.gd")
const CUE := 2.0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
		push_error(message)


func fixture(path: String, seconds: float) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = 8000
	var pcm := PackedByteArray()
	pcm.resize(roundi(seconds * stream.mix_rate) * 2)
	# Silence before the cue makes a restart from zero detectable in the mixer.
	for i in range(roundi(CUE * stream.mix_rate), pcm.size() / 2):
		pcm.encode_s16(i * 2, roundi(8000.0 * sin(TAU * i / 40.0)))
	stream.data = pcm
	stream.take_over_path(path)
	return stream


func peak(samples: PackedVector2Array, start: int, end: int) -> float:
	var result := 0.0
	for i in range(start, mini(end, samples.size())):
		result = maxf(result, absf(samples[i].x))
	return result


func _run() -> void:
	var verify_mixer := OS.get_cmdline_user_args().has("--verify-mixer")
	var track := fixture("res://preview-test-song.wav", 22.0)
	var short_track := fixture("res://preview-test-short.wav", 2.5)
	short_track.loop_mode = AudioStreamWAV.LOOP_FORWARD
	short_track.loop_end = roundi(short_track.get_length() * short_track.mix_rate)
	var preview := SongPreview.new()
	root.add_child(preview)
	var capture := AudioEffectCapture.new()
	var bus := AudioServer.bus_count
	if verify_mixer:
		AudioServer.add_bus(bus)
		AudioServer.set_bus_name(bus, "PreviewTest")
		capture.buffer_length = 20.0
		AudioServer.add_bus_effect(bus, capture)
		preview.clock.player.bus = &"PreviewTest"
		AudioServer.set_bus_volume_db(0, -80.0)
		await create_timer(0.15).timeout
		capture.clear_buffer()

	var duration := SongPreview.PREVIEW_SECONDS if verify_mixer else 1.8
	var authored_end := track.get_length() if verify_mixer else CUE + duration
	preview.play_song(track.resource_path, CUE, authored_end)
	var playback := preview.clock.player.get_stream_playback()
	check(is_equal_approx(preview.clock._audio_end_seconds, CUE + duration), "Preview is bounded by the chart end and fifteen-second limit")
	await create_timer(0.20).timeout
	preview.play_song(track.resource_path, CUE, authored_end)
	check(preview.clock.player.get_stream_playback() == playback and preview.clock.seconds() > CUE, "Reselecting the same track preserves the advancing playback")
	await create_timer(duration - 0.20 + 0.25).timeout
	check(not preview.clock.player.playing and preview.audio_path == track.resource_path, "The excerpt enters the silent gap")
	preview.play_song(track.resource_path, CUE, authored_end)
	check(not preview.clock.player.playing, "Reselecting during the gap leaves its countdown running")
	await create_timer(SongPreview.GAP_SECONDS + 0.20).timeout
	check(preview.clock.player.playing and absf(preview.clock.seconds() - CUE) < 0.85, "The next excerpt restarts at the cue")
	if verify_mixer:
		var samples := capture.get_buffer(capture.get_frames_available())
		var rate := int(AudioServer.get_mix_rate())
		var onset := 0
		while onset < samples.size() and absf(samples[onset].x) < 0.01:
			onset += 1
		check(onset < rate / 4, "The mixer receives music immediately at the preview cue")
		var body := peak(samples, onset + rate, onset + 2 * rate)
		var fade := peak(samples, onset + roundi(14.65 * rate), onset + roundi(14.85 * rate))
		var gap := peak(samples, onset + roundi(15.25 * rate), onset + roundi(16.25 * rate))
		var repeat := peak(samples, onset + roundi(16.65 * rate), onset + roundi(16.85 * rate))
		print("PCM peak body / fade / gap / repeat: ", [body, fade, gap, repeat])
		check(body > 0.10 and fade > 0.001 and fade < body * 0.5, "Captured waveform fades near the end of the fifteen-second excerpt")
		check(gap < 0.0001 and repeat > body * 0.9, "Captured waveform contains silence followed by the full-gain cue")

	preview.play_song(short_track.resource_path, CUE)
	check(preview.audio_path == short_track.resource_path and preview.clock.player.stream != short_track and short_track.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Switching songs leaves the original audio's loop flag intact")
	await create_timer(0.75).timeout
	check(not preview.clock.player.playing, "A naturally ending short, loop-enabled song still reaches the quiet interval")
	preview.stop()
	await create_timer(SongPreview.GAP_SECONDS + 0.15).timeout
	check(preview.audio_path.is_empty() and not preview.clock.player.playing and preview.clock.player.stream == null, "Stopping during the gap cancels the next repetition")
	preview.play_song(track.resource_path, CUE)
	preview.play_song("user://missing-preview-song.wav", 0.0)
	check(preview.audio_path.is_empty() and not preview.clock.player.playing, "Selecting a missing track stops the previous excerpt")
	preview.queue_free()
	await process_frame
	if verify_mixer:
		AudioServer.remove_bus(bus)
	print("Song preview: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)
