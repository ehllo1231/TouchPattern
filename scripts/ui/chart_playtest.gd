extends PlayerView

signal gui_layout_applied(layout: GuiLayout)

var _listen_end := 0.0
var _layout_hash := ""


func _init() -> void:
	preview_mode = true


func _ready() -> void:
	super._ready()
	hud.pause_button.hide()
	set_process_unhandled_key_input(true)
	# The GUI editor saves from a separate process, even while it keeps focus.
	var watcher := Timer.new()
	watcher.wait_time = 0.2
	watcher.timeout.connect(_reload_saved_layout)
	add_child(watcher)
	watcher.start()


func apply_gui_layout(layout: GuiLayout) -> void:
	super.apply_gui_layout(layout)
	gui_layout_applied.emit(layout)


func _reload_saved_layout(starting: bool = false) -> void:
	if not FileAccess.file_exists(gui_layout_path):
		if starting:
			_layout_hash = ""
			apply_gui_layout(GuiLayout.new())
		return
	var signature := FileAccess.get_md5(gui_layout_path)
	if signature.is_empty() or signature == _layout_hash:
		return
	var saved := GuiLayout.read_existing(gui_layout_path)
	if saved == null:
		return
	_layout_hash = signature
	apply_gui_layout(saved)
	if not starting and session != null and not _visual_phase.is_empty():
		_set_phase(_visual_phase, _visual_phrase, true)
		_show_demo_at(_last_time)


func begin(listening_session: RhythmSession, start: float, end: float) -> void:
	_reload_saved_layout(true)
	chart = listening_session.chart
	_start_seconds = start
	_listen_end = end
	_last_time = start - 0.000001
	_reset_session(listening_session)
	state = "playing"
	input_pad.interactive = not auto_mode
	progress.value = 0.0


func advance_to(time: float) -> void:
	if state == "playing":
		_advance_gameplay(time)
		progress.value = 100.0 * inverse_lerp(_start_seconds, _listen_end, time) if _listen_end > _start_seconds else 100.0


func stop_listening() -> void:
	if state == "playing":
		state = "paused"
		input_pad.interactive = false
		demo_pad.visuals_paused = true
		input_pad.visuals_paused = true
		timing_readout.visuals_paused = true


func shift_pause(delta: float) -> void:
	_start_seconds = maxf(0.0, _start_seconds + delta)
	_listen_end += delta
	_last_time = maxf(0.0, _last_time + delta)


func resume_listening() -> void:
	state = "playing"
	input_pad.interactive = not auto_mode
	demo_pad.visuals_paused = false
	input_pad.visuals_paused = false
	timing_readout.visuals_paused = false


func set_auto(enabled: bool) -> void:
	auto_mode = enabled
	hud.auto_badge.visible = enabled
	input_pad.interactive = state == "playing" and not enabled


func _press(cell: int, event: InputEvent = null) -> void:
	if clock.running and clock.seconds() < _listen_end:
		super._press(cell, event)
