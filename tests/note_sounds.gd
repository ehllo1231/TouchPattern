extends SceneTree

var failures: Array[String] = []
var checks := 0
var test_dir := "user://tests/note_sounds_%d" % OS.get_process_id()
var preferences_path := test_dir.path_join("settings.cfg")
var chart_path := test_dir.path_join("chart.json")


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures.append(description)
		push_error("FAIL: " + description)


func _run() -> void:
	root.size = Vector2i(1100, 900)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(test_dir))
	var settings := ConfigFile.new()
	settings.set_value("timing", "offset_ms", 37.0)
	settings.set_value("note_feedback", "enabled", true)
	settings.save(preferences_path)
	var chart: Dictionary = TouchChart.read(TouchChart.SAMPLE).chart.duplicate(true)
	chart.bpm = 120.0
	chart.offset_seconds = 0.2
	chart.phrases = [{"show_beat": 4.0, "response_beat": 8.0, "length_beats": 4.0, "notes": [{"beat": 0.0, "cell": 0}, {"beat": 0.0, "cell": 3}, {"beat": 1.0, "cell": 1}]}]
	check(TouchChart.write(chart, TouchChart.SAMPLE, chart_path).is_empty(), "Save the feedback timing fixture")
	_test_synchronized_demo()
	await _test_packaged_demo()
	await _test_module()
	await _test_volume()
	await _test_player(false)
	await _test_player(true)
	await _test_preview()
	await _test_preview_boundaries()
	if OS.get_cmdline_user_args().has("--verify-mixer"):
		await _test_editor_live()
	await create_timer(0.2).timeout
	for path in [preferences_path, chart_path, test_dir]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Note sounds: %d checks, %d failures" % [checks, failures.size()])
	quit(0 if failures.is_empty() else 1)


