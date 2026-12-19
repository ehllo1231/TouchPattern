class_name NoteSounds
extends Node

signal played(source: StringName)
signal enabled_changed(value: bool)
signal volume_changed(percent: float)

const MAX_GAIN := 1.3

var config: NoteSoundConfig = preload("res://assets/audio/note_sound_config.tres")
var preferences_path := "user://settings.cfg"
var enabled := true
var volume_percent := 100.0
var player := AudioStreamPlayer.new()
var demo_mix: AudioStreamSynchronized
var _last_live_frame := -1
var _last_mixed_frame := -1
var _auto_track_enabled := true


func _ready() -> void:
	add_child(player)
	reload_preferences()


func reload_preferences() -> void:
	var settings := ConfigFile.new()
	settings.load(preferences_path)
	set_enabled(bool(settings.get_value("note_feedback", "enabled", config.enabled_by_default)), false)
	var default_percent := db_to_linear(config.volume_db) * 100.0 / MAX_GAIN
	set_volume_percent(float(settings.get_value("note_feedback", "volume_percent", default_percent)), false)


func set_enabled(value: bool, persist: bool = true) -> void:
	var changed := enabled != value
	enabled = value
	_apply_volume()
	if not enabled:
		stop()
	if persist:
		_save_preference("enabled", enabled)
	if changed:
		enabled_changed.emit(enabled)


func set_volume_percent(value: float, persist: bool = true) -> void:
	var next := clampf(value, 0.0, 100.0)
	var changed := not is_equal_approx(volume_percent, next)
	volume_percent = next
	_apply_volume()
	if volume_percent <= 0.0:
		stop()
	if persist:
		_save_preference("volume_percent", volume_percent)
	if changed:
		volume_changed.emit(volume_percent)


func _apply_volume() -> void:
	player.volume_linear = MAX_GAIN * (volume_percent / 100.0) if enabled else 0.0
	if demo_mix != null:
		# The synchronized tracks take dB. Reuse the player's linear gain
		# in that unit and leave the music on track zero untouched.
		demo_mix.set_sync_stream_volume(1, player.volume_db)
		if demo_mix.stream_count > 2:
			demo_mix.set_sync_stream_volume(2, player.volume_db if _auto_track_enabled else -INF)


# Put each authored clap in the same mixer callback as its music sample.
# Output buffering then delays both sounds together, including after a seek.
func prepare_demo_mix(music: AudioStream, times: PackedFloat64Array, end: float, preview: bool = false, auto_times: PackedFloat64Array = PackedFloat64Array()) -> void:
	demo_mix = null
	_auto_track_enabled = true
	var allowed := config.preview_enabled if preview else config.demo_enabled
	if not allowed or (times.is_empty() and auto_times.is_empty()):
		return
	var sound := config.sound as AudioStreamWAV
	if sound == null or sound.format != AudioStreamWAV.FORMAT_16_BITS:
		return
	var rate := music_rate(music, sound.mix_rate)
	var last_frame := floori(end * rate)
	var clap := _clap_pcm(sound, rate)
	if clap.is_empty():
		return
	var mix := AudioStreamSynchronized.new()
	mix.stream_count = 2 if auto_times.is_empty() else 3
	mix.set_sync_stream(0, music)
	var groups: Array[PackedFloat64Array] = [times, auto_times]
	for index in groups.size():
		if groups[index].is_empty():
			continue
		var track := _clap_track(groups[index], last_frame, rate, sound.stereo, clap)
		if track == null:
			return
		mix.set_sync_stream(index + 1, track)
	demo_mix = mix
	_apply_volume()


func _clap_track(times: PackedFloat64Array, last_frame: int, rate: int, stereo: bool, clap: PackedByteArray) -> AudioStreamWAV:
	var starts := PackedInt64Array()
	for time in times:
		var frame := roundi(time * rate)
		if frame >= 0 and frame < last_frame:
			starts.append(frame)
	if starts.is_empty():
		return null
	starts.sort()
	var stride := 4 if stereo else 2
	var clap_frames := floori(float(clap.size()) / stride)
	var frames := mini(last_frame, starts[-1] + clap_frames)
	var pcm := PackedByteArray()
	if pcm.resize(frames * stride) != OK:
		return null
	pcm.fill(0)
	var previous := -1
	for start in starts:
		if config.combine_simultaneous and start == previous:
			continue
		previous = start
		var destination := start * stride
		var count := mini(clap_frames, frames - start) * stride
		for byte in range(0, count, 2):
			var sum := pcm.decode_s16(destination + byte) + clap.decode_s16(byte)
			pcm.encode_s16(destination + byte, clampi(sum, -32768, 32767))
	var track := AudioStreamWAV.new()
	track.format = AudioStreamWAV.FORMAT_16_BITS
	track.mix_rate = rate
	track.stereo = stereo
	track.data = pcm
	return track


