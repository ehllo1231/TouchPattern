class_name BpmDetector
extends RefCounted

# Offline decoding uses Godot's own WAV/OGG/MP3 decoders; no audio is played.
const GradualTempo = preload("res://scripts/core/gradual_tempo.gd")
const TreblePulseGrid = preload("res://scripts/core/treble_pulse_grid.gd")
const NewSongGrid = preload("res://scripts/core/new_song_grid.gd")
const SAMPLE_RATE := 8000.0
const HOP := 32
const BASS_HOP := 16
const BassPulseGrid = preload("res://scripts/core/bass_pulse_grid.gd")
const Competition = preload("res://scripts/core/pulse_competition.gd")
const ENVELOPE_RATE := SAMPLE_RATE / HOP
const MIN_SECONDS := 8.0
const MIN_BPM := TouchChart.MIN_BPM
const MAX_BPM := TouchChart.MAX_BPM
const MAX_OFFSET_SHIFT := 0.120

var _mutex := Mutex.new()
var _cancelled := false
var _progress := 0
var _fixed_progress_end := 100


func cancel() -> void:
	_mutex.lock()
	_cancelled = true
	_mutex.unlock()


func progress() -> int:
	_mutex.lock()
	var value := _progress
	_mutex.unlock()
	return value


func _report(value: int) -> bool:
	_mutex.lock()
	_progress = 0 if value == 0 else maxi(_progress, value)
	var active := not _cancelled
	_mutex.unlock()
	return active


# The full mix can hide a steady hi-hat or snare under sustained bass.
# Require an independent pulse in the treble before accepting this fallback.
func _treble_fallback(audio: AudioStream, hint: float, original: Dictionary, variable: bool, current: Dictionary = {}, phase: float = 0.0) -> Dictionary:
	if original.get("error") == "cancelled":
		return original
	var sampled := TreblePulseGrid.measure(audio, _report)
	if sampled.is_empty():
		return original
	if sampled.has("error"):
		return sampled
	var peaks: Array[Vector2] = sampled.peaks
	var accents: Array[Vector2] = []
	for peak in peaks:
		accents.append(Vector2(peak.x, peak.y * peak.y))
	var fixed := _fixed_tempo(sampled.envelope, accents, audio.get_length(), hint)
	if not fixed.has("bpm"):
		return fixed if fixed.error == "cancelled" else original
	var timing := TreblePulseGrid.track(sampled.edges, fixed.bpm, audio.get_length(), current, peaks, phase)
	if timing.is_empty():
		timing = TreblePulseGrid.track_drift(peaks, fixed.bpm, audio.get_length(), _report.bind(99), current, phase)
	if not _report(100):
		return {"error": "cancelled"}
	if timing.is_empty():
		return original
	if variable:
		return timing
	fixed.grid_drifts = _grid_drifts(accents, 60.0 / float(fixed.bpm))
	return fixed


func analyze(audio: AudioStream, preferred_bpm: float = 120.0) -> Dictionary:
	var sampled := _read_envelope(audio)
	if not str(sampled.error).is_empty():
		return sampled
	var envelope: PackedFloat32Array = sampled.envelope
	var peaks := _onsets(envelope, sampled.time_scale)
	var result := _fixed_tempo(envelope, peaks, audio.get_length(), preferred_bpm)
	if not result.has("bpm"):
		return _treble_fallback(audio, preferred_bpm, result, false)
	result.grid_drifts = _grid_drifts(peaks, 60.0 / float(result.bpm))
	return result


# A blank chart has no beat-zero anchor. Estimate both the period and
# the phase without consulting song metadata or any authored chart.
func analyze_new_song(audio: AudioStream, preferred_bpm: float) -> Dictionary:
	var sampled := _read_envelope(audio, INF, true)
	if not str(sampled.error).is_empty():
		return sampled
	return _measure_grid(audio, preferred_bpm, sampled)


func _measure_grid(audio: AudioStream, preferred_bpm: float, sampled: Dictionary, current: Dictionary = {}, phase: float = 0.0, treble: Dictionary = {}) -> Dictionary:
	var peaks := _onsets(sampled.envelope, sampled.time_scale)
	var first := float(sampled.envelope[0])
	if first >= 0.025 and first > sampled.envelope[1] and (peaks.is_empty() or peaks[0].x > 0.06):
		peaks.push_front(Vector2(0.0, first * first))
	_fixed_progress_end = 77
	var coarse := _fixed_tempo(sampled.envelope, peaks, audio.get_length(), preferred_bpm)
	_fixed_progress_end = 100
	if coarse.get("error") == "cancelled":
		return coarse
	var sample_rate := SAMPLE_RATE / float(sampled.time_scale)
	if coarse.has("bpm"):
		var precise := NewSongGrid.isolated_grid(peaks, sampled.samples, sample_rate, coarse.bpm)
		if not precise.is_empty():
			return precise if _report(100) else {"error": "cancelled"}
	var secondary: Array[Vector2] = []
	var bass := _bass_attacks(sampled.bass, sampled.time_scale, secondary)
	var initial := coarse
	var info := {}
	var wide := {}
	if coarse.has("bpm"):
		wide = NewSongGrid.track(peaks, coarse.bpm, audio.get_length(), _report.bind(78))
		if wide.get("error") == "cancelled":
			return wide
		initial = _low_grid(audio, preferred_bpm, coarse, peaks, bass, secondary, sampled.samples, sample_rate, wide, info)
		if initial.get("error") == "cancelled":
			return initial
		# A single sample clock confirmed by individual waveform edges is
		# more precise than the energy windows used to find other candidates.
		if info.get("steady", false):
			return initial if _report(100) else {"error": "cancelled"}
	sampled.erase("samples")
	var high := treble if not treble.is_empty() else TreblePulseGrid.measure(audio, _report)
	if high.has("error"):
		return high
	var treble_bpm := 0.0
	if high.has("peaks"):
		var accents: Array[Vector2] = []
		for peak: Vector2 in high.peaks:
			accents.append(Vector2(peak.x, peak.y * peak.y))
		_fixed_progress_end = 95
		var fast := _fixed_tempo(high.envelope, accents, audio.get_length(), preferred_bpm)
		_fixed_progress_end = 100
		if fast.get("error") == "cancelled":
			return fast
		treble_bpm = fast.get("bpm", coarse.get("bpm", 0.0))
	var kind: String = "drums" if info.get("repeated", false) else info.get("source", "bass")
	var timing := _choose_grid(initial, kind, wide, bass, peaks, high, treble_bpm, audio.get_length(), sampled, clampf(preferred_bpm, MIN_BPM, MAX_BPM), info)
	if current.is_empty() or timing.get("bpm_changes", []).is_empty():
		return timing
	return _fit_chart_grid(timing, current, phase, audio.get_length(), bass, peaks, high, info.get("winner") == "bass")