func _test_synchronized_demo() -> void:
	# Left-channel music impulses and right-channel claps must land in the
	# same output frames, including between mixer block boundaries and on seek.
	var rate := roundi(AudioServer.get_mix_rate())
	var beat := 3301
	var music := AudioStreamWAV.new()
	music.format = AudioStreamWAV.FORMAT_16_BITS
	music.stereo = true
	music.mix_rate = rate
	var pcm := PackedByteArray()
	pcm.resize(4 * beat * 4)
	pcm.fill(0)
	pcm.encode_s16(beat * 4, 16000)
	pcm.encode_s16(3 * beat * 4, 16000)
	music.data = pcm
	var clap := music.duplicate() as AudioStreamWAV
	var click := PackedByteArray()
	click.resize(512)
	click.fill(0)
	click.encode_s16(2, 16000)
	clap.data = click
	var feedback := NoteSounds.new()
	feedback.preferences_path = preferences_path
	root.add_child(feedback)
	feedback.config = feedback.config.duplicate()
	feedback.config.sound = clap
	feedback.set_volume_percent(100.0, false)
	feedback.prepare_demo_mix(music, PackedFloat64Array([3.0 * beat / rate, float(beat) / rate, float(beat) / rate]), music.get_length())
	var mix := feedback.demo_mix.instantiate_playback()
	for start in [0, beat * 2]:
		mix.start(float(start) / rate)
		var samples := mix.mix_audio(1.0, beat + 5)
		var left := -1
		var right := -1
		for i in samples.size():
			if samples[i].x > 0.1:
				left = i
			if samples[i].y > 0.1:
				right = i
		check(left >= 0 and right == left, "Music and demo transients share an output sample from start frame %d" % start)
		if right >= 0:
			check(absf(samples[right].x * 1.3 - samples[right].y) < 0.00001, "Simultaneous demo cells produce one clap at full gain")
		mix.stop()
	feedback.set_enabled(false, false)
	mix.start()
	var muted := mix.mix_audio(1.0, beat + 5)
	var music_peak := Vector2.ZERO
	for sample in muted:
		music_peak = music_peak.max(sample)
	check(music_peak.x > 0.1 and is_zero_approx(music_peak.y), "Muting synchronized claps preserves the music waveform")
	mix.stop()
	feedback.set_enabled(true, false)
	feedback.prepare_demo_mix(music, PackedFloat64Array([float(beat) / rate]), music.get_length(), true, PackedFloat64Array([3.0 * beat / rate]))
	var preview_mix := feedback.demo_mix.instantiate_playback()
	# Identical impulses on the left (music) and right (clap) give a direct
	# amplitude ratio. Check both the demo and the AUTO response at every step.
	for percent in range(101):
		feedback.set_volume_percent(percent, false)
		var expected := 1.3 * percent / 100.0
		check(is_equal_approx(feedback.player.volume_linear, expected), "Linear tap gain at %d%%" % percent)
		preview_mix.start()
		var frames := preview_mix.mix_audio(1.0, 3 * beat + 16)
		preview_mix.stop()
		for frame in [beat, 3 * beat]:
			var peak := Vector2.ZERO
			for i in range(frame, frame + 16):
				peak = peak.max(frames[i])
			check(absf(peak.x - 16000.0 / 32768.0) < 0.0001 and absf(peak.y - peak.x * expected) < 0.00001,
				"Clap gain is linear and music unchanged at %d%%, frame %d" % [percent, frame])
	# Preview must use the music rate even when the feedback asset and the
	# output device use another rate, and demo feedback is disabled.
	music.mix_rate = 48000 if rate != 48000 else 44100
	feedback.config.demo_enabled = false
	feedback.set_enabled(true, false)
	feedback.prepare_demo_mix(music, PackedFloat64Array([float(beat) / music.mix_rate]), music.get_length(), true)
	var track := feedback.demo_mix.get_sync_stream(1) as AudioStreamWAV
	check(track.mix_rate == music.mix_rate, "Preview uses the song's native rate for the clap timeline")
	var preview := feedback.demo_mix.instantiate_playback()
	preview.start()
	var output := preview.mix_audio(1.0, ceili(beat * float(rate) / music.mix_rate) + 16)
	var left_frame := -1
	var right_frame := -1
	for i in output.size():
		if output[i].x > 0.1:
			left_frame = i
		if output[i].y > 0.1:
			right_frame = i
	check(left_frame >= 0 and right_frame == left_frame, "Resampled preview music and clap transients occupy the same output frame")
	preview.stop()
	feedback.free()


func _test_packaged_demo() -> void:
	var view := PlayerView.new()
	view.initial_path = chart_path
	view.preferences_path = preferences_path
	view.note_sounds.preferences_path = preferences_path
	root.add_child(view)
	view.set_process(false)
	check(view.note_sounds.demo_mix != null, "Loading a chart prepares its synchronized clap track")
	view._start()
	check(view.clock.player.stream == view.note_sounds.demo_mix, "The song clock plays the music and the prepared clap track together")
	var cues: Array[StringName] = []
	view.note_sounds.played.connect(func(source: StringName) -> void: cues.append(source))
	view._advance_gameplay(TouchChart.beat_to_seconds(view.chart, 5))
	check(cues.is_empty(), "A render frame crossing multiple mixed claps cannot dispatch them again")
	view._pause()
	view._toggle()
	check(view.clock.running and view.clock.player.stream == view.note_sounds.demo_mix, "Resume seeks both tracks together")
	view.queue_free()
	await process_frame


