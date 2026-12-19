extends SceneTree
## Run the game or GUI editor with real input events. See tools/ui_replay.md.

const OUTPUT := "res://.tools/diagnostics/ui"
const CAPTURE_BYTES := 128 * 1024 * 1024
const ARITY := {
	"shot": 1, "wait": 1, "size": 2, "frames": 3, "record": 0, "save": 1,
	"key": 1, "keydown": 1, "keyup": 1, "chord": 2,
	"move": 2, "click": 2, "down": 2, "up": 2, "wheel": 3,
	"tap": 2, "touch": 2, "drag": 2, "release": 2,
}

var output: String
var profile: String
var steps: Array[PackedStringArray] = []
var timeline: Array[Dictionary] = []
var samples := {}
var used_bytes := 0
var start_ms := 0
var series := ""
var series_end := 0
var next_frame := 0.0
var interval := 0.0
var held := false
var cursor := Vector2.ZERO
var recorder := AudioEffectRecord.new()
var failure := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2 or not _valid_name(args[0]):
		printerr('Usage: godot --path . --script tools/ui_replay.gd -- NAME "key Enter; wait 0.6; shot songs" [--gui-editor] [--profile NAME] [--select CHART] [--seed fc|ap|clear CHART]')
		quit(2)
		return
	var script := args[1]
	if script.begins_with("@"):
		script = FileAccess.get_file_as_string(script.substr(1))
	if not _parse(script) or DisplayServer.get_name() == "headless":
		printerr("Invalid steps or missing display. Use a rendering driver. See tools/ui_replay.md")
		quit(2)
		return
	var run_id := "%d-%d" % [int(Time.get_unix_time_from_system()), OS.get_process_id()]
	output = OUTPUT.path_join(args[0]).path_join(run_id)
	if not _prepare(args.slice(2), run_id):
		printerr("Invalid options, chart or test profile. See tools/ui_replay.md")
		quit(2)
		return
	var replay := FileAccess.open(output.path_join("steps.txt"), FileAccess.WRITE)
	if not replay:
		printerr("Cannot write steps.txt")
		quit(1)
		return
	for step in steps:
		replay.store_line(" ".join(step))
	replay.close()

	# Install overrides before the main scene or its children reach _ready.
	node_added.connect(_use_profile)
	if change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene")) != OK:
		quit(1)
		return
	await scene_changed
	await RenderingServer.frame_post_draw
	await process_frame
	start_ms = Time.get_ticks_msec()
	RenderingServer.frame_post_draw.connect(_capture_series)
	print("UI replay: ", output)
	for step in steps:
		timeline.append({"ms": _now(), "input": " ".join(step)})
		await _execute(step)
		if not failure.is_empty():
			break
	while not series.is_empty() and failure.is_empty():
		await process_frame
	RenderingServer.frame_post_draw.disconnect(_capture_series)
	if recorder.is_recording_active():
		_stop_recording()
	unload_current_scene()
	await process_frame

	# Write after the timed inputs so PNG encoding cannot hide a transition.
	for file: String in samples:
		if samples[file].save_png(output.path_join(file)) != OK:
			failure = "Could not save " + file
	var manifest := {"args": args, "profile": profile, "events": timeline, "error": failure}
	var log_file := FileAccess.open(output.path_join("run.json"), FileAccess.WRITE)
	if log_file:
		log_file.store_string(JSON.stringify(manifest, "\t"))
	else:
		failure = "Cannot write run.json"
	if not failure.is_empty():
		printerr(failure)
	await create_timer(0.15).timeout
	quit(0 if failure.is_empty() else 1)


func _valid_name(value: String) -> bool:
	return not value.begins_with("-") and value.replace("-", "_").is_valid_ascii_identifier()