func disable_auto_track() -> void:
	_auto_track_enabled = false
	_apply_volume()


# Independent resamplers at different source rates round their playback
# increments differently. Match the song rate so long previews stay locked.
static func music_rate(music: AudioStream, fallback: int) -> int:
	if music is AudioStreamWAV:
		return music.mix_rate
	if music is AudioStreamOggVorbis and music.packet_sequence != null:
		return music.packet_sequence.sampling_rate
	if music is AudioStreamMP3:
		# Godot exposes the MP3 frame data but not its decoded sample rate.
		var data: PackedByteArray = music.data
		var first := 0
		if data.size() >= 10 and data.slice(0, 3).get_string_from_ascii() == "ID3":
			for i in range(6, 10):
				first = (first << 7) | (data[i] & 127)
			first += 10
		for i in range(first, mini(first + 4096, data.size() - 3)):
			if data[i] != 255 or (data[i + 1] & 0xe6) != 0xe2:
				continue
			var version := (data[i + 1] >> 3) & 3
			var index := (data[i + 2] >> 2) & 3
			if version != 1 and index != 3 and (data[i + 2] >> 4) != 15:
				var rate: int = [44100, 48000, 32000][index]
				var divisions: Array[int] = [2, 0, 1, 0] # MPEG 2.5, reserved, 2, 1
				return rate >> divisions[version]
	return fallback


# AudioStreamPlaybackResampled advances by a 16.16 source-frame increment.
# Convert a rise measured on the output clock back to its chart timestamp:
# the preview's source-rate clap stem will undergo the same resampling.
static func source_seconds_per_mix_second(music: AudioStream, mix_rate: float) -> float:
	var source_rate := music_rate(music, roundi(mix_rate))
	var ratio := source_rate / mix_rate
	return floorf(ratio * 65536.0) / (65536.0 * ratio)


func _clap_pcm(sound: AudioStreamWAV, rate: int) -> PackedByteArray:
	var data := sound.data
	if rate == sound.mix_rate:
		return data
	var stride := 4 if sound.stereo else 2
	var frames := floori(float(data.size()) / stride)
	var pcm := PackedByteArray()
	pcm.resize(ceili(float(frames) * rate / sound.mix_rate) * stride)
	for i in range(0, pcm.size(), stride):
		var position := float(i) / stride * sound.mix_rate / rate
		var left := floori(position)
		var right := mini(left + 1, frames - 1)
		for channel in range(0, stride, 2):
			var a := data.decode_s16(left * stride + channel)
			var b := data.decode_s16(right * stride + channel)
			pcm.encode_s16(i + channel, roundi(lerpf(a, b, position - left)))
	return pcm


func _save_preference(key: String, value: Variant) -> void:
	var settings := ConfigFile.new()
	settings.load(preferences_path)
	settings.set_value("note_feedback", key, value)
	settings.save(preferences_path)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready():
		reload_preferences()


func play_demo() -> void:
	_play(&"demo", config.demo_enabled)


func play_input(already_mixed: bool = false) -> void:
	_play(&"input", config.input_enabled, already_mixed)


func play_preview(already_mixed: bool = false) -> void:
	_play(&"preview", config.preview_enabled, already_mixed)


func _play(source: StringName, allowed: bool, already_mixed: bool = false) -> void:
	if not enabled or volume_percent <= 0.0 or not allowed or config.sound == null:
		return
	var frame := Engine.get_process_frames()
	var previous_frame := _last_mixed_frame if already_mixed else _last_live_frame
	if config.combine_simultaneous and frame == previous_frame:
		return
	if already_mixed:
		# A notification from the music track must not swallow a live tap.
		_last_mixed_frame = frame
		played.emit(source)
		return
	_last_live_frame = frame
	if player.stream != config.sound:
		player.stream = config.sound
	_apply_volume()
	player.max_polyphony = config.polyphony
	player.play()
	played.emit(source)


func stop() -> void:
	player.stop()
	_last_live_frame = -1
	_last_mixed_frame = -1


func _exit_tree() -> void:
	player.stop()
	player.stream = null