func _test_module() -> void:
	var feedback := NoteSounds.new()
	feedback.preferences_path = preferences_path
	feedback.config = feedback.config.duplicate()
	root.add_child(feedback)
	var cues: Array[StringName] = []
	feedback.played.connect(func(source: StringName) -> void: cues.append(source))
	check(feedback.config.sound != null and feedback.config.sound.get_length() > 0.05 and feedback.config.sound.get_length() < 0.5, "The packaged clap is a short, loadable audio asset")
	var bus := AudioServer.bus_count
	AudioServer.add_bus(bus)
	AudioServer.set_bus_name(bus, "NoteSoundTest")
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	AudioServer.add_bus_effect(bus, capture)
	feedback.player.bus = &"NoteSoundTest"
	if OS.get_cmdline_user_args().has("--verify-mixer"):
		# Wait for the device to process the new bus before sending the short clap.
		var deadline := Time.get_ticks_msec() + 2000
		while capture.get_frames_available() == 0 and Time.get_ticks_msec() < deadline:
			await process_frame
		capture.clear_buffer()
	feedback.play_demo()
	feedback.play_demo()
	feedback.play_input()
	check(cues == [&"demo"] and feedback.player.playing, "A simultaneous chord starts just one real clap playback")
	await create_timer(0.22).timeout
	var frames := capture.get_frames_available()
	var peak := 0.0
	if frames > 0:
		for sample in capture.get_buffer(frames):
			peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	if OS.get_cmdline_user_args().has("--verify-mixer"):
		check(frames > 0 and peak > 0.001, "The real audio mixer produces an audible clap waveform")
	feedback.stop()
	feedback.config.demo_enabled = false
	feedback.config.preview_enabled = false
	feedback.play_demo()
	feedback.play_preview()
	feedback.play_input()
	check(cues == [&"demo", &"input"], "Demo, input, and preview feedback can be enabled independently")
	feedback.stop()
	var replacement := feedback.config.sound.duplicate() as AudioStream
	feedback.config.sound = replacement
	feedback.config.volume_db = -20.0
	feedback.reload_preferences()
	feedback.play_input()
	check(feedback.player.stream == replacement and is_equal_approx(feedback.player.volume_db, -20.0), "Replacing the sound and reloading the configured default volume takes effect")
	feedback.set_enabled(false)
	var before := cues.size()
	feedback.play_input()
	check(not feedback.player.playing and cues.size() == before, "Disabling feedback stops current sounds and blocks new ones")
	var restored := NoteSounds.new()
	restored.preferences_path = preferences_path
	root.add_child(restored)
	check(not restored.enabled, "The enabled setting is shared with newly opened windows")
	restored.set_enabled(true)
	var settings := ConfigFile.new()
	settings.load(preferences_path)
	check(float(settings.get_value("timing", "offset_ms")) == 37.0, "Saving sound preferences preserves timing calibration")
	feedback.reload_preferences()
	check(feedback.enabled, "Returning to a window reloads the sound preference saved by another window")
	restored.queue_free()
	feedback.set_enabled(true, false)
	feedback.config.combine_simultaneous = false
	feedback.play_input()
	feedback.play_input()
	check(cues.size() == before + 2 and feedback.player.max_polyphony == feedback.config.polyphony, "Layered claps and polyphony remain configurable")
	feedback.stop()
	feedback.config.sound = null
	before = cues.size()
	feedback.play_input()
	check(cues.size() == before, "An unset sound cleanly disables the optional effect")
	feedback.queue_free()
	await process_frame
	AudioServer.remove_bus(bus)