func _fit_chart_grid(timing: Dictionary, current: Dictionary, phase: float, duration: float, bass: Array[Vector2], peaks: Array[Vector2], high: Dictionary, check_drums: bool) -> Dictionary:
	var measured := NewSongGrid.on_chart(timing, current, phase)
	if measured.is_empty() or measured.offset_seconds >= duration or absf(measured.offset_seconds) > 600.0:
		return {}
	# Only move an authored origin within the fine-alignment window. Do not
	# accept an octave change or an unrelated pulse just because it is dense.
	var period := 60.0 / float(current.bpm)
	var mean_period := (duration - float(measured.offset_seconds)) / TouchChart.seconds_to_beat(measured, duration)
	if absf(measured.offset_seconds - current.offset_seconds) > minf(MAX_OFFSET_SHIFT, period * 0.20) or absf(mean_period / period - 1.0) > 0.20:
		return {}
	if check_drums:
		measured = Competition.check_bass_timing(measured, current, high, duration, phase)
	var upper: Array[Vector2] = []
	if high.has("peaks"):
		upper = high.peaks
	var old_score := Competition.score(current, duration, bass, peaks, upper, phase)
	var new_score := Competition.score(measured, duration, bass, peaks, upper, phase)
	if not is_finite(new_score) or new_score <= old_score + 0.01:
		return {}
	measured.measured_grid = true
	return measured


func _low_grid(audio: AudioStream, preferred_bpm: float, fixed: Dictionary, peaks: Array[Vector2], bass: Array[Vector2], secondary: Array[Vector2], samples: PackedVector2Array, sample_rate: float, wide: Dictionary, info: Dictionary) -> Dictionary:
	var grid := NewSongGrid.track(bass, fixed.bpm, audio.get_length(), _report.bind(77))
	if grid.is_empty():
		grid = wide
		info.source = "mix"
	if grid.get("error") == "cancelled":
		return grid
	# A phase path at one reference tempo can follow small fluctuations.
	# Try coordinates from a section map for more substantial tempo changes.
	var sections := _accent_map(_accents(peaks, 0.85), 0.0)
	if sections.is_empty():
		sections = _section_map(peaks, audio.get_length(), preferred_bpm, 0.0, fixed)
	if sections.get("error") == "cancelled":
		return sections
	var reference_period := 60.0 / float(fixed.bpm)
	for change in sections.get("bpm_changes", []):
		if absf(float(change.bpm) / float(sections.bpm) - 1.0) < 0.04:
			continue
		sections.offset_seconds = 0.0
		var warped: Array[Vector2] = []
		var evidence := bass if bass.size() >= 12 else peaks
		for peak in evidence:
			warped.append(Vector2(TouchChart.seconds_to_beat(sections, peak.x) * reference_period, peak.y))
		var length := TouchChart.seconds_to_beat(sections, audio.get_length()) * reference_period
		var variable := NewSongGrid.track(warped, fixed.bpm, length, _report.bind(80), sections)
		if variable.get("error") == "cancelled":
			return variable
		if not variable.is_empty() and (grid.is_empty() or _pulse_support(evidence, variable.timing, 0.0, audio.get_length()) > _pulse_support(evidence, grid.timing, 0.0, audio.get_length()) + 0.05):
			grid = variable
			info.source = "bass" if bass.size() >= 12 else "mix"
		break
	if not _report(80):
		return {"error": "cancelled"}
	var result := fixed
	if not grid.is_empty():
		var preferred := clampf(preferred_bpm, MIN_BPM, MAX_BPM)
		var octave_prior := 0.0
		if fixed.bpm * 2.0 <= MAX_BPM:
			octave_prior = _tempo_prior(fixed.bpm * 2.0, preferred) / _tempo_prior(fixed.bpm, preferred)
		result = NewSongGrid.refine(grid, bass, peaks, octave_prior, samples, sample_rate, secondary, _report.bind(80), info)
	return result if _report(80) else {"error": "cancelled"}


# Every candidate is judged on the same three sets of observations. In
# particular, fitting hundreds of low-frequency peaks does not make them
# the correct clock for a syncopated bass part.
func _choose_grid(initial: Dictionary, kind: String, wide: Dictionary, bass: Array[Vector2], peaks: Array[Vector2], high: Dictionary, high_bpm: float, duration: float, sampled: Dictionary, preferred: float, selection: Dictionary = {}) -> Dictionary:
	var candidates := {}
	if initial.has("offset_seconds"):
		candidates[kind] = initial
	if not wide.is_empty():
		candidates["broadband"] = wide.timing
	var treble: Array[Vector2] = []
	var info := {}
	if high.has("peaks"):
		treble = high.peaks
	if high_bpm > 0 and not treble.is_empty():
		var regular := Competition.regular(treble, high_bpm, duration)
		if not regular.is_empty():
			# The first audible hat may itself be an offbeat. Let the other
			# instruments decide which half of the train is the quarter.
			var other := regular.duplicate()
			var half := 30.0 / float(regular.bpm)
			other.offset_seconds += -half if regular.offset_seconds >= half else half
			var first_score := Competition.score(regular, duration, bass, peaks, treble)
			var other_score := Competition.score(other, duration, bass, peaks, treble)
			var chosen := other if other_score > first_score else regular
			var earlier := regular if regular.offset_seconds < other.offset_seconds else other
			if chosen.offset_seconds > earlier.offset_seconds and Competition.opening_accent(earlier.offset_seconds, half, bass, peaks, treble):
				chosen = earlier
			candidates["regular"] = chosen
		var tracked := TreblePulseGrid.track(high.edges, high_bpm, duration, {}, treble, 0.0, info)
		if tracked.is_empty():
			tracked = TreblePulseGrid.track_drift(treble, high_bpm, duration, _report.bind(96))
		if tracked.has("bpm"):
			candidates["treble"] = tracked
	# Extra subdivisions alone always improve peak-to-grid distances.
	# Use the author's hint to break half/double-time ambiguities.
	var rates := {}
	for name: String in candidates:
		var timing: Dictionary = candidates[name]
		var span := duration - float(timing.offset_seconds)
		if span > 0.0:
			rates[name] = TouchChart.seconds_to_beat(timing, duration) * 60.0 / span
	var winner := ""
	var best := -INF
	# Only compare slot coverage when a continuous eighth-note train
	# is independently audible. Sparse hats need not define the beat.
	var continuous := candidates.has("regular") and Competition.eighth_coverage(candidates.regular, duration, treble) >= 0.90
	for name: String in rates:
		if not _report(96):
			return {"error": "cancelled"}
		var quality := Competition.score(candidates[name], duration, bass, peaks, treble)
		if continuous:
			quality += 0.15 * Competition.eighth_coverage(candidates[name], duration, treble)
		for rate: float in rates.values():
			if absf(rates[name] / rate - 2.0) < 0.1 or absf(rates[name] / rate - 0.5) < 0.025:
				quality *= 0.7 + 0.3 * _tempo_prior(rates[name], preferred)
				break
		if quality > best:
			winner = name
			best = quality
	if winner.is_empty():
		return initial
	selection.winner = winner
	var selected: Dictionary = candidates[winner]
	var refined := {}
	match winner:
		"regular", "treble":
			var locked := int(info.get("locked_until", -1)) if winner == "treble" else -1
			var guide := PackedFloat64Array()
			if winner == "treble" and locked < 0 and candidates.has("regular"):
				guide = Competition.drift_guide(selected, candidates.regular, duration)
			refined = Competition.subdivide(selected, high, duration, _report.bind(98), false, locked, guide)
		"drums":
			if not treble.is_empty():
				refined = Competition.subdivide(selected, high, duration, _report.bind(98), true)
		"bass":
			refined = BassPulseGrid.refine(selected, sampled.bass, sampled.time_scale, _report.bind(98))
	if not _report(100):
		return {"error": "cancelled"}
	return selected if refined.is_empty() else refined


