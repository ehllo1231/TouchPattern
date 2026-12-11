extends SceneTree

var failures := 0
var checks := 0


func _initialize() -> void:
	var folder := "user://tests/song_highlights_%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(folder)
	var primary := folder.path_join("standard.json")
	var alternate := folder.path_join("z-hard.json")
	var chart: Dictionary = TouchChart.read(TouchChart.SAMPLE).chart
	chart.bpm = 120.0
	chart.audio = "res://assets/audio/first_echo.wav"
	chart.phrases = [
		{"show_beat": 4, "response_beat": 8, "length_beats": 4, "notes": [{"beat": 0, "cell": 1}]},
		{"show_beat": 32, "response_beat": 36, "length_beats": 4, "notes": [{"beat": 0, "cell": 1}, {"beat": 1, "cell": 2}]}
	]
	write_chart(primary, chart)
	var fallback := SongLibrary.track(primary)
	check(fallback.preview_start_seconds == 15.0 and fallback.preview_end_seconds == 36.0, "Unmarked audio includes a one-second lead-in and twenty seconds from the denser phrase")
	chart.highlight_seconds = 14.0
	write_chart(alternate, chart)
	var song := SongLibrary.tracks(folder)[0]
	for entry: Dictionary in song.charts:
		check(entry.preview_start_seconds == 13.0 and entry.preview_end_seconds == 34.0, "Both difficulties use the same lead-in and twenty-second highlight")
		check(entry.audio_path == chart.audio, "The preview resolves the playable audio file")
	chart.highlight_seconds = 0.25
	write_chart(primary, chart)
	var early := SongLibrary.track(primary)
	check(early.preview_start_seconds == 0.0 and early.preview_end_seconds == 20.25, "An early cue trims only the unavailable pre-roll")
	chart.highlight_seconds = 0.0
	write_chart(primary, chart)
	var first_beat := SongLibrary.track(primary)
	check(first_beat.preview_start_seconds == 0.0 and first_beat.preview_end_seconds == 20.0, "A highlight on the first beat starts at the beginning")
	chart.highlight_seconds = fallback.duration - 3.0
	write_chart(primary, chart)
	var late := SongLibrary.track(primary)
	check(is_equal_approx(late.preview_start_seconds, late.duration - 4.0) and is_equal_approx(late.preview_end_seconds, late.duration), "A late valid cue stays one second after the start of a shorter excerpt")
	chart.highlight_seconds = 200.0
	write_chart(primary, chart)
	var bounded := SongLibrary.track(primary)
	check(is_equal_approx(bounded.preview_end_seconds, bounded.duration) and is_equal_approx(bounded.preview_start_seconds + 21.0, bounded.duration), "An unreachable marker falls back to the last full excerpt")
	chart.audio_end_beat = 12.0
	write_chart(primary, chart)
	var short_song := SongLibrary.track(primary)
	check(short_song.preview_start_seconds == 0.0 and short_song.preview_end_seconds == 6.0, "Short authored endings limit previews to the actual segment")
	chart.erase("audio_end_beat")
	chart.highlight_seconds = "unknown"
	write_chart(primary, chart)
	check(SongLibrary.track(primary).preview_start_seconds == fallback.preview_start_seconds, "Malformed optional markers fall back to the chart without disabling playback")
	var bundled := SongLibrary.track("res://Songs/Electric Dreams/Electric Dreams.json")
	var bundled_onset := float(SongLibrary.BUNDLED_HIGHLIGHTS.data[bundled.audio_path])
	check(bundled.preview_start_seconds == bundled_onset - 1.0 and bundled.preview_end_seconds == bundled_onset + 20.0, "Bundled audio spans the measured transition with the new lead-in and highlight length")
	for path in [primary, alternate, folder]:
		DirAccess.remove_absolute(path)
	print("Song highlights: %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)


func write_chart(path: String, chart: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(chart))
	file.close()


func check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error(description)