func _test_volume() -> void:
	var path := test_dir.path_join("volume.cfg")
	var settings := ConfigFile.new()
	settings.set_value("timing", "offset_ms", 37.0)
	settings.set_value("note_feedback", "enabled", true)
	settings.save(path)
	var feedback := NoteSounds.new()
	feedback.preferences_path = path
	feedback.config = feedback.config.duplicate()
	feedback.config.combine_simultaneous = false
	root.add_child(feedback)
	check(is_equal_approx(feedback.player.volume_db, feedback.config.volume_db), "Existing users keep the original clap loudness before choosing a volume")
	var cues: Array[StringName] = []
	feedback.played.connect(func(source: StringName) -> void: cues.append(source))
	feedback.play_preview()
	feedback.set_volume_percent(50.0)
	check(feedback.player.playing and cues.size() == 1 and is_equal_approx(feedback.player.volume_linear, 0.65), "Changing volume immediately adjusts an active clap without restarting it")
	feedback.set_volume_percent(0.0)
	feedback.play_preview()
	check(feedback.enabled and not feedback.player.playing and cues.size() == 1, "Zero volume silences current and future claps without changing the enable checkbox")
	settings.load(path)
	check(float(settings.get_value("timing", "offset_ms")) == 37.0 and bool(settings.get_value("note_feedback", "enabled")) and float(settings.get_value("note_feedback", "volume_percent")) == 0.0, "Saving volume preserves timing and enable preferences")
	var restored := NoteSounds.new()
	restored.preferences_path = path
	root.add_child(restored)
	check(restored.enabled and restored.volume_percent == 0.0, "A new window restores zero volume independently of the enable setting")
	feedback.set_enabled(false)
	feedback.set_volume_percent(35.0)
	restored.reload_preferences()
	check(not restored.enabled and restored.volume_percent == 35.0, "Other windows reload both volume and mute preferences")
	restored.set_enabled(true)
	feedback.reload_preferences()
	check(feedback.enabled and feedback.volume_percent == 35.0, "Toggling feedback preserves the chosen volume")
	feedback.set_volume_percent(150.0, false)
	var upper_bound := feedback.volume_percent == 100.0
	feedback.set_volume_percent(-10.0, false)
	check(upper_bound and feedback.volume_percent == 0.0, "Volume is limited to the slider's zero to one hundred percent range")
	if OS.get_cmdline_user_args().has("--verify-mixer"):
		feedback.set_enabled(true, false)
		var bus := AudioServer.bus_count
		AudioServer.add_bus(bus)
		AudioServer.set_bus_name(bus, "ClapVolumeTest")
		var capture := AudioEffectCapture.new()
		capture.buffer_length = 1.0
		AudioServer.add_bus_effect(bus, capture)
		feedback.player.bus = &"ClapVolumeTest"
		var peaks: Array[float] = []
		for percent in [100.0, 50.0]:
			capture.clear_buffer()
			feedback.set_volume_percent(percent, false)
			feedback.play_preview()
			await create_timer(0.25).timeout
			var peak := 0.0
			var frames := capture.get_frames_available()
			if frames > 0:
				for sample in capture.get_buffer(frames):
					peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
			peaks.append(peak)
		check(peaks[0] > 0.001 and absf(peaks[1] / peaks[0] - 0.5) < 0.05, "The captured clap waveform is halved at fifty percent volume")
		feedback.stop()
		feedback.player.bus = &"Master"
		AudioServer.remove_bus(bus)
	feedback.queue_free()
	restored.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _test_player(automatic: bool) -> void:
	var view := PlayerView.new()
	view.theme = AppStyle.make_theme()
	view.initial_path = chart_path
	view.auto_mode = automatic
	view.note_sounds.preferences_path = preferences_path
	view.note_sounds.config = view.note_sounds.config.duplicate()
	view.note_sounds.config.combine_simultaneous = false
	view.note_sounds.config.volume_db = -70.0
	root.add_child(view)
	view.note_sounds.set_volume_percent(db_to_linear(-70.0) * 100.0, false)
	view.set_process(false)
	view.offset_ms = 0.0
	view.clock.player.volume_db = -70.0
	var cues: Array[StringName] = []
	view.note_sounds.played.connect(func(source: StringName) -> void: cues.append(source))
	view._start()
	var mix := view.clock.player.stream as AudioStreamSynchronized
	check(mix != null and mix.stream_count == (3 if automatic else 2), "Only AUTO pre-mixes response claps")
	if automatic and mix != null and mix.stream_count == 3:
		var track := mix.get_sync_stream(2) as AudioStreamWAV
		var onset := roundi(TouchChart.beat_to_seconds(view.chart, 8.0) * track.mix_rate)
		var data := track.data
		var stride := 4 if track.stereo else 2
		var margin := floori(track.mix_rate * 0.001)
		check(data.slice((onset - margin) * stride, onset * stride).count(0) == margin * stride
			and data.slice(onset * stride, (onset + margin) * stride).count(0) < margin * stride,
			"AUTO clap begins within one millisecond of the authored time")
	view.clock.pause()
	view.clock._paused_seconds = TouchChart.beat_to_seconds(view.chart, 4.0)
	view._process(0.0)
	var expected_live: Array[StringName] = []
	if view.note_sounds.demo_mix == null:
		expected_live.assign([&"demo", &"demo"])
	check(cues == expected_live, "Only live demo playback dispatches separate sound events")
	view._process(0.0)
	check(cues == expected_live, "A displayed demo note cannot repeat its sound on later frames")
	view.clock._paused_seconds = TouchChart.beat_to_seconds(view.chart, 5.0)
	view._process(0.0)
	cues.clear()
	view.clock._paused_seconds = TouchChart.beat_to_seconds(view.chart, 8.0)
	if automatic:
		view._process(0.0)
		view._process(0.0)
		view._press(1)
		check(not view.note_sounds.player.playing, "An AUTO judgment never doubles a pre-mixed response with a live clap")
	else:
		view._press(0)
		view._press(3)
	check(cues == [&"input", &"input"] and view.session.score == 2000, "AUTO or manual inputs produce one feedback event per note without double playback")
	if not automatic:
		view.session.advance(TouchChart.beat_to_seconds(view.chart, 11.0))
		check(cues.size() == 2, "A missed note does not create an input sound")
	view._pause()
	check(not view.note_sounds.player.playing, "Pausing stops the remaining clap tail")
	view.note_sound_check.button_pressed = false
	check(not view.note_sounds.enabled, "The player sound checkbox immediately mutes feedback")
	view.note_sound_check.button_pressed = true
	view.note_volume.slider.value = 45.0
	check(view.note_sounds.volume_percent == 45.0 and view.note_volume.value_label.text == "45%" and view.clock.player.volume_db == -70.0 and view.state == "paused", "Manual and AUTO player volume controls adjust only claps while preserving the play state")
	view.note_sounds.set_volume_percent(60.0, false)
	check(view.note_volume.slider.value == 60.0 and view.note_volume.value_label.text == "60%", "Reloaded volume updates the player slider and percentage without feedback loops")
	view.queue_free()
	await process_frame


