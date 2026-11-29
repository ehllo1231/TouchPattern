extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var paths := SongLibrary.chart_paths()
	for path in paths:
		var result := TouchChart.read(path)
		if not str(result.error).is_empty():
			_fail(path, str(result.error))
			return
		var chart: Dictionary = result.chart
		var source_audio := TouchChart.audio_path(chart, path)
		if TouchChart.load_audio(source_audio) == null:
			_fail(path, "Audio is missing or cannot be loaded.")
			return
		var filename := source_audio.get_file()
		var destination_audio := path.get_base_dir().path_join(filename)
		var source_absolute := ProjectSettings.globalize_path(source_audio)
		var destination_absolute := ProjectSettings.globalize_path(destination_audio)
		if source_absolute != destination_absolute:
			var checksum := FileAccess.get_sha256(source_audio)
			# Keep distinct audio files even when their original names match.
			if FileAccess.file_exists(destination_audio) and FileAccess.get_sha256(destination_audio) != checksum:
				filename = filename.get_basename() + "_" + checksum.left(8) + "." + filename.get_extension()
				destination_audio = path.get_base_dir().path_join(filename)
				destination_absolute = ProjectSettings.globalize_path(destination_audio)
			if not FileAccess.file_exists(destination_audio) or FileAccess.get_sha256(destination_audio) != checksum:
				var error := DirAccess.copy_absolute(source_absolute, destination_absolute)
				if error != OK:
					_fail(path, "Audio copy failed: " + error_string(error))
					return
		# Portable charts stay byte-for-byte unchanged. Only an external audio
		# reference changes; all authored beats, notes, and BPM stay intact.
		if str(chart.audio) != filename:
			chart.audio = filename
			var file := FileAccess.open(path, FileAccess.WRITE)
			if file == null:
				_fail(path, "Chart write failed: " + error_string(FileAccess.get_open_error()))
				return
			file.store_string(JSON.stringify(chart, "  ") + "\n")
			file.flush()
			var error := file.get_error()
			file.close()
			if error != OK:
				_fail(path, "Chart write failed: " + error_string(error))
				return
		print("Chart ready: ", path)
	print("Song library ready: ", paths.size(), " charts")
	quit()


func _fail(path: String, error: String) -> void:
	push_error("Cannot bundle %s: %s" % [path, error])
	quit(1)