func _bass_attacks(level: PackedFloat32Array, time_scale: float = 1.0, secondary: Array[Vector2] = []) -> Array[Vector2]:
	return BassPulseGrid.attacks(level, time_scale, secondary)


# Compare the phase of the pulse in successive windows. A constant offset
# rotates every window equally, even when beat zero is far from the first kick.
func _grid_drifts(peaks: Array[Vector2], period: float) -> bool:
	if peaks.is_empty():
		return false
	var window := 8.0 * period
	var start := peaks[0].x
	var reference := NAN
	var previous := NAN
	while start + window <= peaks[-1].x:
		var local := _peak_range(peaks, start, start + window)
		start += window
		var phase := Vector2.ZERO
		var weight := 0.0
		for peak in local:
			phase += Vector2.from_angle(peak.x * TAU / period) * peak.y
			weight += peak.y
		if local.size() < 6 or phase.length() < weight * 0.35:
			previous = NAN
			continue
		var angle := phase.angle()
		if is_finite(previous) and absf(angle_difference(previous, angle)) < TAU * 0.10:
			var midpoint := previous + angle_difference(previous, angle) * 0.5
			if not is_finite(reference):
				reference = midpoint
			elif absf(angle_difference(reference, midpoint)) * period / TAU > 0.020:
				return true
		previous = angle
	return false


func _report_fixed(value: int) -> bool:
	return _report(60 + roundi((value - 60) * (_fixed_progress_end - 60) / 40.0))


func _fixed_tempo(envelope: PackedFloat32Array, peaks: Array[Vector2], duration: float, preferred_bpm: float) -> Dictionary:
	if peaks.size() < 8:
		return {"error": "규칙적인 박자를 찾지 못했어요. BPM을 직접 입력해 주세요."}
	preferred_bpm = clampf(preferred_bpm, MIN_BPM, MAX_BPM)
	var candidates := _tempo_candidates(envelope, preferred_bpm)
	if candidates.is_empty():
		return {"error": "BPM을 찾지 못했어요. BPM을 직접 입력해 주세요."}
	var best_bpm := 0.0
	var best_score := 0.0
	for index in range(candidates.size()):
		if not _report_fixed(80 + int(18.0 * index / candidates.size())):
			return {"error": "cancelled"}
		var center: float = candidates[index].bpm
		var radius := maxf(2.0, center * 0.025)
		var bpm := maxf(MIN_BPM, center - radius)
		var search_step := clampf(center * center / (240.0 * duration), 0.001, 0.05)
		var attempts := 0
		while bpm <= minf(MAX_BPM, center + radius):
			if attempts % 16 == 0 and not _report_fixed(80 + int(18.0 * index / candidates.size())):
				return {"error": "cancelled"}
			var score := _periodicity(peaks, bpm) * float(candidates[index].score) * _tempo_prior(bpm, preferred_bpm)
			if score > best_score:
				best_score = score
				best_bpm = bpm
			bpm += search_step
			attempts += 1
	if best_score < 0.015:
		return {"error": "박자가 불분명해서 BPM을 결정할 수 없어요. BPM을 직접 입력해 주세요."}
	# A whole-song phase fit avoids rounding to an integer autocorrelation lag.
	var refined := best_bpm
	var fine_score := _periodicity(peaks, best_bpm)
	for step in range(-60, 61):
		if step % 16 == 0 and not _report_fixed(98):
			return {"error": "cancelled"}
		var bpm := best_bpm + step * 0.001
		if bpm < MIN_BPM or bpm > MAX_BPM:
			continue
		var score := _periodicity(peaks, bpm)
		if score > fine_score:
			fine_score = score
			refined = bpm
	refined = _fit_beats(peaks, refined)
	if not _report_fixed(100):
		return {"error": "cancelled"}
	return {"error": "", "bpm": snappedf(clampf(refined, MIN_BPM, MAX_BPM), 0.001)}


# Track repeated local tempos, then fit their junctions on one continuous beat grid.
func analyze_changes(audio: AudioStream, preferred_bpm: float, offset: float, changes: Array = [], phase: float = 0.0) -> Dictionary:
	if not is_finite(offset) or not is_finite(preferred_bpm) or preferred_bpm < MIN_BPM or preferred_bpm > MAX_BPM:
		return {"error": "BPM과 첫 박자 오프셋을 확인해 주세요."}
	# Recheck an existing subdivision map against the offbeats before
	# replacing it with a new section fit based solely on quarters.
	var subdivisions := changes.any(func(c: Dictionary) -> bool: return not is_equal_approx(c.beat - phase, roundf(c.beat - phase)))
	var sampled := _read_envelope(audio, INF, subdivisions or changes.is_empty())
	if not str(sampled.error).is_empty():
		return sampled
	var peaks := _onsets(sampled.envelope, sampled.time_scale)
	var current := {"bpm": preferred_bpm, "offset_seconds": offset, "bpm_changes": changes}
	# A populated fixed-tempo chart can have local timing errors too small
	# for a section fit. Give it the same attack analysis as a blank draft.
	# Preserve clear step changes, including intentional half/double time.
	if changes.is_empty() and _accent_map(_accents(peaks, 0.85), TouchChart.beat_to_seconds(current, phase)).is_empty():
		var measured := _measure_grid(audio, preferred_bpm, sampled, current, phase)
		if measured.get("measured_grid", false) or measured.get("error") == "cancelled":
			return measured
	sampled.erase("samples")
	var duration := audio.get_length()
	# Fit the recurring pulse in its own beat coordinates. A pattern can
	# start at e.g. 3.5 and have notes every whole beat from there.
	var result := _analyze_map(audio, sampled.envelope, peaks, current, phase)
	if not str(result.error).is_empty() or result.get("kept_timing", false):
		return result
	# The treble fit has already restored the authored origin.
	if not result.has("offset_seconds"):
		for change in result.bpm_changes:
			change.beat += phase
	elif not subdivisions:
		return result
	if not changes.is_empty():
		var candidate := {"bpm": result.bpm, "offset_seconds": offset, "bpm_changes": result.bpm_changes}
		var old_support := _pulse_support(peaks, current, phase, duration)
		var new_support := _pulse_support(peaks, candidate, phase, duration)
		if not _report(100):
			return {"error": "cancelled"}
		if subdivisions and old_support < new_support:
			var high := TreblePulseGrid.measure(audio, _report)
			if high.has("error"):
				return high
			var bass := _bass_attacks(sampled.bass, sampled.time_scale)
			var treble: Array[Vector2] = []
			if high.has("peaks"):
				treble = high.peaks
			old_support = Competition.score(current, duration, bass, peaks, treble, phase)
			new_support = Competition.score(candidate, duration, bass, peaks, treble, phase)
		if old_support >= new_support:
			return {"error": "", "bpm": preferred_bpm, "bpm_changes": changes, "kept_timing": true}
	return result


