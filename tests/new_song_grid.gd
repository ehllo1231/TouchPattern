extends SceneTree

var failures := 0

func _initialize() -> void:
	run.call_deferred()


func check(condition: bool, label: String) -> void:
	if not condition:
		push_error(label)
		failures += 1


# The oracle is the scheduled source sample of each beat. The detector
# receives only the rendered audio, never the schedule or the target tempo.
func fixture(changing: bool, layered: bool, immediate: bool, quiet_first: bool = false) -> Dictionary:
	var rate := 44100
	var exact := PackedFloat64Array()
	var attacks: Array[Vector2] = []
	var time := 1.82372 if changing and not layered else 0.18335
	if immediate:
		time = 0.0
	for i in range(96):
		var bpm := 117.683
		if changing:
			bpm = 103.7 if i < 32 else lerpf(115.2, 106.1, minf(1.0, (i - 32) / 40.0))
		if layered:
			bpm = 113.0 if i < 32 or i >= 64 else 136.5
		var period := 60.0 / bpm
		exact.append(roundf(time * rate) / rate)
		if i % 15 != 8:
			attacks.append(Vector2(time, 0.14 if quiet_first and i == 0 else 0.7))
		if i % 3 != 1:
			attacks.append(Vector2(time + period * 2.0 / 3.0, 0.12))
		time += period
	var data := PackedByteArray()
	data.resize(ceili((time + 0.1) * rate) * 4)
	if layered:
		for i in range(data.size() >> 2):
			var pad := roundi(2600 * sin(TAU * 349.23 * i / rate))
			data.encode_s16(i * 4, pad)
			data.encode_s16(i * 4 + 2, pad)
	for hit in attacks:
		var start := roundi(hit.x * rate)
		var frequency := 90.0 if layered and hit.y > 0.5 else 790.0
		for j in range(2400 if layered else 800):
			var sample := roundi(30000 * hit.y * exp(-j / (450.0 if layered else 150.0)) * sin(TAU * frequency * j / rate))
			var byte := (start + j) * 4
			data.encode_s16(byte, data.decode_s16(byte) + sample)
			data.encode_s16(byte + 2, data.decode_s16(byte + 2) - sample)
	var audio := AudioStreamWAV.new()
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	audio.stereo = true
	audio.mix_rate = rate
	audio.data = data
	return {"audio": audio, "times": exact}


# The same pitched backing and high-frequency subdivisions occur in both
# mixes. Only the second, recurring low drum changes the annotated pulse.
func alternating_fixture(paired: bool, delayed: bool = false) -> Dictionary:
	var rate := 16000
	var half := 60.0 / 158.8
	var first := 2.1147 if delayed else 0.241
	var exact := PackedFloat64Array()
	var data := PackedByteArray()
	data.resize(ceili((first + 96 * half) * rate) * 2)
	var noise := RandomNumberGenerator.new()
	noise.seed = 51492
	for i in range(data.size() >> 1):
		var t := float(i) / rate
		if delayed and t < first - 0.14:
			continue
		var pad := 1800 * sin(TAU * 295 * t) + 1100 * sin(TAU * 414 * t)
		data.encode_s16(i * 2, roundi(pad) + noise.randi_range(-650, 650))
	for i in 96:
		var start := roundi((first + i * half) * rate)
		if paired or i % 2 == 0:
			exact.append(float(start) / rate)
		var kick := 21000.0 if i % 2 == 0 else 0.0
		if paired and i % 2 == 1 and i % 8 != 7:
			kick = 16200.0
		for j in range(roundi(0.080 * rate)):
			var t := float(j) / rate
			var sample := kick * exp(-t / 0.021) * sin(TAU * 92 * t)
			sample += 2100 * exp(-t / 0.005) * sin(TAU * 2390 * t)
			var byte := (start + j) * 2
			data.encode_s16(byte, data.decode_s16(byte) + roundi(sample))
	var audio := AudioStreamWAV.new()
	audio.format = AudioStreamWAV.FORMAT_16_BITS
	audio.mix_rate = rate
	audio.data = data
	return {"audio": audio, "times": exact}


