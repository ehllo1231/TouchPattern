extends RefCounted

const DIRECTORY := "user://best_records"
const RANK_MINIMUMS := {"S": 95, "A": 90, "B": 80, "C": 70, "D": 0}


static func read_record(chart_path: String, directory := DIRECTORY) -> Dictionary:
	var path := directory.path_join(chart_path.sha256_text() + ".cfg")
	var file := ConfigFile.new()
	if file.load(path) != OK:
		var previous: Variant = SongLibrary.RENAMED_CHARTS.find_key(chart_path)
		if previous == null or file.load(directory.path_join(previous.sha256_text() + ".cfg")) != OK:
			return {}
	var record: Dictionary = file.get_value("play", "record", {})
	return record


static func save_run(chart_path: String, session: RhythmSession, directory := DIRECTORY) -> void:
	if session.notes.is_empty() or session.resolved != session.notes.size():
		return
	var accuracy := session.accuracy()
	var previous := read_record(chart_path, directory)
	if not previous.is_empty():
		if previous.score > session.score or (previous.score == session.score and previous.accuracy >= accuracy):
			return
	var clear := "완주"
	match session.achievement():
		RhythmSession.Achievement.ALL_PERFECT: clear = "퍼펙트"
		RhythmSession.Achievement.FULL_COMBO: clear = "풀 콤보"
	var file := ConfigFile.new()
	file.set_value("play", "record", {"score": session.score, "accuracy": accuracy, "clear": clear})
	var path := directory.path_join(chart_path.sha256_text() + ".cfg")
	var error := DirAccess.make_dir_recursive_absolute(directory)
	if error == OK:
		error = file.save(path + ".tmp")
	if error == OK:
		error = DirAccess.rename_absolute(path + ".tmp", path)
	if error != OK:
		push_warning("최고 기록 저장 실패: " + error_string(error))


static func rank_for(accuracy: float) -> String:
	for rank: String in RANK_MINIMUMS:
		if accuracy >= RANK_MINIMUMS[rank]:
			return rank
	return "D"