# Each audible beat votes once. Compare actual timing, including the
# accumulated time at section boundaries, rather than comparing BPM values.
func _pulse_support(peaks: Array[Vector2], timing: Dictionary, phase: float, duration: float) -> float:
	var beat := ceilf(TouchChart.seconds_to_beat(timing, 0.0) - phase) + phase
	var last := TouchChart.seconds_to_beat(timing, duration)
	var support := 0.0
	var count := 0
	while beat <= last:
		if count % 32 == 0 and not _report(99):
			return 0.0
		var time := TouchChart.beat_to_seconds(timing, beat)
		var radius := minf(0.12, (TouchChart.beat_to_seconds(timing, beat + 1.0) - time) * 0.25)
		var strongest := 0.0
		var match_strength := 0.0
		for peak in _peak_range(peaks, time - radius, time + radius):
			strongest = maxf(strongest, peak.y)
			match_strength = maxf(match_strength, peak.y / (1.0 + ((peak.x - time) / 0.016) ** 2))
		if strongest > 0.0:
			support += match_strength / strongest
		count += 1
		beat += 1.0
	return support / maxi(1, count)


func _analyze_map(audio: AudioStream, envelope: PackedFloat32Array, peaks: Array[Vector2], current: Dictionary, phase: float) -> Dictionary:
	var duration := audio.get_length()
	var preferred_bpm := float(current.bpm)
	var offset := TouchChart.beat_to_seconds(current, phase)
	var audible := _peak_range(peaks, maxf(0.0, offset - MAX_OFFSET_SHIFT), duration)
	var accents := _accents(audible, 0.85)
	var stepped := _accent_map(accents, offset)
	if not accents.is_empty() and audible[-1].x - accents[-1] < 2.0 and accents[0] - audible[0].x < 2.0:
		var gradual := GradualTempo.from_accents(accents, offset)
		# Keep exact step positions if a succession of small jumps also looks
		# gradual. Compare both fits to the attacks before choosing the curve.
		if not gradual.is_empty() and (stepped.is_empty() or _accent_error(gradual, accents, offset) + 0.008 < _accent_error(stepped, accents, offset)):
			return gradual if _report(100) else {"error": "cancelled"}
	if stepped.is_empty():
		_fixed_progress_end = 77
		var fixed := _fixed_tempo(envelope, peaks, duration, preferred_bpm)
		_fixed_progress_end = 100
		# A hint close to the average BPM can pass the fixed-tempo search
		# even when few broadband attacks support that phase. Check the
		# percussion before extending that average through a drifting outro.
		if not fixed.has("bpm") or _periodicity(peaks, fixed.bpm) < 0.04:
			var treble := _treble_fallback(audio, preferred_bpm, fixed, true, current, phase)
			if treble.has("bpm_changes") or treble.get("error") == "cancelled":
				return treble
		stepped = _section_map(peaks, duration, preferred_bpm, offset, fixed)
	if stepped.get("error") == "cancelled":
		return stepped
	var timing := {"bpm": stepped.get("bpm", preferred_bpm), "bpm_changes": stepped.get("bpm_changes", []), "offset_seconds": offset}
	var refined := GradualTempo.refine(peaks, timing, duration, _report)
	if not _report(100):
		return {"error": "cancelled"}
	return stepped if refined.is_empty() else refined


func _section_map(peaks: Array[Vector2], duration: float, preferred_bpm: float, offset: float, fixed: Dictionary) -> Dictionary:
	if fixed.error == "cancelled":
		return fixed
	var reference := float(fixed.get("bpm", preferred_bpm))
	var start := maxf(0.0, offset)
	var window := minf(duration - start, clampf(6.0 * 60.0 / reference, 3.0, 14.0))
	if peaks.size() < 6 or window < 3.0:
		return {"error": "구간 BPM을 찾을 만큼 반복되는 박자가 부족해요."}
	var windows := 1 + ceili((duration - start - window) / (window * 0.25))
	var runs: Array[Dictionary] = []
	var hint := reference
	for i in range(windows):
		if not _report(77 + int(15.0 * i / windows)):
			return {"error": "cancelled"}
		var left := start + (duration - start - window) * i / maxi(1, windows - 1)
		var local := _peak_range(peaks, left, left + window)
		var center := left + window * 0.5
		var bpm := _local_tempo(local, hint)
		if bpm == 0.0:
			continue
		if runs.is_empty() or not _similar_tempo(bpm, runs[-1].bpm) or center - float(runs[-1].last) > window * 0.6:
			runs.append({"first": center, "last": center, "bpm": bpm, "count": 1})
		else:
			var run := runs[-1]
			run.count += 1
			run.last = center
			run.bpm += (bpm - float(run.bpm)) / int(run.count)
			hint = run.bpm
	var sections: Array[Dictionary] = []
	for run in runs:
		if run.count < mini(2, windows):
			continue
		# A different drum pattern can suggest another local tempo while staying
		# locked to the same pulse. Require independent evidence for a new grid.
		var evidence := _peak_range(peaks, run.first - window * 0.4, run.last + window * 0.4)
		var candidate := _fit_beats(evidence, run.bpm)
		var clear_pulse := _similar_tempo(_accent_tempo(evidence), candidate)
		if not clear_pulse and run.last - run.first >= window:
			var interior := _peak_range(peaks, run.first, run.last)
			clear_pulse = _similar_tempo(_accent_tempo(interior), candidate)
		if run.count < mini(3, windows) and not clear_pulse:
			continue
		var strength := _periodicity(evidence, candidate)
		var reference_strength := _periodicity(evidence, reference)
		var ratio := candidate / reference
		var harmonic := maxf(ratio, 1.0 / ratio)
		var same_subdivision := roundi(harmonic) >= 2 and absf(harmonic - roundf(harmonic)) < 0.025
		if not clear_pulse and fixed.has("bpm") and (strength < 0.22 or reference_strength >= strength * 0.65 or same_subdivision):
			run.bpm = reference
		else:
			run.bpm = candidate
		if not sections.is_empty() and _similar_tempo(run.bpm, sections[-1].bpm):
			sections[-1].last = run.last
		else:
			sections.append(run)
	if sections.is_empty():
		return {"error": "일정하게 이어지는 BPM 구간을 찾지 못했어요."}
	if sections.size() == 1 and fixed.has("bpm") and _similar_tempo(sections[0].bpm, reference):
		if not _report(97):
			return {"error": "cancelled"}
		return {"error": "", "bpm": reference, "bpm_changes": []}
	for i in range(sections.size()):
		if not _report(92 + int(3.0 * i / sections.size())):
			return {"error": "cancelled"}
		var section := sections[i]
		var first := start if i == 0 else float(section.first) - window * 0.20
		var last := duration if i == sections.size() - 1 else float(section.last) + window * 0.20
		var local := _peak_range(peaks, first, last)
		section.bpm = snappedf(clampf(_fit_beats(local, section.bpm), MIN_BPM, MAX_BPM), 0.001)
	var changes: Array[Dictionary] = []
	var first_bpm := float(sections[0].bpm)
	var period := 60.0 / first_bpm
	var initial := _peak_range(peaks, sections[0].first - window * 0.5, sections[0].last + window * 0.2)
	var anchor_time := offset + _phase_error(initial, offset, period)
	var anchor_beat := 0.0
	for i in range(1, sections.size()):
		if not _report(95 + int(2.0 * i / sections.size())):
			return {"error": "cancelled"}
		var left := float(sections[i - 1].last) - window * 0.5
		var right := float(sections[i].first) + window * 0.5
		if right - left > window * 4.0:
			return {"error": "박자가 불분명한 구간이 길어 변속 위치를 결정하기 어려워요."}
		var next_period := 60.0 / float(sections[i].bpm)
		var nearby := _peak_range(peaks, left - window, right + window)
		var beat := _change_beat(nearby, left, right, anchor_time, anchor_beat, period, next_period)
		if beat <= anchor_beat:
			return {"error": "변속 시작 박을 결정할 수 없어요. 첫 박자 위치를 확인해 주세요."}
		anchor_time += (beat - anchor_beat) * period
		anchor_beat = beat
		period = next_period
		changes.append({"beat": beat, "bpm": sections[i].bpm})
	if not _report(97):
		return {"error": "cancelled"}
	return {"error": "", "bpm": first_bpm, "bpm_changes": changes}