func _test_preview() -> void:
	var maker := ChartMaker.new()
	maker.theme = AppStyle.make_theme()
	maker.initial_path = chart_path
	maker.note_sounds.preferences_path = preferences_path
	maker.note_sounds.config = maker.note_sounds.config.duplicate()
	maker.note_sounds.config.combine_simultaneous = false
	maker.note_sounds.config.volume_db = -70.0
	root.add_child(maker)
	maker.note_sounds.set_volume_percent(db_to_linear(-70.0) * 100.0, false)
	maker.set_process(false)
	maker.clock.player.volume_db = -70.0
	var cues: Array[StringName] = []
	maker.note_sounds.played.connect(func(source: StringName) -> void: cues.append(source))
	maker.auto_mode_check.button_pressed = true
	maker._listen()
	check(maker.clock.player.stream == maker.note_sounds.demo_mix and maker.note_sounds.demo_mix != null, "Editor music and claps share the mixer timeline")
	var clap := maker.note_sounds.config.sound as AudioStreamWAV
	var original := clap.data
	for beat in [4.0, 5.0, 8.0, 9.0]:
		var track := maker.note_sounds.demo_mix.get_sync_stream(1 if beat < 8.0 else 2) as AudioStreamWAV
		var samples := track.data
		var sample := roundi(TouchChart.beat_to_seconds(maker.chart, beat) * track.mix_rate)
		var voices := 2 if beat == 4.0 or beat == 8.0 else 1
		var exact := true
		for i in range(128):
			if samples.decode_s16(2 * (sample + i)) != clampi(voices * original.decode_s16(2 * i), -32768, 32767):
				exact = false
				break
		check(exact, "Editor clap PCM starts at the exact authored sample for beat %s" % beat)
	var demo := TouchChart.beat_to_seconds(maker.chart, 4.0)
	maker._update_preview(demo)
	maker._update_preview(demo + 0.01)
	check(cues == [&"preview", &"preview"], "Editor demo sounds trigger once when notes are crossed, never during the highlight fade")
	maker._update_preview(TouchChart.beat_to_seconds(maker.chart, 5.0))
	cues.clear()
	var response := TouchChart.beat_to_seconds(maker.chart, 8.0)
	maker._update_preview(response)
	maker._update_preview(response + 0.01)
	check(cues == [&"preview", &"preview"], "AUTO response notes receive sound feedback exactly once")
	maker.note_volume.slider.value = 35.0
	check(maker.note_sounds.volume_percent == 35.0 and maker.note_volume.value_label.text == "35%" and maker.clock.running and maker.clock.player.volume_db == -70.0 and not maker.dirty, "Editor volume changes during listening preserve music playback and chart contents")
	maker._stop_preview()
	check(not maker.note_sounds.player.playing, "Stopping the editor preview cuts feedback playback")
	maker.note_sound_check.button_pressed = false
	check(not maker.note_sounds.enabled and not maker.dirty, "The editor sound checkbox does not modify the chart")
	maker.note_sound_check.button_pressed = true
	_check_manual_preview(maker, cues)
	maker._new_chart()
	cues.clear()
	maker._listen()
	maker._update_preview(TouchChart.beat_to_seconds(maker.chart, 4.0))
	maker._toggle_note(0.0, 0)
	check(cues.is_empty(), "Empty drafts and note-editing clicks do not generate playback sounds")
	maker.queue_free()
	await process_frame


