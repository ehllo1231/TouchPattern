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


func peak(samples: PackedVector2Array, rate: int, start: float, end: float) -> float:
	var result := 0.0
	for i in range(roundi(start * rate), mini(roundi(end * rate), samples.size())):
		result = maxf(result, absf(samples[i].x))
	return result


func _run() -> void:
	var verify_mixer := OS.get_cmdline_user_args().has("--verify-mixer")
	var track := fixture("res://preview-test-song.wav", 30.0)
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
		capture.buffer_length = SongPreview.PREVIEW_SECONDS + SongPreview.GAP_SECONDS + 3.0
		AudioServer.add_bus_effect(bus, capture)
		preview.clock.player.bus = &"PreviewTest"
		AudioServer.set_bus_volume_db(0, -80.0)
		await create_timer(0.15).timeout
		capture.clear_buffer()

	var duration := SongPreview.PREVIEW_SECONDS if verify_mixer else 1.8
	var authored_end := track.get_length() if verify_mixer else CUE + duration
	preview.play_song(track.resource_path, CUE, authored_end)
	var playback := preview.clock.player.get_stream_playback()
	check(SongPreview.PREVIEW_SECONDS == 21.0 and is_equal_approx(preview.clock._audio_end_seconds, CUE + duration), "A preview fits one second of lead-in and twenty seconds of highlight inside the chart end")
	check(is_zero_approx(preview.clock.player.volume_linear), "A new excerpt starts at silent gain")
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
		await create_timer(1.25).timeout
		var samples := capture.get_buffer(capture.get_frames_available())
		var rate := int(AudioServer.get_mix_rate())
		var onset := 0
		while onset < samples.size() and absf(samples[onset].x) < 0.001:
			onset += 1
		check(onset < rate / 4, "The mixer receives music immediately at the preview cue")
		var start := float(onset) / rate
		var end := start + duration
		var attack := peak(samples, rate, start, start + 0.12)
		var middle := peak(samples, rate, start + 0.4, start + 0.55)
		var body := peak(samples, rate, start + 1.0, start + 1.1)
		var tail := peak(samples, rate, end - 0.35, end - 0.15)
		var gap := peak(samples, rate, end + 0.25, end + 1.25)
		var repeat := end + SongPreview.GAP_SECONDS
		var repeat_attack := peak(samples, rate, repeat, repeat + 0.18)
		var repeat_middle := peak(samples, rate, repeat + 0.45, repeat + 0.6)
		var repeat_body := peak(samples, rate, repeat + 1.15, repeat + 1.35)
		print("PCM peaks, first attack/mid/full/tail/gap, repeat attack/mid/full: ", [attack, middle, body, tail, gap, repeat_attack, repeat_middle, repeat_body])
		check(body > 0.23 and attack < body * 0.25 and middle > body * 0.3 and middle < body * 0.7, "The first excerpt fades to source gain over its one-second lead-in")
		check(tail > 0.001 and tail < body * 0.5 and gap < 0.0001, "The excerpt fades out into silence after the highlight")
		check(repeat_attack < body * 0.3 and repeat_middle > body * 0.25 and repeat_middle < body * 0.75 and repeat_body > body * 0.95, "The repeated excerpt also fades in to source gain")

	preview.play_song(short_track.resource_path, CUE)
	check(preview.audio_path == short_track.resource_path and preview.clock.player.stream != short_track and short_track.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Switching songs leaves the original audio's loop flag intact")
	await create_timer(0.75).timeout
	check(not preview.clock.player.playing, "A naturally ending short, loop-enabled song still reaches the quiet interval")
	preview.stop()
	check(is_zero_approx(preview.clock.player.volume_db), "Stopping the preview restores the base gain")
	await create_timer(SongPreview.GAP_SECONDS + 0.15).timeout
	check(preview.audio_path.is_empty() and not preview.clock.player.playing and preview.clock.player.stream == null, "Stopping during the gap cancels the next repetition")
	preview.play_song(track.resource_path, CUE)
	await create_timer(0.2).timeout
	preview.clock.pause()
	var elapsed := preview.clock.seconds() - CUE
	check(elapsed > 0.0 and elapsed < 1.0 and is_zero_approx(preview.clock.player.volume_db), "Pausing during the fade-in restores the base volume")
	preview.clock.resume()
	check(is_equal_approx(preview.clock.player.volume_linear, elapsed), "Resuming halfway into a one-second fade uses its source position")
	preview.play_song("user://missing-preview-song.wav", 0.0)
	check(preview.audio_path.is_empty() and not preview.clock.player.playing and is_zero_approx(preview.clock.player.volume_db), "Selecting a missing track stops the previous excerpt and restores its gain")
	preview.queue_free()
	await process_frame
	if verify_mixer:
		AudioServer.remove_bus(bus)
	await create_timer(0.25).timeout
	print("Song preview: %d failures" % failures.size())
	quit(0 if failures.is_empty() else 1)
