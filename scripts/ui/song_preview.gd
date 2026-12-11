extends Node

const PREVIEW_SECONDS := SongLibrary.PREVIEW_LENGTH
const FADE_SECONDS := 1.25
const GAP_SECONDS := 1.5

var clock := SongClock.new()
var audio_path := ""
var _start := 0.0
var _end := 0.0
var _gap := Timer.new()


func _ready() -> void:
	add_child(clock)
	_gap.one_shot = true
	_gap.wait_time = GAP_SECONDS
	_gap.timeout.connect(_play_excerpt)
	add_child(_gap)
	set_process(false)


func play_song(path: String, start_seconds: float, end_seconds: float = INF) -> void:
	var stream := clock.player.stream if path == audio_path else TouchChart.load_audio(path)
	if stream == null:
		stop()
		return
	var start := maxf(0.0, start_seconds)
	var end := minf(minf(end_seconds, stream.get_length()), start + PREVIEW_SECONDS)
	if end <= start:
		stop()
		return
	if path == audio_path and is_equal_approx(start, _start) and is_equal_approx(end, _end):
		return
	stop()
	audio_path = path
	_start = start
	_end = end
	# The preview owns its repeat timing. Preserve the gameplay resource's loop settings.
	if stream is AudioStreamWAV and stream.loop_mode != AudioStreamWAV.LOOP_DISABLED:
		stream = stream.duplicate()
		stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	elif (stream is AudioStreamMP3 or stream is AudioStreamOggVorbis) and stream.loop:
		stream = stream.duplicate()
		stream.loop = false
	clock.player.stream = stream
	_play_excerpt()


func _play_excerpt() -> void:
	var max_fade := (_end - _start) / 3.0
	var fade_out := minf(FADE_SECONDS, max_fade)
	var fade_in := minf(SongLibrary.PREVIEW_LEAD_IN, max_fade)
	clock.start(clock.player.stream, _start, _end, fade_out, fade_in)
	set_process(true)


func _process(_delta: float) -> void:
	clock.seconds()
	if clock.audio_finished():
		set_process(false)
		_gap.start()


func stop() -> void:
	_gap.stop()
	clock.stop()
	audio_path = ""
	set_process(false)


func _exit_tree() -> void:
	stop()
