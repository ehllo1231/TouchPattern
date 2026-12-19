extends Control

const Difficulty = preload("res://scripts/ui/chart_difficulty.gd")
const Store = preload("res://scripts/store/rinner_store.gd")

# Diagnostics and explicit chart launches can still enter the player directly.
var skip_frontend := false
var selection_path := "user://song_selection.cfg"
var current_view: Control
var store: Store
var _last_chart_path := ""
var _preferred_difficulty := Difficulty.EASY
var _selection_timer: Timer
var _selection_pending := false


func _ready() -> void:
	theme = AppStyle.make_theme()
	if OS.has_feature("mobile"):
		get_tree().quit_on_go_back = false
	var args := PackedStringArray() if OS.has_feature("play_store") else OS.get_cmdline_user_args()
	var chart_path := TouchChart.SAMPLE
	var chart_index := args.find("--chart")
	if chart_index >= 0 and chart_index + 1 < args.size():
		chart_path = args[chart_index + 1]
	if args.has("--gui-editor"):
		get_tree().root.content_scale_size = Vector2i(1100, 800)
		DisplayServer.window_set_min_size(Vector2i(1000, 740))
		DisplayServer.window_set_size(Vector2i(1180, 900))
		DisplayServer.window_set_title("RINNER · GUI Editor")
		_replace_view(GuiEditor.new())
	elif args.has("--chart-maker"):
		get_tree().root.content_scale_size = Vector2i(480, 900)
		get_window().size = Vector2i(1100, 900)
		var maker := ChartMaker.new()
		maker.initial_path = chart_path
		maker.remember_recent_chart = true
		maker.restore_recent_chart = chart_index < 0
		DisplayServer.window_set_title("RINNER · Chart Maker")
		_replace_view(maker)
	elif skip_frontend or chart_index >= 0 or args.has("--autoplay") or args.has("--auto-mode") or args.has("--start-phrase"):
		var player := PlayerView.new()
		player.initial_path = chart_path
		player.show_song_select = true
		player.song_select_requested.connect(_return_to_library, CONNECT_DEFERRED)
		_last_chart_path = chart_path
		player.autoplay = args.has("--autoplay")
		player.auto_mode = args.has("--auto-mode")
		var start_index := args.find("--start-phrase")
		if start_index >= 0 and start_index + 1 < args.size() and args[start_index + 1].is_valid_int():
			player.initial_phrase = int(args[start_index + 1])
		DisplayServer.window_set_title("RINNER")
		_replace_view(player)
	else:
		store = Store.new()
		add_child(store)
		if not selection_path.is_empty():
			_setup_selection()
		_show_front()


func _setup_selection() -> void:
	var saved := ConfigFile.new()
	if saved.load(selection_path) == OK:
		var tier := Difficulty.IDS.find(str(saved.get_value("selection", "difficulty", "")))
		if tier >= 0:
			_preferred_difficulty = tier
			_last_chart_path = str(saved.get_value("selection", "chart_path", ""))
	# Coalesce rapid taps and songs passed during a swipe.
	_selection_timer = Timer.new()
	_selection_timer.one_shot = true
	_selection_timer.wait_time = 0.25
	_selection_timer.timeout.connect(_save_selection)
	add_child(_selection_timer, false, Node.INTERNAL_MODE_BACK)


func _remember_selection() -> void:
	var front := current_view as FrontMenu
	if not front.dial.is_visible_in_tree():
		return
	var song := front.dial.selected
	var chart := front.dial.chart_index(song)
	if chart < 0:
		return
	var path: String = front.tracks[song].charts[chart].path
	if path == _last_chart_path and front.dial.preferred_difficulty == _preferred_difficulty:
		return
	# The visible chart may be a fallback for a higher tier on the other songs.
	_last_chart_path = path
	_preferred_difficulty = front.dial.preferred_difficulty
	_selection_pending = true
	_selection_timer.start()


func _save_selection() -> void:
	if not _selection_pending:
		return
	var saved := ConfigFile.new()
	saved.set_value("selection", "chart_path", _last_chart_path)
	saved.set_value("selection", "difficulty", Difficulty.IDS[_preferred_difficulty])
	var error := saved.save(selection_path + ".tmp")
	if error == OK:
		error = DirAccess.rename_absolute(selection_path + ".tmp", selection_path)
	if error == OK:
		_selection_pending = false
	else:
		push_warning("마지막 선곡 저장 실패: " + error_string(error))


func _exit_tree() -> void:
	_save_selection()


func _return_to_library(tap_position: Vector2) -> void:
	var key := (current_view as PlayerView).select_confirm_key
	_show_front(true)
	(current_view as FrontMenu).dial.ignore_repeated_return_input(tap_position, key)


func _show_front(songs: bool = false) -> void:
	DisplayServer.window_set_title("RINNER")
	var front := FrontMenu.new()
	front.store = store
	front.start_in_library = songs
	front.return_chart_path = SongLibrary.restored_chart_path(_last_chart_path)
	front.return_difficulty = _preferred_difficulty
	front.play_requested.connect(_play_song)
	_replace_view(front)
	if _selection_timer:
		front.dial.visibility_changed.connect(_remember_selection)
		front.dial.selection_changed.connect(_remember_selection.unbind(1))
		front.dial.chart_changed.connect(_remember_selection.unbind(2))


func _play_song(path: String) -> void:
	if store and not store.can_play(path):
		return
	_save_selection()
	_last_chart_path = path
	if current_view is FrontMenu:
		_preferred_difficulty = current_view.dial.preferred_difficulty
	var player := PlayerView.new()
	player.initial_path = path
	player.autoplay = true
	player.save_best_record = true
	player.show_song_select = true
	player.song_select_requested.connect(_return_to_library, CONNECT_DEFERRED)
	_replace_view(player)


func _replace_view(view: Control) -> void:
	if is_instance_valid(current_view):
		if current_view is PlayerView:
			current_view.clock.stop()
			current_view.note_sounds.stop()
		remove_child(current_view)
		current_view.queue_free()
	current_view = view
	add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_WM_CLOSE_REQUEST]:
		_save_selection()
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if current_view is PlayerView:
		current_view.back()
	elif current_view is FrontMenu:
		if current_view.screen == "songs":
			current_view.go_back()
		elif not current_view._switching:
			get_tree().quit()