func _parse(script: String) -> bool:
	var names := {}
	var recording := false
	for line in script.replace("\n", ";").split(";", false):
		var a := line.strip_edges().split(" ", false)
		if a.is_empty():
			continue
		var cmd := a[0]
		var finger := cmd in ["tap", "touch", "drag", "release"] and a.size() == 4
		if not ARITY.has(cmd) or a.size() != ARITY[cmd] + 1 + int(finger):
			printerr("Invalid command: ", line)
			return false
		if cmd in ["frames", "shot", "save"]:
			if not _valid_name(a[1]) or names.has(a[1]):
				return false
			names[a[1]] = true
		if cmd in ["record", "save"]:
			if recording == (cmd == "record"):
				return false
			recording = not recording
		elif cmd in ["key", "keydown", "keyup", "chord"]:
			if OS.find_keycode_from_string(a[-1]) in [KEY_NONE, KEY_UNKNOWN]:
				return false
			if cmd == "chord" and a[1] not in ["ctrl", "shift", "alt"]:
				return false
		elif cmd in ["wait", "frames"]:
			for value in a.slice(2 if cmd == "frames" else 1):
				if not value.is_valid_float() or not is_finite(float(value)) or float(value) <= 0:
					return false
		elif cmd != "shot":
			for value in a.slice(1):
				if not value.is_valid_int():
					return false
			if cmd == "size" and (int(a[1]) <= 0 or int(a[2]) <= 0):
				return false
			if finger and int(a[3]) < 0:
				return false
		steps.append(a)
	return not steps.is_empty() and not recording


func _prepare(options: PackedStringArray, run_id: String) -> bool:
	var profile_name := run_id
	var selection := ""
	var seeds := {}
	while not options.is_empty():
		match options[0]:
			"--gui-editor":
				options = options.slice(1)
			"--profile" when options.size() >= 2 and _valid_name(options[1]):
				profile_name = options[1]
				options = options.slice(2)
			"--select" when options.size() >= 2:
				selection = options[1]
				options = options.slice(2)
			"--seed" when options.size() >= 3 and options[1] in ["fc", "ap", "clear"]:
				seeds[options[2]] = options[1]
				options = options.slice(3)
			_:
				return false
	profile = OUTPUT.path_join("profiles").path_join(profile_name)
	for folder in [output, profile.path_join("records")]:
		if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder)) != OK:
			return false
	var layout := profile.path_join("layout.tres")
	if not FileAccess.file_exists(layout) and ResourceSaver.save(GuiLayout.read(), layout) != OK:
		return false
	if not selection.is_empty():
		if not _chart_path(selection):
			return false
		var track := SongLibrary.track(selection)
		if not str(track.error).is_empty():
			return false
		var saved := ConfigFile.new()
		saved.set_value("selection", "chart_path", selection)
		saved.set_value("selection", "difficulty", track.get("difficulty", "easy"))
		if saved.save(profile.path_join("selection.cfg")) != OK:
			return false
	for path: String in seeds:
		if not _chart_path(path) or not _seed(path, seeds[path]):
			return false
	return true


func _chart_path(path: String) -> bool:
	return path.begins_with(SongLibrary.ROOT + "/") and path.simplify_path() == path and path.ends_with(".json")


func _seed(path: String, kind: String) -> bool:
	var info := SongLibrary.track(path)
	if not str(info.error).is_empty() or info.notes < 1:
		return false
	var total := int(info.notes) * 1000
	var points := total if kind == "ap" else total - (300 if kind == "fc" else 1000)
	var grade := {"fc": RhythmSession.Achievement.FULL_COMBO, "ap": RhythmSession.Achievement.ALL_PERFECT,
			"clear": RhythmSession.Achievement.NONE}
	var clear: String = FrontMenu.BestRecords.CLEAR_NAMES[grade[kind]]
	var file := ConfigFile.new()
	file.set_value("play", "record", {"clear": clear, "score": points, "accuracy": 100.0 * points / total})
	return file.save(profile.path_join("records").path_join(path.sha256_text() + ".cfg")) == OK


func _use_profile(node: Node) -> void:
	if node.get_script() == preload("res://scripts/app.gd"):
		node.selection_path = profile.path_join("selection.cfg")
	if node is PlayerView or node is NoteSounds:
		node.preferences_path = profile.path_join("settings.cfg")
	if node is GuiEditor:
		node.layout_path = profile.path_join("layout.tres")
	if node is FrontMenu or node is PlayerView:
		node.gui_layout_path = profile.path_join("layout.tres")
	if node is FrontMenu:
		node.records_directory = profile.path_join("records")
	if node is PlayerView:
		node.save_best_record = false


func _now() -> int:
	return Time.get_ticks_msec() - start_ms