func _peak_range(peaks: Array[Vector2], start: float, end: float) -> Array[Vector2]:
	return peaks.slice(peaks.bsearch(Vector2(start, -INF)), peaks.bsearch(Vector2(end, -INF)))


func _similar_tempo(a: float, b: float) -> bool:
	return absf(a - b) <= maxf(0.7, b * 0.01)


func _phase_error(peaks: Array[Vector2], anchor: float, period: float) -> float:
	var phase := Vector2.ZERO
	for peak in peaks:
		phase += Vector2.from_angle((peak.x - anchor) * TAU / period) * peak.y
	return phase.angle() * period / TAU


# Regular, strongly accented intervals distinguish a real double/half tempo
# from a busier subdivision. Mixed rhythms fall back to the phase fit below.
func _accents(peaks: Array[Vector2], minimum_share: float = 0.0) -> PackedFloat64Array:
	var strongest := 0.0
	for peak in peaks:
		strongest = maxf(strongest, peak.y)
	var times := PackedFloat64Array()
	var total := 0.0
	var selected := 0.0
	for peak in peaks:
		total += peak.y
		if peak.y >= strongest * 0.16:
			times.append(peak.x)
			selected += peak.y
	return times if selected >= total * minimum_share else PackedFloat64Array()


func _accent_error(result: Dictionary, times: PackedFloat64Array, offset: float) -> float:
	var timing := {"bpm": result.bpm, "offset_seconds": offset, "bpm_changes": result.bpm_changes}
	var first := roundi(TouchChart.seconds_to_beat(timing, times[0]))
	var elapsed := 0.0
	var period := 60.0 / float(result.bpm)
	var changes: Array = result.bpm_changes
	var section := 0
	var worst := 0.0
	for i in range(times.size() - 1):
		var beat := first + i
		while section < changes.size() and float(changes[section].beat) <= beat:
			period = 60.0 / float(changes[section].bpm)
			section += 1
		elapsed += period
		worst = maxf(worst, absf(elapsed - (times[i + 1] - times[0])))
	return worst


# For an unbroken train of clear attacks, adjacent intervals locate even a
# short tempo change more precisely than overlapping analysis windows.
func _accent_map(times: PackedFloat64Array, offset: float) -> Dictionary:
	if times.size() < 9:
		return {}
	var starts: Array[int] = [0]
	for i in range(1, times.size() - 1):
		var start := starts[-1]
		var period := (times[i] - times[start]) / (i - start)
		if absf(times[i + 1] - times[i] - period) > maxf(0.006, period * 0.02):
			if i - start < 4:
				return {}
			starts.append(i)
	if starts.size() < 2 or times.size() - 1 - starts[-1] < 4:
		return {}
	var initial_bpm := 0.0
	var first_beat := 0
	var changes: Array[Dictionary] = []
	for index in range(starts.size()):
		var start := starts[index]
		var end := starts[index + 1] if index + 1 < starts.size() else times.size() - 1
		# Least-squares period over every attack in this run.
		var count := end - start + 1
		var midpoint := (count - 1) * 0.5
		var covariance := 0.0
		for i in range(count):
			covariance += (i - midpoint) * (times[start + i] - times[start])
		var period := covariance / (count * (float(count) * count - 1.0) / 12.0)
		var bpm := 60.0 / period
		if bpm < MIN_BPM - 0.05 or bpm > MAX_BPM + 0.05:
			return {}
		bpm = snappedf(clampf(bpm, MIN_BPM, MAX_BPM), 0.001)
		if index == 0:
			initial_bpm = bpm
			first_beat = roundi((times[0] - offset) / period)
		else:
			changes.append({"beat": first_beat + start, "bpm": bpm})
	return {"error": "", "bpm": initial_bpm, "bpm_changes": changes}


func _accent_tempo(peaks: Array[Vector2]) -> float:
	var times := _accents(peaks)
	if times.size() < 4:
		return 0.0
	var gaps := PackedFloat64Array()
	for i in range(1, times.size()):
		gaps.append(times[i] - times[i - 1])
	gaps.sort()
	var median := gaps[gaps.size() >> 1]
	var sum := 0.0
	var count := 0
	for gap in gaps:
		if absf(gap - median) <= median * 0.025:
			sum += gap
			count += 1
	if count < gaps.size() * 0.85:
		return 0.0
	var bpm := 60.0 * count / sum
	return clampf(bpm, MIN_BPM, MAX_BPM) if bpm >= MIN_BPM - 0.1 and bpm <= MAX_BPM + 0.1 else 0.0


func _local_tempo(peaks: Array[Vector2], hint: float) -> float:
	var accent_bpm := _accent_tempo(peaks)
	if accent_bpm > 0.0:
		return accent_bpm
	if peaks.size() < 5:
		return 0.0
	# Cap unusually loud attacks so that one drum fill cannot set the whole window.
	var weight := 0.0
	for peak in peaks:
		weight += peak.y
	var cap := weight * 4.0 / peaks.size()
	var accent_threshold := weight * 0.25 / peaks.size()
	for i in range(peaks.size()):
		peaks[i].y = minf(peaks[i].y, cap)
	var best_bpm := 0.0
	var best_score := 0.18
	var duration := float(peaks[-1].x - peaks[0].x)
	for candidate in range(int(MIN_BPM), int(MAX_BPM) + 1):
		var period := 60.0 / candidate
		var phase := _phase_error(peaks, peaks[0].x, period) + peaks[0].x
		var support := 0.0
		var total := 0.0
		var matches := 0
		for peak in peaks:
			var distance := absf(wrapf((peak.x - phase) / period + 0.5, 0.0, 1.0) - 0.5)
			total += peak.y
			if distance < 0.13:
				support += peak.y * (1.0 - distance / 0.13)
				if peak.y >= accent_threshold:
					matches += 1
		var coverage := minf(1.0, matches / (1.0 + duration / period))
		var score := support / maxf(total, 0.0000001) * coverage * (0.48 + 0.52 * _tempo_prior(candidate, hint))
		if matches >= 4 and score > best_score:
			best_score = score
			best_bpm = candidate
	return _fit_beats(peaks, best_bpm) if best_bpm > 0.0 else 0.0


func _change_beat(peaks: Array[Vector2], left: float, right: float, anchor: float, beat: float, period: float, next_period: float) -> float:
	# When several attacks on either side give the two distinct intervals,
	# their shared attack pins the junction even for exact octave changes.
	var accents := _accents(peaks)
	var tolerance := minf(minf(period, next_period) * 0.025, absf(period - next_period) * 0.4)
	for i in range(3, accents.size() - 3):
		if accents[i] < left or accents[i] > right:
			continue
		var matches := true
		for j in range(i - 3, i + 3):
			var expected := period if j < i else next_period
			if absf(accents[j + 1] - accents[j] - expected) > tolerance:
				matches = false
				break
		if matches:
			var pulse := roundf(beat + (accents[i] - anchor) / period)
			if pulse > beat:
				return pulse
	var first := maxi(floori((beat + (left - anchor) / period) * 4.0), floori(beat * 4.0) + 1)
	var last := ceili((beat + (right - anchor) / period) * 4.0)
	var best := -1.0
	var best_score := -INF
	for tick in range(first, last + 1):
		var boundary := tick / 4.0
		var time := anchor + (boundary - beat) * period
		var score := 0.0
		for peak in peaks:
			var local_period := period if peak.x < time else next_period
			var phase := boundary + (peak.x - time) / local_period
			var error := (phase - roundf(phase)) * local_period / 0.022
			score += peak.y / (1.0 + error * error)
		if score > best_score:
			best_score = score
			best = boundary
	return best


