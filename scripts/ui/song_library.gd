class_name SongLibrary
extends RefCounted

const ROOT := "res://Songs"


static func chart_paths(directory: String = ROOT) -> PackedStringArray:
	var result := PackedStringArray()
	if not DirAccess.dir_exists_absolute(directory):
		return result
	var files := DirAccess.get_files_at(directory)
	files.sort()
	for filename in files:
		if filename.get_extension().to_lower() == "json" and not filename.begins_with("."):
			result.append(directory.path_join(filename))
	var folders := DirAccess.get_directories_at(directory)
	folders.sort()
	for folder in folders:
		if not folder.begins_with("."):
			result.append_array(chart_paths(directory.path_join(folder)))
	return result


static func tracks(directory: String = ROOT) -> Array[Dictionary]:
	# One song per folder, with any number of charts sharing its audio.
	# Raw JSON files are included in exports so the same scan works in an APK.
	var folders: Dictionary = {}
	for path in chart_paths(directory):
		var folder := path.get_base_dir()
		if not folders.has(folder):
			folders[folder] = []
		folders[folder].append(path)
	var sorted_folders := folders.keys()
	sorted_folders.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	var result: Array[Dictionary] = []
	var audio_lengths: Dictionary = {}
	for folder: String in sorted_folders:
		var paths: Array = folders[folder]
		var name := folder.get_file()
		paths.sort_custom(func(a: String, b: String) -> bool:
			var a_default := a.get_file().get_basename() == name
			var b_default := b.get_file().get_basename() == name
			return a_default if a_default != b_default else a.naturalnocasecmp_to(b) < 0
		)
		var charts: Array[Dictionary] = []
		for path: String in paths:
			charts.append(track(path, audio_lengths))
		var representative: Dictionary = charts[0]
		for chart in charts:
			if str(chart.error).is_empty():
				representative = chart
				break
		var song := representative.duplicate()
		song["id"] = name.to_lower().replace(" ", "_")
		song["title"] = name if folder != directory else str(representative.title)
		song["directory"] = folder
		song["charts"] = charts
		result.append(song)
	return result


static func track(path: String, audio_lengths: Dictionary = {}) -> Dictionary:
	var result := TouchChart.read(path)
	var name := path.get_file().get_basename()
	if not str(result.error).is_empty():
		return {"path": path, "title": name, "name": name, "error": str(result.error)}
	var chart: Dictionary = result.chart
	var audio_path := TouchChart.audio_path(chart, path)
	if not audio_lengths.has(audio_path):
		var audio := TouchChart.load_audio(audio_path)
		audio_lengths[audio_path] = audio.get_length() if audio != null else -1.0
	if float(audio_lengths[audio_path]) < 0.0:
		return {"path": path, "title": str(chart.title), "name": name, "error": "곡의 음원을 찾을 수 없어요."}
	var notes := 0
	for phrase: Dictionary in chart.phrases:
		notes += TouchChart.playable_notes(phrase).size()
	return {"path": path, "title": str(chart.title), "name": name, "artist": str(chart.get("artist", "")), "bpm": float(chart.bpm), "duration": TouchChart.audio_end_seconds(chart, float(audio_lengths[audio_path])), "phrases": chart.phrases.size(), "notes": notes, "error": ""}