func _preview_at(maker: ChartMaker, beat: float) -> void:
	maker.clock._begin_silent_tail(TouchChart.beat_to_seconds(maker.chart, beat))
	maker._process(0.0)


func _check_manual_preview(maker: ChartMaker, cues: Array[StringName]) -> void:
	maker.auto_mode_check.button_pressed = false
	maker.playtest.offset_ms = 0.0
	cues.clear()
	maker._listen()
	_preview_at(maker, 5.0)
	maker.playtest._press(2)
	check(cues.size() == 3, "Manual listening plays all demo claps and ignores unrelated demonstration taps")
	cues.clear()
	_preview_at(maker, 8.4)
	check(cues.is_empty() and maker.playtest.session.counts.MISS == 2, "Passing a manual response chord in silence records both misses")
	maker.playtest._press(2)
	check(cues == [&"preview"] and maker.note_sounds.player.playing and maker.playtest.session.counts.MISS == 3, "An off-beat response tap claps at input time even when judged MISS")
	_preview_at(maker, 8.9)
	maker.playtest._press(1)
	check(cues.size() == 2 and maker.playtest.session.score > 0, "A successful early response tap plays one clap immediately")
	maker.auto_mode_check.button_pressed = true
	_preview_at(maker, 9.0)
	maker.playtest._press(1)
	check(cues.size() == 2, "Turning on AUTO after an early hit never replays the consumed response")

	# Seeking in AUTO rearms the chord. Switch back to manual before it is due.
	maker._seek_effects(7.5)
	cues.clear()
	maker.auto_mode_check.button_pressed = false
	_preview_at(maker, 7.9)
	check(cues.is_empty() and maker.playtest.session.resolved == 0, "Turning AUTO off during playback leaves upcoming responses for the player")
	maker.playtest._press(3)
	maker.auto_mode_check.button_pressed = true
	_preview_at(maker, 8.1)
	_preview_at(maker, 9.0)
	check(cues.size() == 3 and maker.playtest.session.resolved == 3, "AUTO resumed mid-chord plays only outstanding notes and the next beat")
	maker.auto_mode_check.button_pressed = false
	maker._stop_preview()
	maker.playtest._press(0)
	check(cues.size() == 3 and not maker.note_sounds.player.playing, "Stopping a manual preview cuts the clap tail and silences further taps")
	# A frame may cross a demo onset while a response tap is already in its early window.
	maker.note_sounds.config.combine_simultaneous = true
	maker.chart.phrases[0].notes = [{"beat": 0.0, "cell": 0}, {"beat": 3.9, "cell": 1}]
	maker._listen(true, 6.0)
	cues.clear()
	_preview_at(maker, 7.91)
	maker.playtest._press(0)
	check(cues.size() == 2 and maker.note_sounds.player.playing, "A synchronized demo and a real tap in its frame both reach their audio paths (cues %s, time %.3f)" % [cues, maker.clock.seconds()])
	maker._stop_preview()