func align_offset(audio: AudioStream, bpm: float, offset_hint: float, changes: Array = [], phase: float = 0.0) -> Dictionary:
	if not is_finite(bpm) or bpm < MIN_BPM or bpm > MAX_BPM or not is_finite(offset_hint):
		return {"error": "BPM과 첫 박자 오프셋을 확인해 주세요."}
	var sampled := _read_envelope(audio, INF, true)
	if not str(sampled.error).is_empty():
		return sampled
	if not _report(75):
		return {"error": "cancelled"}
	# A quiet intro can precede the first reliable pulse by many measures.
	# Compare translations of the existing numbered grid across the recording.
	var peaks := _onsets(sampled.envelope, sampled.time_scale)
	var period := 60.0 / bpm
	var isolated: Array[Vector2] = []
	var sample_rate := SAMPLE_RATE / float(sampled.time_scale)
	for peak in peaks:
		var time := NewSongGrid.attack_time(sampled.samples, roundi(peak.x * sample_rate), sample_rate)
		if is_finite(time):
			isolated.append(Vector2(time, peak.y))
	if not changes.is_empty():
		sampled.erase("samples")
	var timing := {"bpm": bpm, "offset_seconds": offset_hint, "bpm_changes": changes}
	# The original tempo map may itself have been fitted to a delayed
	# instrument. A majority in that band cannot validate its own phase.
	var bass := _bass_attacks(sampled.bass, sampled.time_scale)
	var treble := TreblePulseGrid.measure(audio, _report)
	if treble.has("error"):
		return treble
	var high: Array[Vector2] = []
	var evidence_sets: Array[Array] = [isolated, bass]
	if not treble.is_empty():
		high = treble.peaks
		evidence_sets.append(treble.edges)
		evidence_sets.append(high)
	var quarters := PackedFloat64Array()
	if not changes.is_empty():
		quarters = Competition.pulse_times(timing, audio.get_length() + period, phase, 1.0)
	var candidates: Array[Dictionary] = []
	for evidence: Array[Vector2] in evidence_sets:
		if not _report(94):
			return {"error": "cancelled"}
		var candidate := _measure_offset(evidence, timing, phase, quarters)
		if candidate.get("votes", 0) > 0:
			candidates.append(candidate)
	var best := Competition.choose_shift(candidates, timing, phase, audio.get_length(), bass, peaks, high)
	# A fixed grid can look aligned on average while the first beat and
	# later sections disagree. Use the measured origin in that case, but
	# never replace the tempo map from the fine-alignment button.
	if changes.is_empty() and _grid_drifts(peaks, period):
		var measured := _measure_grid(audio, bpm, sampled.duplicate(), timing, phase, treble)
		if measured.get("error") == "cancelled":
			return measured
		if measured.get("measured_grid", false):
			return {"error": "", "offset_seconds": measured.offset_seconds, "grid_drifts": true}
	if best.has("delta"):
		var delta := float(best.delta)
		if changes.is_empty():
			# For a sampled drum machine the measured grid can be steadier
			# than its alternating kick/snare envelopes. Refine the same phase
			# convention used by automatic BPM search, keeping the chart BPM.
			var pulse_hint := offset_hint + delta + phase * period
			var steady := NewSongGrid.steady_waveform_grid({"bpm": bpm, "offset_seconds": pulse_hint}, sampled.samples, sample_rate, _report.bind(99))
			if steady.has("bpm") and absf(float(steady.bpm) / bpm - 1.0) * audio.get_length() < 0.001:
				delta = float(steady.offset_seconds) - phase * period - offset_hint
		if not _report(100):
			return {"error": "cancelled"}
		var offset := snappedf(offset_hint + delta, 0.001)
		if absf(delta) > minf(MAX_OFFSET_SHIFT, period * 0.20):
			return {"error": "미세 보정 범위 밖에서 반복되는 박자를 찾았어요.", "suggested_offset": offset}
		return {"error": "", "offset_seconds": offset}
	# Retain broadband alignment for music without a distinct bass pulse.
	var shift := _offset_shift(peaks, period, offset_hint, changes, phase)
	var suggested := NAN
	if not is_finite(shift):
		suggested = _wider_offset(peaks, period, offset_hint, changes, phase)
	if not _report(100):
		return {"error": "cancelled"}
	if is_finite(suggested):
		return {"error": "미세 보정 범위 밖에서 반복되는 박자를 찾았어요.", "suggested_offset": snappedf(suggested, 0.001)}
	if not is_finite(shift):
		return {"error": "가까운 박자를 확실히 찾지 못했어요. BPM과 첫 박자 오프셋을 확인해 주세요."}
	# One onset-envelope frame cannot distinguish a small correction from
	# analysis jitter on an already fitted variable-tempo grid.
	if not changes.is_empty() and absf(snappedf(shift, 0.001)) <= 1.0 / ENVELOPE_RATE:
		shift = 0.0
	return {"error": "", "offset_seconds": snappedf(offset_hint + shift, 0.001)}


# Give each numbered beat one vote. A translation of the whole map needs
# agreement across distinct attacks, even when one drum is much louder.
func _measure_offset(peaks: Array[Vector2], timing: Dictionary, phase: float, quarters := PackedFloat64Array()) -> Dictionary:
	var period := 60.0 / float(timing.bpm)
	var hint := float(timing.offset_seconds)
	var coarse := _offset_shift(peaks, period, hint, timing.bpm_changes, phase, quarters)
	if not is_finite(coarse):
		coarse = _wider_offset(peaks, period, hint, timing.bpm_changes, phase) - hint
	if not is_finite(coarse):
		return {}
	var matches := {}
	for peak in peaks:
		if peak.x < hint - 4.0:
			continue
		var beat := _nearest_quarter(quarters, timing, phase, peak.x - coarse)
		var expected := quarters[beat] if beat >= 0 and beat < quarters.size() else TouchChart.beat_to_seconds(timing, beat + phase)
		var delta := peak.x - expected
		if absf(delta - coarse) <= 0.008 and (not matches.has(beat) or peak.y > matches[beat].y):
			matches[beat] = Vector2(delta, peak.y)
	if matches.size() < 6:
		return {}
	var shifts := PackedFloat64Array()
	for match_peak: Vector2 in matches.values():
		shifts.append(match_peak.x)
	var center := GradualTempo.median(shifts)
	var agree := 0
	var votes := 0
	for shift in shifts:
		if absf(shift - center) <= 0.003:
			agree += 1
		if absf(shift - center) <= 0.001:
			votes += 1
	if agree < 6 or agree * 2 <= shifts.size():
		return {}
	return {"delta": center, "votes": votes}