# Render the preview mix and its music stem from frame zero. The difference
# is the actual clap PCM, including sample-rate conversion and mixer delay.
func preview_error(maker: ChartMaker, exact: PackedFloat64Array, percentile: float = 1.0) -> float:
	maker.chart.phrases = []
	for start in range(0, exact.size(), 32):
		var notes := []
		for i in 16:
			notes.append({"beat": i, "cell": 0})
		maker.chart.phrases.append({"show_beat": start, "response_beat": start + 16, "length_beats": 16, "notes": notes})
	maker._refresh()
	maker._listen(true)
	var stream := maker.clock.player.stream as AudioStreamSynchronized
	if stream == null:
		return INF
	var mixed := stream.instantiate_playback()
	var dry := stream.get_sync_stream(0).instantiate_playback()
	mixed.start()
	dry.start()
	var rate := AudioServer.get_mix_rate()
	var last := ceili((exact[-1] + 0.2) * rate)
	var beat := 0
	var next_attack := 0
	var errors := PackedFloat64Array()
	for start in range(0, last, 4096):
		var count := mini(4096, last - start)
		var frames := mixed.mix_audio(1.0, count)
		var music := dry.mix_audio(1.0, count)
		for i in mini(frames.size(), music.size()):
			var frame := start + i
			if frame < next_attack or absf(frames[i].x - music[i].x) <= 0.001:
				continue
			if beat < exact.size():
				errors.append(absf(frame / rate - exact[beat]) * 1000.0)
			beat += 1
			next_attack = frame + ceili(0.20 * rate)
	mixed.stop()
	dry.stop()
	maker._stop_preview()
	errors.sort()
	return errors[ceili(percentile * errors.size()) - 1] if beat == exact.size() else INF


# Generate unseen tempos without any song data. The bass arrives late but
# votes on more beats than either set of treble transients. The first hat
# may be on the offbeat, which must not become beat zero.
func check_competition() -> void:
	for bpm: float in [97.3, 127.8, 143.6]:
		var bass: Array[Vector2] = []
		var broad: Array[Vector2] = []
		var hats: Array[Vector2] = []
		var period := 60.0 / bpm
		var duration := 72 * period
		var first := 0.035
		var delay := 0.086
		for i in 72:
			var quarter := first + period * i
			bass.append(Vector2(quarter + delay, 1.0))
			broad.append(Vector2(quarter, 1.0))
			if i > 0:
				hats.append(Vector2(quarter, 0.6))
			hats.append(Vector2(quarter + period * 0.5, 1.0))
		var late := {"bpm": bpm, "offset_seconds": first + delay, "bpm_changes": []}
		var edges: Array[Vector2] = []
		var high := {"peaks": hats, "edges": edges, "scale": 1.0, "rise": PackedFloat32Array()}
		var detected := BpmDetector.new()._choose_grid(late, "mix", {}, bass, broad, high, bpm, duration, {}, 112.0)
		check(absf(detected.offset_seconds - first) < 0.001, "Recover the missing first hat over a delayed bass at %s BPM" % bpm)
		check(absf(TouchChart.beat_to_seconds(detected, 71.5) - first - 71.5 * period) < 0.001, "Last offbeat stays on its numbered pulse")
		var shifts: Array[Dictionary] = [{"votes": 72, "delta": 0.0}, {"votes": 42, "delta": -delay}]
		var chosen := BpmDetector.Competition.choose_shift(shifts, late, 0.0, duration, bass, broad, hats)
		check(chosen.delta == -delay, "A single instrument cannot confirm its own delay")
		chosen = BpmDetector.Competition.choose_shift(shifts, late, 0.0, duration, bass, [], [])
		check(chosen.delta == 0.0, "The bass pulse is retained in the absence of competing attacks")


func check_eighth_phase() -> void:
	var bpm := 135.0
	var half := 30.0 / bpm
	var start := 0.028
	var bass: Array[Vector2] = []
	var broad: Array[Vector2] = []
	var hats: Array[Vector2] = []
	for i in 96:
		var time := start + i * half
		if i in [0, 2] or (i > 2 and i % 2 == 1):
			bass.append(Vector2(time, 1))
		broad.append(Vector2(time, 1.0 if i == 0 else 0.4))
		hats.append(Vector2(time, 1.0 if i == 0 else 0.4))
	var edges: Array[Vector2] = []
	var high := {"peaks": hats, "edges": edges, "scale": 1.0, "rise": PackedFloat32Array()}
	var detected := BpmDetector.new()._choose_grid({}, "mix", {}, bass, broad, high, bpm, 96 * half, {}, 112.0)
	check(absf(detected.offset_seconds - start) < 0.001, "An accented opening survives later syncopated bass")
	bass.pop_front()
	check(not BpmDetector.Competition.opening_accent(start, half, bass, broad, hats), "An isolated pickup cannot establish beat zero")

	var regular := {"bpm": bpm, "offset_seconds": start}
	var points: Array[Vector2] = []
	for i in 48:
		var drift := maxf(0, 0.060 - i * 0.003)
		points.append(Vector2(i, start + 2 * i * half + drift - (0.040 if i == 32 else 0.0)))
	var tracked := BpmDetector.NewSongGrid.from_times(points, 0.0002)
	var guide := BpmDetector.Competition.drift_guide(tracked, regular, 94 * half)
	check(guide.size() > 66, "A slow entrance and one displaced drum keep the same eighth numbering")
	if guide.size() > 66:
		check(absf(guide[0] - start - 0.060) < 0.012, "The search follows the slower opening")
		for i in range(62, 67):
			check(absf(guide[i] - start - i * half) < 0.001, "An early drum cannot displace adjacent searches")
	regular.offset_seconds += half
	check(BpmDetector.Competition.drift_guide(tracked, regular, 94 * half).is_empty(), "An incompatible pulse cannot renumber a variable grid")


