class_name SongLibrary
extends RefCounted

const ROOT := "res://Songs"
const Difficulty = preload("res://scripts/ui/chart_difficulty.gd")
const DEFAULT_COVER := "res://assets/ui/song_cover_default.svg"
const BUNDLED_HIGHLIGHTS := preload("res://assets/charts/song_highlights.json")
const PREVIEW_LEAD_IN := 1.0
const HIGHLIGHT_LENGTH := 20.0
const PREVIEW_LENGTH := PREVIEW_LEAD_IN + HIGHLIGHT_LENGTH

# Recent selections and scores from earlier builds refer to the old chart paths.
const RENAMED_CHARTS := {
	"res://Songs/Frenzied Rite/Frenzied Rite (easy).json": "res://Songs/RITEX/RITEX (easy).json",
	"res://Songs/Frenzied Rite/Frenzied Rite (normal).json": "res://Songs/RITEX/RITEX (normal).json",
	"res://Songs/Frenzied Rite/Frenzied Rite.json": "res://Songs/RITEX/RITEX.json",
	"res://Songs/JAKDU/JAKDU (easy).json": "res://Songs/RITEX/RITEX (easy).json",
	"res://Songs/JAKDU/JAKDU (normal).json": "res://Songs/RITEX/RITEX (normal).json",
	"res://Songs/JAKDU/JAKDU.json": "res://Songs/RITEX/RITEX.json",
	"res://Songs/Jump Tape/Jump Tape (easy).json": "res://Songs/Keep Me Jumping/Keep Me Jumping (easy).json",
	"res://Songs/Jump Tape/Jump Tape (normal).json": "res://Songs/Keep Me Jumping/Keep Me Jumping (normal).json",
	"res://Songs/Wanny's Castle/Wanny's Castle (easy).json": "res://Songs/Castle of Drazel/Castle of Drazel (easy).json",
	"res://Songs/Wanny's Castle/Wanny's Castle (normal).json": "res://Songs/Castle of Drazel/Castle of Drazel (normal).json",
}


static func restored_chart_path(path: String) -> String:
	if path.is_empty():
		return path
	var local := ProjectSettings.localize_path(path)
	if not RENAMED_CHARTS.has(local):
		return path
	var renamed: String = RENAMED_CHARTS[local]
	return renamed if path.begins_with("res://") else ProjectSettings.globalize_path(renamed)


static func display_title(directory: String, chart_title: String, library_root: String = ROOT) -> String:
	var folder := ProjectSettings.localize_path(directory).trim_suffix("/")
	if folder.begins_with(ProjectSettings.localize_path(library_root).trim_suffix("/") + "/"):
		return folder.get_file()
	return chart_title


static func cover_path(directory: String) -> String:
	for filename in ["cover.png", "cover.webp", "cover.jpg", "cover.jpeg"]:
		var path := directory.path_join(filename)
		if FileAccess.file_exists(path) or (path.begins_with("res://") and ResourceLoader.exists(path, "Texture2D")):
			return path
	return DEFAULT_COVER


static func load_cover(path: String) -> Texture2D:
	if path.begins_with("res://") and ResourceLoader.exists(path, "Texture2D"):
		var texture := load(path) as Texture2D
		if texture != null:
			return texture
	elif FileAccess.file_exists(path):
		# Charts opened from disk can have artwork outside the project's import cache.
		var image := Image.load_from_file(path)
		if image != null and not image.is_empty():
			return ImageTexture.create_from_image(image)
	return load(DEFAULT_COVER) as Texture2D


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
		var highlights: Dictionary = {}
		for path: String in paths:
			charts.append(_read_track(path, audio_lengths, highlights))
		for chart in charts:
			_set_preview_range(chart, highlights)
		var representative: Dictionary = charts[0]
		for chart in charts:
			if str(chart.error).is_empty():
				representative = chart
				break
		var song := representative.duplicate()
		song["id"] = name.to_lower().replace(" ", "_")
		song["title"] = display_title(folder, str(representative.title), directory)
		song["directory"] = folder
		song["charts"] = charts
		result.append(song)
	return result