# Only suggest a larger move when independent groups of beats support it.
# The author chooses whether to move beat zero by this much.
func _wider_offset(peaks: Array[Vector2], period: float, hint: float, changes: Array, phase: float) -> float:
	var timing := {"bpm": 60.0 / period, "offset_seconds": hint, "bpm_changes": changes}
	var start := maxf(0.0, hint)
	var split := start + 10.0 * period
	var first := _peak_range(peaks, start, split)
	var second := _peak_range(peaks, split, split + 10.0 * period)
	var early := _window_offset(first, timing, period, phase)
	var later := _window_offset(second, timing, period, phase)
	if not is_finite(early) or not is_finite(later):
		return NAN
	var difference := wrapf(later - early, -period * 0.5, period * 0.5)
	if absf(difference) > period * 0.15 or absf(early) <= minf(MAX_OFFSET_SHIFT, period * 0.20):
		return NAN
	# With a new chart, offer the first pulse inside the recording.
	if hint == 0.0 and phase == 0.0 and early < 0.0 and changes.is_empty():
		early += period
	return hint + early


func _window_offset(peaks: Array[Vector2], timing: Dictionary, period: float, grid_phase: float) -> float:
	var phase := Vector2.ZERO
	var weight := 0.0
	var beats := {}
	for peak in peaks:
		var beat := roundf(TouchChart.seconds_to_beat(timing, peak.x) - grid_phase) + grid_phase
		var residual := peak.x - TouchChart.beat_to_seconds(timing, beat)
		phase += Vector2.from_angle(residual * TAU / period) * peak.y
		weight += peak.y
		beats[beat] = true
	if beats.size() < 6 or phase.length() < weight * 0.30:
		return NAN
	return phase.angle() * period / TAU


func _nearest_quarter(quarters: PackedFloat64Array, timing: Dictionary, phase: float, time: float) -> int:
	var i := quarters.bsearch(time)
	if i == 0 or i >= quarters.size():
		return roundi(TouchChart.seconds_to_beat(timing, time) - phase)
	return i - 1 if time - quarters[i - 1] < quarters[i] - time else i


func _offset_shift(peaks: Array[Vector2], period: float, offset_hint: float, changes: Array = [], grid_phase: float = 0.0, quarters := PackedFloat64Array()) -> float:
	var timing := {"bpm": 60.0 / period, "offset_seconds": offset_hint, "bpm_changes": changes}
	var limit := minf(MAX_OFFSET_SHIFT, period * 0.20)
	var tolerance := minf(0.022, period * 0.08)
	var residuals: Array[Vector2] = []
	var beat_strengths := {}
	for peak in peaks:
		if peak.x < offset_hint - 4.0:
			continue
		var beat := roundf((peak.x - offset_hint) / period - grid_phase) + grid_phase
		var residual := peak.x - (offset_hint + beat * period)
		if not changes.is_empty():
			var index := _nearest_quarter(quarters, timing, grid_phase, peak.x)
			beat = index + grid_phase
			residual = peak.x - (quarters[index] if index >= 0 and index < quarters.size() else TouchChart.beat_to_seconds(timing, beat))
		var strength := sqrt(peak.y)
		beat_strengths[beat] = maxf(float(beat_strengths.get(beat, 0.0)), strength)
		if absf(residual) <= limit + tolerance:
			residuals.append(Vector2(residual, strength))
	if residuals.size() < 6:
		return NAN
	var total_strength := 0.0
	for strength in beat_strengths.values():
		total_strength += float(strength)
	# Compare shifts at the envelope's resolution, then refine the best cluster.
	var steps := ceili(limit * ENVELOPE_RATE)
	var scores := PackedFloat64Array()
	var best_index := 0
	var best_score := 0.0
	for step in range(-steps, steps + 1):
		var shift := limit * step / steps
		var score := 0.0
		for residual in residuals:
			score += residual.y * maxf(0.0, 1.0 - absf(residual.x - shift) / tolerance)
		scores.append(score)
		if score > best_score:
			best_score = score
			best_index = scores.size() - 1
	if best_score < total_strength * 0.26:
		return NAN
	var best_shift := limit * (best_index - steps) / steps
	for index in range(scores.size()):
		var distance := limit * absi(index - best_index) / steps
		if distance >= tolerance * 1.6 and scores[index] >= best_score * 0.85:
			return NAN
	var matching_beats := 0
	var weighted_shift := 0.0
	for residual in residuals:
		var weight := residual.y * maxf(0.0, 1.0 - absf(residual.x - best_shift) / tolerance)
		if weight > 0.0:
			weighted_shift += residual.x * weight
			matching_beats += 1
	var shift := weighted_shift / best_score
	return shift if matching_beats >= 6 and absf(shift) <= limit else NAN


func _read_envelope(audio: AudioStream, max_duration: float = INF, detailed: bool = false) -> Dictionary:
	if audio == null:
		return {"error": "음원을 열 수 없어요. 음원 경로를 확인해 주세요."}
	var length := audio.get_length()
	if not is_finite(length) or length < MIN_SECONDS:
		return {"error": "박자를 분석하려면 8초 이상의 음원이 필요해요."}
	var duration := minf(length, max_duration)
	var playback := audio.instantiate_playback()
	if playback == null:
		return {"error": "이 음원을 분석할 수 없어요."}
	var envelope := PackedFloat32Array()
	var samples := PackedVector2Array()
	var bass := PackedFloat32Array()
	# Fourth-order Butterworth band-pass, 35–155 Hz at SAMPLE_RATE.
	# Both biquads have zeros at DC and Nyquist. Share the gain between them.
	const BASS_GAIN := 0.0456132342
	var s1 := Vector2.ZERO
	var s2 := Vector2.ZERO
	var s3 := Vector2.ZERO
	var s4 := Vector2.ZERO
	var bass_energy := 0.0
	# Average three 24 kHz frames for the bass path so treble transients
	# are attenuated before decimating to the 8 kHz analysis rate.
	var stride := 3 if detailed else 1
	# At 8/16 kHz use the available source samples directly. Upsampling
	# to 24 kHz first introduces resampler drift before the attack is timed.
	if detailed and audio is AudioStreamWAV and audio.mix_rate in [8000, 16000]:
		stride = roundi(audio.mix_rate / SAMPLE_RATE)
	var time_scale := NoteSounds.source_seconds_per_mix_second(audio, SAMPLE_RATE * stride)
	var remaining := ceili(duration * SAMPLE_RATE / time_scale)
	var total := remaining
	var low_left := 0.0
	var low_right := 0.0
	var energy := Vector3.ZERO
	var previous := Vector3.ZERO
	var count := 0
	playback.start()
	while remaining > 0:
		if not _report(int(60.0 * (total - remaining) / total)):
			playback.stop()
			return {"error": "cancelled"}
		var frames := playback.mix_audio(AudioServer.get_mix_rate() / (SAMPLE_RATE * stride), mini(4096, remaining) * stride)
		@warning_ignore("integer_division")
		var count_read := frames.size() / stride
		if count_read == 0:
			break
		for index in range(0, count_read * stride, stride):
			var frame := frames[index]
			low_left += 0.15 * (frame.x - low_left)
			low_right += 0.15 * (frame.y - low_right)
			if detailed:
				samples.append(frame)
				var bass_input := frame
				for j in range(1, stride):
					bass_input += frames[index + j]
				bass_input /= stride
				var band := bass_input * BASS_GAIN + s1
				s1 = s2 + 1.89098841 * band
				s2 = -BASS_GAIN * bass_input - 0.90192042 * band
				var bass_frame := band * BASS_GAIN + s3
				s3 = s4 + 1.96943077 * bass_frame
				s4 = -BASS_GAIN * band - 0.97038999 * bass_frame
				bass_energy += bass_frame.length_squared()
			# Keep stereo energies separate so opposite-phase channels cannot cancel.
			energy.x += frame.length_squared()
			energy.y += low_left * low_left + low_right * low_right
			energy.z += (frame.x - low_left) ** 2 + (frame.y - low_right) ** 2
			count += 1
			if detailed and count % BASS_HOP == 0:
				bass.append(sqrt(bass_energy / BASS_HOP))
				bass_energy = 0.0
			if count == HOP:
				var level := Vector3(sqrt(energy.x / HOP), sqrt(energy.y / HOP), sqrt(energy.z / HOP))
				var change := level - previous
				envelope.append(maxf(change.x, 0.0) + maxf(change.y, 0.0) + maxf(change.z, 0.0))
				previous = level
				energy = Vector3.ZERO
				count = 0
		remaining -= count_read
	playback.stop()
	if envelope.size() < int(MIN_SECONDS * ENVELOPE_RATE):
		return {"error": "음원을 끝까지 읽을 수 없어요. 다른 음원 파일로 다시 시도해 주세요."}
	var maximum := 0.0
	for value in envelope:
		maximum = maxf(maximum, value)
	if maximum > 0.0000001:
		for index in range(envelope.size()):
			envelope[index] /= maximum
	return {"error": "", "envelope": envelope, "samples": samples, "bass": bass, "time_scale": time_scale}