func _test_preview_boundaries() -> void:
	var maker := ChartMaker.new()
	maker.theme = AppStyle.make_theme()
	maker.initial_path = chart_path
	maker.note_sounds.preferences_path = preferences_path
	maker.note_sounds.config = maker.note_sounds.config.duplicate()
	maker.note_sounds.config.combine_simultaneous = false
	maker.note_sounds.config.volume_db = -70.0
	root.add_child(maker)
	maker.note_sounds.set_volume_percent(db_to_linear(-70.0) * 100.0, false)
	maker.set_process(false)
	maker.clock.player.volume_db = -70.0
	# Keep list order different from song order and place a note near the boundary.
	maker.chart.phrases = [
		{"show_beat": 6.0, "response_beat": 7.0, "length_beats": 1.0, "notes": [{"beat": 0.0, "cell": 1}]},
		{"show_beat": 4.0, "response_beat": 5.0, "length_beats": 1.0, "notes": [{"beat": 0.9, "cell": 0}]}
	]
	maker._refresh()
	maker._select_phrase(1)
	var cues: Array[StringName] = []
	maker.note_sounds.played.connect(func(source: StringName) -> void: cues.append(source))
	maker.auto_mode_check.button_pressed = true
	maker._listen(true)
	maker._update_preview(2.7)
	check(cues.size() == 1, "Editor sounds follow song order independently of pattern list order")
	maker._update_preview(3.14)
	cues.clear()
	maker._update_preview(3.21)
	check(maker.selected == 0 and cues.size() == 2, "Continuous listening keeps both notes when a frame crosses a pattern boundary")
	maker._update_preview(3.22)
	check(cues.size() == 2, "Changing the displayed pattern cannot repeat a sound")
	maker.clock.start(maker.clock.player.stream, maker._preview_end + 0.5)
	maker._process(0.0)
	check(not maker.clock.running and cues.size() == 3 and not maker.note_sounds.player.playing, "Finishing a synchronized preview does not replay rendered claps")
	maker._stop_preview()
	check(not maker.note_sounds.player.playing, "Explicit stop still cuts the clap tail")
	maker.note_sound_check.button_pressed = false
	cues.clear()
	maker._listen(true)
	maker._update_preview(maker._preview_end)
	maker.note_sound_check.button_pressed = true
	maker._update_preview(maker._preview_end)
	check(cues.is_empty(), "Re-enabling editor feedback does not replay notes crossed while muted")
	maker._select_phrase(1)
	cues.clear()
	maker._listen()
	maker._update_preview(maker._preview_end)
	check(cues.size() == 2, "Single-pattern listening only plays the selected pattern's demo and response")
	maker._select_phrase(0)
	cues.clear()
	maker._listen(true)
	maker._update_preview(3.15)
	check(cues.is_empty(), "A selected pattern's lead-in does not play an earlier pattern's notes")
	maker._update_preview(3.21)
	check(cues.size() == 1, "Continuous listening begins feedback with the selected pattern")
	maker.queue_free()
	await process_frame