func _capture_series() -> void:
	if series.is_empty():
		return
	var now := _now()
	if now >= series_end:
		series = ""
	elif now >= next_frame:
		_capture("%s_%06dms" % [series, now], now)
		next_frame += interval * (1 + floor((now - next_frame) / interval))


func _capture(name: String, now: int) -> void:
	var image := root.get_texture().get_image()
	used_bytes += image.get_data_size()
	if used_bytes > CAPTURE_BYTES:
		failure = "Capture exceeds 128 MiB. Shorten the series or reduce the frame rate."
		return
	var file := name + ".png"
	if samples.has(file):
		failure = "Duplicate capture: " + file
		return
	samples[file] = image
	timeline.append({"ms": now, "file": file, "size": "%dx%d" % [image.get_width(), image.get_height()]})


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _stop_recording() -> AudioStreamWAV:
	recorder.set_recording_active(false)
	var mix := recorder.get_recording()
	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	return mix


func _execute(a: PackedStringArray) -> void:
	var cmd := a[0]
	match cmd:
		"wait":
			var until := _now() + ceili(float(a[1]) * 1000.0)
			while _now() < until and failure.is_empty():
				await process_frame
		"size":
			root.borderless = true
			root.size = Vector2i(int(a[1]), int(a[2]))
			await create_timer(0.2).timeout
		"shot":
			await RenderingServer.frame_post_draw
			_capture(a[1], _now())
		"frames":
			if not series.is_empty() and _now() < series_end:
				failure = "Overlapping frame series. Wait for the previous series to finish."
				return
			series = a[1]
			next_frame = _now()
			series_end = _now() + ceili(1000.0 * float(a[2]))
			interval = 1000.0 / float(a[3])
		"record":
			AudioServer.add_bus_effect(0, recorder)
			recorder.set_recording_active(true)
		"save":
			var mix := _stop_recording()
			if not mix or mix.save_to_wav(output.path_join(a[1] + ".wav")) != OK:
				failure = "Audio capture failed."
		"key", "keydown", "keyup", "chord":
			var key := InputEventKey.new()
			key.keycode = OS.find_keycode_from_string(a[-1])
			key.physical_keycode = key.keycode
			if a[-1].length() == 1:
				key.unicode = a[-1].unicode_at(0)
			key.ctrl_pressed = cmd == "chord" and a[1] == "ctrl"
			key.shift_pressed = cmd == "chord" and a[1] == "shift"
			key.alt_pressed = cmd == "chord" and a[1] == "alt"
			key.pressed = cmd != "keyup"
			_send(key)
			if cmd in ["key", "chord"]:
				await process_frame
				key = key.duplicate()
				key.pressed = false
				_send(key)
		"move", "click", "down", "up", "wheel":
			var move := InputEventMouseMotion.new()
			move.position = Vector2(float(a[1]), float(a[2]))
			move.global_position = move.position
			move.relative = move.position - cursor
			move.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
			cursor = move.position
			_send(move)
			if cmd == "move":
				return
			var count := int(a[3]) if cmd == "wheel" else 1
			for i in absi(count):
				var button := InputEventMouseButton.new()
				button.position = cursor
				button.global_position = cursor
				button.pressed = cmd != "up"
				if cmd == "wheel":
					button.button_index = MOUSE_BUTTON_WHEEL_UP if count > 0 else MOUSE_BUTTON_WHEEL_DOWN
				else:
					button.button_index = MOUSE_BUTTON_LEFT
					held = button.pressed
				button.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
				_send(button)
				if cmd in ["click", "wheel"]:
					await process_frame
					button = button.duplicate()
					button.pressed = false
					if cmd == "click":
						held = false
						button.button_mask = 0
					_send(button)
		"tap", "touch", "drag", "release":
			var point := Vector2(float(a[1]), float(a[2]))
			var finger := int(a[3]) if a.size() == 4 else 0
			if cmd == "drag":
				var drag := InputEventScreenDrag.new()
				drag.position = point
				drag.index = finger
				_send(drag)
			else:
				var tap := InputEventScreenTouch.new()
				tap.position = point
				tap.index = finger
				tap.pressed = cmd != "release"
				_send(tap)
				if cmd == "tap":
					await process_frame
					tap = tap.duplicate()
					tap.pressed = false
					_send(tap)