func _onsets(envelope: PackedFloat32Array, time_scale: float = 1.0) -> Array[Vector2]:
	var prefix := PackedFloat64Array([0.0])
	var maximum := 0.0
	for value in envelope:
		prefix.append(prefix[-1] + value)
		maximum = maxf(maximum, value)
	var peaks: Array[Vector2] = []
	for index in range(1, envelope.size() - 1):
		var first := maxi(0, index - 125)
		var last := mini(envelope.size(), index + 126)
		var average := (prefix[last] - prefix[first]) / (last - first)
		var value := float(envelope[index])
		if value < maxf(0.0000001, maximum * 0.025) or value < average * 1.5:
			continue
		if value <= envelope[index - 1] or value < envelope[index + 1]:
			continue
		var denominator := envelope[index - 1] - 2.0 * value + envelope[index + 1]
		var shift := 0.5 * (envelope[index - 1] - envelope[index + 1]) / denominator if absf(denominator) > 0.000001 else 0.0
		var peak := Vector2((index + shift) * time_scale / ENVELOPE_RATE, value * value)
		if not peaks.is_empty() and peak.x - peaks[-1].x < 0.06:
			if peak.y > peaks[-1].y:
				peaks[-1] = peak
		else:
			peaks.append(peak)
	return peaks


func _tempo_candidates(envelope: PackedFloat32Array, preferred_bpm: float) -> Array[Dictionary]:
	# Four distributed excerpts bound the coarse search cost on long songs.
	var blocks: Array[PackedFloat32Array] = []
	var length := mini(envelope.size(), 4000)
	var block_count := mini(4, maxi(1, int(ceil(float(envelope.size()) / length))))
	for block_index in range(block_count):
		var start := int(float(envelope.size() - length) * block_index / maxi(1, block_count - 1))
		var block := PackedFloat32Array()
		for index in range(start, start + length - 1, 2):
			block.append(envelope[index] + envelope[index + 1])
		blocks.append(block)
	var rate := ENVELOPE_RATE / 2.0
	var first_lag := int(floor(rate * 60.0 / MAX_BPM))
	var last_lag := int(ceil(rate * 60.0 / MIN_BPM))
	var correlations := PackedFloat64Array()
	correlations.resize(last_lag + 2)
	for lag in range(first_lag - 1, last_lag + 2):
		if not _report_fixed(60 + int(20.0 * (lag - first_lag) / (last_lag - first_lag + 1))):
			return []
		var product := 0.0
		var energy := 0.0
		for block in blocks:
			for index in range(lag, block.size()):
				product += block[index] * block[index - lag]
				energy += block[index] * block[index]
		correlations[lag] = product / maxf(energy, 0.000001)
	var candidates: Array[Dictionary] = []
	for lag in range(first_lag, last_lag + 1):
		var value := correlations[lag]
		if value <= correlations[lag - 1] or value < correlations[lag + 1]:
			continue
		var denominator := correlations[lag - 1] - 2.0 * value + correlations[lag + 1]
		var shift := 0.5 * (correlations[lag - 1] - correlations[lag + 1]) / denominator if absf(denominator) > 0.000001 else 0.0
		var bpm := clampf(rate * 60.0 / (lag + shift), MIN_BPM, MAX_BPM)
		# Repeated accent strengths help distinguish a beat from its subdivisions.
		candidates.append({"bpm": bpm, "score": value * (0.7 + 0.3 * _tempo_prior(bpm, preferred_bpm))})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.score) > float(b.score))
	return candidates.slice(0, 8)


func _tempo_prior(bpm: float, preferred_bpm: float) -> float:
	# Musical half/double-time is ambiguous. A rough existing BPM only resolves
	# that ambiguity; the actual fractional tempo comes from the audio.
	var octaves := log(bpm / preferred_bpm) / log(2.0)
	return exp(-2.0 * octaves * octaves)


func _periodicity(peaks: Array[Vector2], bpm: float) -> float:
	var fundamental := Vector2.ZERO
	var subdivision := Vector2.ZERO
	var weight := 0.0
	for peak in peaks:
		var phase := peak.x * bpm * TAU / 60.0
		var cosine := cos(phase)
		var sine := sin(phase)
		fundamental += Vector2(cosine, sine) * peak.y
		subdivision += Vector2(cosine * cosine - sine * sine, 2.0 * cosine * sine) * peak.y
		weight += peak.y
	return (fundamental.length_squared() + 0.35 * subdivision.length_squared()) / maxf(weight * weight, 0.000001)


func _fit_beats(peaks: Array[Vector2], bpm: float) -> float:
	var period := 60.0 / bpm
	for iteration in range(3):
		var phase_vector := Vector2.ZERO
		for peak in peaks:
			var phase := peak.x / period * TAU
			phase_vector += Vector2(cos(phase), sin(phase)) * peak.y
		var offset := atan2(phase_vector.y, phase_vector.x) / TAU
		var weight := 0.0
		var sum_x := 0.0
		var sum_y := 0.0
		var sum_xx := 0.0
		var sum_xy := 0.0
		var count := 0
		for peak in peaks:
			var beat := roundf(peak.x / period - offset)
			if absf(peak.x / period - offset - beat) > 0.12:
				continue
			weight += peak.y
			sum_x += peak.y * beat
			sum_y += peak.y * peak.x
			sum_xx += peak.y * beat * beat
			sum_xy += peak.y * beat * peak.x
			count += 1
		var denominator := weight * sum_xx - sum_x * sum_x
		if count < 8 or denominator < 0.000001:
			break
		var fitted := (weight * sum_xy - sum_x * sum_y) / denominator
		if fitted <= 0.0 or absf(fitted / period - 1.0) > 0.02:
			break
		period = fitted
	return 60.0 / period
