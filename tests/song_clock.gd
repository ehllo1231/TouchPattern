extends SceneTree

var failures: Array[String] = []
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures.append(description)
		push_error("FAIL: " + description)


func _run() -> void:
	var android_latency := SongClock.output_latency_seconds("Android", 0.0, 44100.0)
	check(absf(android_latency - 0.04644) < 0.00001, "Stock Android uses the duration of its two queued buffers when the driver reports zero")
	check(is_equal_approx(SongClock.output_latency_seconds("Android", 0.061, 44100.0), 0.061), "Android uses the latency reported by a driver that provides it")
	check(is_equal_approx(SongClock.output_latency_seconds("WASAPI", 0.02, 48000.0), 0.02) and is_zero_approx(SongClock.output_latency_seconds("Dummy", 0.0, 48000.0)), "The fallback only applies to the Android backend")
	var result := TouchChart.read(TouchChart.SAMPLE)
	var stream := TouchChart.load_audio(TouchChart.audio_path(result.chart, TouchChart.SAMPLE))
	var clock := SongClock.new()
	root.add_child(clock)
	check(is_zero_approx(clock.player.volume_db), "Music uses the source audio gain by default")
	clock.player.volume_db = -70.0
	clock.start(stream)
	clock._unreported_latency = android_latency
	check(is_equal_approx(clock.demo_sound_time(1.0), 1.0 + android_latency), "Demo sound dispatch accounts for its own queued Android output")
	var previous := clock.seconds()
	var monotonic := true
	for frame in range(36):
		await process_frame
		var current := clock.seconds()
		monotonic = monotonic and current >= previous
		previous = current
	check(monotonic and previous > 0.0, "Audio clock advances without moving backward")
	var before := clock.seconds()
	clock._origin_usec -= 5000000
	check(absf(clock.seconds() - before) < 0.1, "System-clock drift cannot move the audio-based song time")
	clock.start(stream, 12.0)
	await create_timer(0.25).timeout
	check(clock.seconds() >= 12.0 and clock.seconds() < 12.6, "Seeking keeps the original song position")
	clock.pause()
	var paused := clock.seconds()
	await create_timer(0.1).timeout
	check(not clock.running and is_equal_approx(clock.seconds(), paused), "Pause freezes the audible song position")
	clock.resume()
	await create_timer(0.2).timeout
	check(clock.running and clock.seconds() >= paused and clock.seconds() < paused + 0.6, "Resume continues from the paused song position")
	clock.start(stream)
	var restarted := clock.seconds()
	await create_timer(0.1).timeout
	check(restarted < 0.5 and clock.seconds() < 0.6, "Restarting from the beginning cannot retain the previous audio position")
	clock.start(stream, 1.0, 1.5, 0.4)
	check(is_equal_approx(clock.player.volume_db, -70.0), "A custom ending starts at the normal music volume")
	await create_timer(0.25).timeout
	clock.seconds()
	check(clock.player.playing and clock.player.volume_db < -72.0, "Music volume fades down before the authored ending")
	clock.pause()
	var fade_pause := clock.seconds()
	check(is_equal_approx(clock.player.volume_db, -70.0), "Pausing restores the base volume instead of retaining a faded level")
	clock.resume()
	var resumed_gain := clampf((1.5 - fade_pause) / 0.4, 0.0001, 1.0)
	check(clock.running and is_equal_approx(clock.player.volume_db, -70.0 + linear_to_db(resumed_gain)), "Resuming restores the fade gain at the paused song position")
	await create_timer(0.5).timeout
	clock.seconds()
	check(clock.running and clock.audio_finished() and not clock.player.playing and clock.seconds() > 1.5 and is_equal_approx(clock.player.volume_db, -70.0), "An authored ending stops long audio and continues on a silent clock")
	clock.start(stream, stream.get_length() - 0.12)
	await create_timer(0.6).timeout
	check(clock.running and not clock.player.playing and clock.seconds() > stream.get_length() + 0.1, "Natural audio completion preserves the final judgment grace period")
	var silent_start := stream.get_length() + 0.25
	clock.start(stream, silent_start)
	var silent_before := clock.seconds()
	await create_timer(0.12).timeout
	check(clock.running and not clock.player.playing and silent_before >= silent_start and clock.seconds() > silent_before + 0.08, "Starting beyond the audio advances a silent chart timeline")
	clock.pause()
	var silent_paused := clock.seconds()
	await create_timer(0.05).timeout
	clock.resume()
	await create_timer(0.12).timeout
	check(clock.running and not clock.player.playing and clock.seconds() > silent_paused + 0.08, "A silent chart tail resumes without restarting the finished audio")
	clock.stop()
	await create_timer(0.05).timeout
	check(not clock.running and clock.seconds() == 0.0, "Stop clears the audio clock and its end-of-song tail")
	clock.queue_free()
	await process_frame
	await create_timer(0.15).timeout
	print("SongClock: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)