static func track(path: String, audio_lengths: Dictionary = {}) -> Dictionary:
	var highlights: Dictionary = {}
	var info := _read_track(path, audio_lengths, highlights)
	_set_preview_range(info, highlights)
	return info


static func _read_track(path: String, audio_lengths: Dictionary, highlights: Dictionary) -> Dictionary:
	var result := TouchChart.read(path)
	var name := path.get_file().get_basename()
	var info := {"path": path, "title": name, "name": name, "cover_path": cover_path(path.get_base_dir()), "error": str(result.error)}
	if not str(result.error).is_empty():
		return info
	var chart: Dictionary = result.chart
	info.title = str(chart.title)
	var audio_path := ProjectSettings.localize_path(TouchChart.audio_path(chart, path))
	if not audio_lengths.has(audio_path):
		var audio := TouchChart.load_audio(audio_path)
		audio_lengths[audio_path] = audio.get_length() if audio != null else -1.0
	if float(audio_lengths[audio_path]) < 0.0:
		info.error = "곡의 음원을 찾을 수 없어요."
		return info
	var notes := 0
	for phrase: Dictionary in chart.phrases:
		notes += TouchChart.playable_notes(phrase).size()
	var difficulty := Difficulty.index_of(chart)
	if difficulty >= 0:
		info.difficulty = Difficulty.IDS[difficulty]
	var level := Difficulty.level_of(chart)
	if level > 0:
		info.difficulty_level = level
	info.artist = str(chart.get("artist", ""))
	info.bpm = float(chart.bpm)
	info.audio_path = audio_path
	info.duration = TouchChart.audio_end_seconds(chart, float(audio_lengths[audio_path]))
	var explicit: Variant = chart.get("highlight_seconds")
	var existing: Dictionary = highlights.get(audio_path, {})
	if (explicit is float or explicit is int) and is_finite(explicit) and explicit >= 0 and not existing.get("authored", false):
		highlights[audio_path] = {"onset": explicit, "authored": true}
	elif existing.is_empty():
		var onset: Variant = BUNDLED_HIGHLIGHTS.data.get(audio_path)
		if onset == null:
			onset = _estimate_highlight(chart, info.duration)
		highlights[audio_path] = {"onset": onset, "authored": false}
	info.phrases = chart.phrases.size()
	info.notes = notes
	return info


static func _estimate_highlight(chart: Dictionary, duration: float) -> float:
	# Consider playable phrase starts in the body of the song. For an unfinished
	# chart with only an intro, use a downbeat about a third into the recording.
	var first_beat := TouchChart.seconds_to_beat(chart, duration * 0.15)
	var last_beat := TouchChart.seconds_to_beat(chart, duration - HIGHLIGHT_LENGTH)
	var preferred := TouchChart.seconds_to_beat(chart, duration * 0.35)
	var best_beat := floorf(preferred / 4.0) * 4.0
	var best_density := 0.0
	for phrase: Dictionary in chart.phrases:
		var beat := float(phrase.show_beat)
		if beat < first_beat or beat > last_beat:
			continue
		var density := TouchChart.playable_notes(phrase).size() / float(phrase.length_beats)
		if density > best_density or (density == best_density and density > 0 and absf(beat - preferred) < absf(best_beat - preferred)):
			best_density = density
			best_beat = beat
	return TouchChart.beat_to_seconds(chart, best_beat)


static func _set_preview_range(info: Dictionary, highlights: Dictionary) -> void:
	if not info.has("audio_path"):
		return
	var duration := float(info.duration)
	var onset := maxf(0.0, float(highlights[info.audio_path].onset))
	if onset >= duration:
		# A chart can end before the shared audio's marker. Use its playable tail.
		onset = maxf(0.0, duration - HIGHLIGHT_LENGTH)
	info.preview_start_seconds = maxf(0.0, onset - PREVIEW_LEAD_IN)
	info.preview_end_seconds = minf(duration, onset + HIGHLIGHT_LENGTH)