func run() -> void:
	check_competition()
	check_eighth_phase()
	# A pickup between grid lines gives no acoustic evidence for beat zero.
	var points: Array[Vector2] = [Vector2(0, 0.2), Vector2(1, 0.7), Vector2(2, 1.2), Vector2(3, 1.7)]
	var pickups: Array[Vector2] = [Vector2(0.42, 1), Vector2(1.7, 1)]
	var inferred := BpmDetector.NewSongGrid._fit_intro(points, [], pickups, PackedVector2Array(), 8000.0)
	check(inferred.get("first_beat_inferred", false) and is_equal_approx(inferred.offset_seconds, 0.2), "An ambiguous intro keeps an explicitly inferred origin")
	var maker := ChartMaker.new()
	root.add_child(maker)
	maker._new_chart()
	var run_notes := [{"beat": 0.0, "cell": 0}, {"beat": 0.5, "cell": 0}, {"beat": 1.0, "cell": 0}]
	maker.chart.phrases = [{"show_beat": 0.0, "response_beat": 1.5, "length_beats": 1.5, "notes": run_notes}]
	check(maker._needs_initial_grid(), "An odd number of consecutive eighths allows a half-beat response")
	maker.chart.phrases[0].response_beat = 2.5
	check(not maker._needs_initial_grid(), "A deliberate gap before a half-beat response preserves authored timing")
	maker.auto_mode_check.button_pressed = true
	maker.note_sounds.set_enabled(true, false)
	maker.note_sounds.set_volume_percent(100.0, false)
	for variant in ["steady", "ramp", "layered", "immediate", "paired", "sparse", "delayed", "quiet_first"]:
		var alternating: bool = variant in ["paired", "sparse", "delayed"]
		var case: Dictionary
		if alternating:
			case = alternating_fixture(variant != "sparse", variant == "delayed")
		else:
			case = fixture(variant in ["ramp", "layered"], variant == "layered", variant == "immediate", variant == "quiet_first")
		var path := "user://test_new_grid_%d.wav" % OS.get_process_id()
		check(case.audio.save_to_wav(path) == OK, "Fixture can be loaded by the editor")
		maker._new_chart()
		maker._set_audio(path)
		if variant == "layered":
			maker._toggle_note(0, 0)
			maker._toggle_note(1.0, 0)
			maker._toggle_note(1.5, 0)
			check(not maker._needs_initial_grid(), "A missing half-beat preserves authored timing")
			maker._toggle_note(0.5, 0)
			check(maker._needs_initial_grid(), "A draft with consecutive eighths still gets a first beat")
		if variant == "ramp":
			# The editor requires a note before saving. Reopening the first
			# clap of a quarter-note draft must still initialize the whole grid.
			maker._toggle_note(0, 0)
			var draft_path := "user://quarter_draft_%d.json" % OS.get_process_id()
			maker._save_to(draft_path)
			check(maker._load_chart(draft_path) and maker.variable_bpm_check.button_pressed, "A saved one-clap draft opens with variable-tempo detection enabled")
			DirAccess.remove_absolute(ProjectSettings.globalize_path(draft_path))
		var original_notes: Array = maker.chart.phrases.duplicate(true)
		maker.bpm_find_button.pressed.emit()
		while maker._beat_analysis_thread != null:
			await process_frame
		check(maker.chart.phrases == original_notes, "Grid detection preserves the draft: " + variant)
		var worst := 0.0
		var errors := PackedFloat64Array()
		for i in case.times.size():
			var error := absf(TouchChart.beat_to_seconds(maker.chart, i) - case.times[i]) * 1000.0
			worst = maxf(worst, error)
			errors.append(error)
		print("New chart %s, start/last/max error %.3f / %.3f / %.3f ms, %d changes" % [variant, errors[0], errors[-1], worst, maker.chart.get("bpm_changes", []).size()])
		errors.sort()
		var percentile := 0.99 if alternating else 1.0
		var limit := 1.0
		check(errors[ceili(percentile * errors.size()) - 1] < limit, "One-click grid follows the numbered source beats: " + variant)
		var automatic := float(maker.chart.offset_seconds)
		maker.offset_align_button.pressed.emit()
		while maker._beat_analysis_thread != null:
			await process_frame
		var aligned := float(maker.chart.offset_seconds)
		print("First beat %s, auto %.3f ms, aligned %.3f ms" % [variant, (automatic - case.times[0]) * 1000, (aligned - case.times[0]) * 1000])
		check(absf(automatic - case.times[0]) <= 0.001000001 and absf(aligned - case.times[0]) <= 0.001000001, "Absolute first beat is within 1 ms: " + variant)
		maker.offset_spin.value = aligned + 0.037
		maker.offset_align_button.pressed.emit()
		while maker._beat_analysis_thread != null:
			await process_frame
		check(absf(maker.chart.offset_seconds - aligned) < 0.00051, "Fine alignment recovers the same beat from a +37 ms hint: " + variant)
		var rendered := preview_error(maker, case.times, percentile)
		print("Rendered %s P%d clap error %.3f ms" % [variant, roundi(100 * percentile), rendered])
		check(rendered < limit, "Rendered claps follow the source beats: " + variant)
		if variant == "steady":
			maker._listen(true)
			await create_timer(0.2).timeout
			maker._toggle_preview()
			var position := maker.clock.seconds()
			maker.offset_align_button.pressed.emit()
			while maker._beat_analysis_thread != null:
				await process_frame
			check(maker._preview_paused and is_equal_approx(position, maker.clock.seconds()), "An unchanged offset keeps the paused audition position")
			maker._toggle_preview()
			check(maker.clock.running, "Playback resumes after a no-op alignment")
			maker._toggle_preview()
			var beat := TouchChart.seconds_to_beat(maker.chart, maker.clock.seconds())
			var last := maker._preview_end
			var shift := 0.008
			maker._apply_alignment(maker.chart.offset_seconds + shift)
			check(maker._preview_paused and maker._preview_continuous and is_equal_approx(beat, TouchChart.seconds_to_beat(maker.chart, maker.clock.seconds())), "An offset correction keeps the paused musical beat")
			check(is_equal_approx(maker._preview_end, last + shift), "The corrected continuous preview keeps its end beat")
			maker._toggle_preview()
			check(maker.clock.running and not maker._preview_notes_changed, "The corrected clap stream resumes")
			maker._new_chart()
			maker._toggle_note(0.0, 0)
			maker._toggle_note(0.5, 0)
			maker.variable_bpm_check.button_pressed = false
			maker.bpm_find_button.pressed.emit()
			while maker._beat_analysis_thread != null:
				await process_frame
			check(maker.chart.offset_seconds == 0.0 and not maker.chart.has("bpm_changes"), "Explicit fixed-tempo mode only changes BPM")
			maker.variable_bpm_check.button_pressed = true
			check(maker._needs_initial_grid(), "A fixed-tempo estimate on a draft is not an authored origin")
			maker.bpm_find_button.pressed.emit()
			while maker._beat_analysis_thread != null:
				await process_frame
			check(absf(maker.chart.offset_seconds - automatic) < 0.00051, "Returning to variable mode recovers the same origin")
			maker._new_chart()
			maker._toggle_note(0.0, 0)
			maker._toggle_note(0.5, 0)
			maker.bpm_spin.value = 121
			check(not maker._needs_initial_grid(), "Explicit manual tempo retains the author's timing")
			maker._new_chart()
			maker.bpm_find_button.pressed.emit()
			maker._toggle_note(0, 0)
			while maker._beat_analysis_thread != null:
				await process_frame
			check(maker.chart.offset_seconds == 0.0 and maker.chart.bpm == 112.0 and maker.chart.phrases[0].notes.size() == 1, "A note added during analysis supersedes blank-chart timing")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	maker.queue_free()
	await process_frame
	# The audio thread releases the last stopped preview on subsequent mixes.
	await create_timer(0.5).timeout
	quit(1 if failures else 0)