func _test_editor_live() -> void:
	var maker := ChartMaker.new()
	maker.theme = AppStyle.make_theme()
	maker.initial_path = chart_path
	maker.note_sounds.preferences_path = preferences_path
	maker.note_sounds.config = maker.note_sounds.config.duplicate()
	maker.note_sounds.config.combine_simultaneous = true
	maker.note_sounds.config.preview_enabled = true
	root.add_child(maker)
	maker.clock.player.volume_db = -70.0
	var bus := AudioServer.bus_count
	AudioServer.add_bus(bus)
	AudioServer.set_bus_name(bus, "EditorLiveSoundTest")
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 8.0
	AudioServer.add_bus_effect(bus, capture)
	# Isolate both scheduled and live editor claps from the music waveform.
	var silence := AudioStreamWAV.new()
	silence.mix_rate = 8000
	silence.format = AudioStreamWAV.FORMAT_16_BITS
	var pcm := PackedByteArray()
	pcm.resize(8 * silence.mix_rate * 2)
	pcm.fill(0)
	silence.data = pcm
	var silent_path := test_dir.path_join("silent.wav")
	check(silence.save_to_wav(silent_path) == OK, "Create silent music for the live editor mixer test")
	maker._set_audio(silent_path)
	maker.clock.player.bus = &"EditorLiveSoundTest"
	maker.note_sounds.player.bus = &"EditorLiveSoundTest"
	maker.clock.player.volume_db = 0.0
	var cues: Array[float] = []
	maker.note_sounds.played.connect(func(_source: StringName) -> void: cues.append(maker.clock.seconds()))
	maker.auto_mode_check.button_pressed = true
	maker._listen()
	var deadline := Time.get_ticks_msec() + 10000
	while maker.clock.running and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not maker.clock.running and cues.size() == 4, "AUTO editor playback produces one clap per demo and response beat")
	var expected := [2.2, 2.7, 4.2, 4.7]
	var aligned := cues.size() == expected.size()
	for index in range(mini(cues.size(), expected.size())):
		aligned = aligned and absf(cues[index] - float(expected[index])) < 0.08
	check(aligned, "Live editor claps follow the song clock's authored note times")
	check(_read_peak(capture) > 0.001, "Editor listening reaches the real audio mixer with an audible waveform")
	# Start just before the response. The manual bus must stay silent even
	# when we began in AUTO and disabled its synchronized response track.
	for start_in_auto in [false, true]:
		maker.auto_mode_check.button_pressed = start_in_auto
		maker._listen(true, 7.0)
		maker.auto_mode_check.button_pressed = false
		cues.clear()
		capture.clear_buffer()
		var after_chord := TouchChart.beat_to_seconds(maker.chart, 8.4)
		deadline = Time.get_ticks_msec() + 4000
		while maker.clock.seconds() < after_chord and Time.get_ticks_msec() < deadline:
			await process_frame
		check(cues.is_empty() and capture.get_frames_available() > 0 and _read_peak(capture) < 0.00001,
			"The mixer stays silent through an untouched manual response (started in AUTO: %s)" % start_in_auto)
		maker.playtest._press(2)
		await create_timer(0.2).timeout
		check(cues.size() == 1 and _read_peak(capture) > 0.001, "An off-beat manual tap reaches the mixer immediately (started in AUTO: %s)" % start_in_auto)
		maker._stop_preview()
	maker.queue_free()
	await process_frame
	AudioServer.remove_bus(bus)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(silent_path))


func _read_peak(capture: AudioEffectCapture) -> float:
	var peak := 0.0
	var frames := capture.get_frames_available()
	if frames > 0:
		for sample in capture.get_buffer(frames):
			peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	return peak
