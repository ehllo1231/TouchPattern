class_name PlayerView
extends Control

signal song_select_requested(tap_position: Vector2)
signal manual_note_pressed
signal manual_hit_confirmed(event: InputEvent)

const KEY_CELLS := {KEY_U: 0, KEY_I: 1, KEY_J: 2, KEY_K: 3}
const DESIGN_SIZE := Vector2(540, 960)
const BACKDROP_SHADER = preload("res://scripts/ui/game_backdrop.gdshader")
const ResultScreen = preload("res://scripts/ui/result_screen.gd")

var initial_path := TouchChart.SAMPLE
var initial_phrase := -1
var autoplay := false
var auto_mode := false
var show_song_select := false
var save_best_record := false
var preview_mode := false
var gui_layout_path := GuiLayout.PATH
var gui_layout: GuiLayout
var chart_path := ""
var chart: Dictionary = {}
var stream: AudioStream
var session: RhythmSession
var clock: SongClock
var note_sounds := NoteSounds.new()
var note_sound_check := CheckBox.new()
var note_volume: NoteVolumeControl
var hit_vibration := HitVibration.new()
var vibration_control: HitVibrationControl
var preferences_path := "user://settings.cfg"
var detailed_judgment := false
var detailed_judgment_check := CheckBox.new()
var timing_readout := TimingReadout.new()
var transition_warning := TransitionWarning.new()
var state := "ready"
var offset_ms := 0.0
var av_offset_ms := 0.0
var _last_time := -1000.0
var _last_sound_time := -1000.0
var _start_seconds := 0.0
var _session_start_beat := -INF
var _visual_phase := ""
var _visual_phrase := -1
var _judging_finished := false
var _music_finished := false
var demo_pad := GameGrid.new()
var repeat_indicators := preload("res://scripts/ui/repeat_note_indicators.gd").new()
var _demo_onsets := PackedFloat64Array([-INF, -INF, -INF, -INF])
var input_pad := GameGrid.new()
var hud := GameHUD.new()
var progress: ProgressBar
var decor := StageDecor.new()
var snow := preload("res://scripts/ui/chart_snow.gd").new()
var stage := Control.new()
var title_label: Label
var detail_label: Label
var menu := Control.new()
var menu_surface := Control.new()
var menu_scroller := ScrollContainer.new()
var menu_error: Label
var start_button: Button
var settings_button: Button
var song_select_button: Button
var settings_panel := VBoxContainer.new()
var timing_spin := SpinBox.new()
var av_sync_spin := SpinBox.new()
var pause_sheet := preload("res://scripts/ui/pause_sheet.gd").new()
var result_screen: ResultScreen
var _select_tap_position := Vector2.INF
var select_confirm_key: Key = KEY_NONE
var menu_dim := ColorRect.new()
var _pause_backdrop := Control.new()
var _pause_blur_material := ShaderMaterial.new()
var summary_column := VBoxContainer.new()


func _ready() -> void:
	if clock == null:
		clock = SongClock.new()
		add_child(clock)
		clock.player.finished.connect(_on_music_finished)
	add_child(note_sounds)
	var settings := ConfigFile.new()
	settings.load(preferences_path)
	offset_ms = float(settings.get_value("timing", "offset_ms", 0.0))
	av_offset_ms = clampf(float(settings.get_value("timing", "av_offset_ms", 0.0)), -500.0, 500.0)
	detailed_judgment = bool(settings.get_value("display", "detailed_judgment", false))
	hit_vibration.strength_percent = float(settings.get_value("haptics", "strength_percent", 0.0))
	manual_hit_confirmed.connect(hit_vibration.play)
	_build_ui()
	apply_gui_layout(GuiLayout.read(gui_layout_path))
	if preview_mode:
		menu.hide()
		menu.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
		pause_sheet.set_process_input(false)
		set_process(false)
		set_process_unhandled_key_input(false)
		hud.pause_button.disabled = true
		return
	manual_note_pressed.connect(note_sounds.play_input)
	_load_chart(initial_path, initial_phrase)
	if autoplay and not chart.is_empty():
		_start()


func _build_ui() -> void:
	# Background, stage decoration, grids, HUD, and modal UI are independent layers.
	var background := ColorRect.new()
	background.name = "Background"
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var backdrop_material := ShaderMaterial.new()
	backdrop_material.shader = BACKDROP_SHADER
	background.material = backdrop_material
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.name = "GameplayStage"
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	stage.add_child(snow)
	decor.name = "StageDecoration"
	decor.size = DESIGN_SIZE
	stage.add_child(decor)
	demo_pad.name = "DemonstrationGrid"
	demo_pad.position = Vector2(140, 238)
	demo_pad.size = Vector2(260, 260)
	demo_pad.accent = GameGrid.VIOLET
	demo_pad.mouse_default_cursor_shape = Control.CURSOR_ARROW
	stage.add_child(demo_pad)
	demo_pad.add_child(repeat_indicators)
	input_pad.name = "PlayerGrid"
	input_pad.position = Vector2(140, 582)
	input_pad.size = demo_pad.size
	input_pad.accent = GameGrid.TEAL
	input_pad.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	input_pad.cell_input.connect(_press)
	stage.add_child(input_pad)
	timing_readout.name = "DetailedJudgment"
	timing_readout.size = TimingReadout.BASE_SIZE
	stage.add_child(timing_readout)
	stage.add_child(transition_warning)
	transition_warning.light_changed.connect(demo_pad.set_warning_reflection)
	transition_warning.visibility_changed.connect(_position_timing_readout)
	hud.name = "HUD"
	hud.size = Vector2(540, 160)
	hud.pause_requested.connect(_pause)
	stage.add_child(hud)
	hud.auto_badge.visible = auto_mode
	progress = hud.progress
	_build_menu()
	resized.connect(_layout_ui)
	_layout_ui()


func _build_menu() -> void:
	menu.name = "PauseMenu"
	menu.z_index = 20
	add_child(menu)
	menu.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_pause_backdrop()
	menu_dim.color = Color(0.027, 0.025, 0.047, 0.88)
	menu.add_child(menu_dim)
	menu_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	menu_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(menu_surface)
	menu_scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	menu_scroller.follow_focus = true
	menu_surface.add_child(menu_scroller)
	menu_scroller.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var padding := MarginContainer.new()
	padding.custom_minimum_size = Vector2(0, DESIGN_SIZE.y)
	padding.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	padding.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		padding.add_theme_constant_override("margin_" + side, 24)
	menu_scroller.add_child(padding)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	padding.add_child(center)
	var card := PanelContainer.new()
	card.custom_minimum_size.x = 440
	var style := AppStyle.box(Color("171623"), 24, Color("3a304e"))
	style.content_margin_left = 28
	style.content_margin_right = 28
	style.content_margin_top = 28
	style.content_margin_bottom = 24
	card.add_theme_stylebox_override("panel", style)
	center.add_child(card)
	summary_column.add_theme_constant_override("separation", 14)
	card.add_child(summary_column)
	var brand := AppStyle.label("R I N N E R", 13, GameGrid.VIOLET)
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary_column.add_child(brand)
	var menu_heading := AppStyle.label("RINNER", 28, Color("eee7fa"))
	menu_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary_column.add_child(menu_heading)
	title_label = AppStyle.label("", 20)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	summary_column.add_child(title_label)
	detail_label = AppStyle.label("", 14, AppStyle.MUTED)
	detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	detail_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	summary_column.add_child(detail_label)
	menu_error = AppStyle.label("", 15, AppStyle.RED)
	menu_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_error.visible = false
	summary_column.add_child(menu_error)
	start_button = _menu_button("시작하기", _toggle, true)
	summary_column.add_child(start_button)
	settings_button = _menu_button("소리 · 타이밍 설정", _show_settings)
	summary_column.add_child(settings_button)
	settings_panel.add_theme_constant_override("separation", 12)
	settings_panel.visible = false
	summary_column.add_child(settings_panel)
	_build_settings()
	song_select_button = _menu_button("곡 선택으로", _return_to_songs)
	song_select_button.gui_input.connect(_track_select_input.bind(song_select_button))
	song_select_button.visible = show_song_select
	summary_column.add_child(song_select_button)
	menu_surface.add_child(pause_sheet)
	pause_sheet.resume_button.pressed.connect(_toggle)
	pause_sheet.restart_button.pressed.connect(_start)
	pause_sheet.select_button.gui_input.connect(_track_select_input.bind(pause_sheet.select_button))
	pause_sheet.select_button.pressed.connect(_return_to_songs)
	pause_sheet.settings_button.pressed.connect(_show_settings)
	pause_sheet.back_button.pressed.connect(_show_settings)
	settings_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pause_sheet.hide()


func _build_pause_backdrop() -> void:
	_pause_backdrop.name = "PausedGameplay"
	_pause_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu.add_child(_pause_backdrop)
	_pause_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Copy only while paused, after the stage and before any menu or decoration.
	var capture := BackBufferCopy.new()
	capture.name = "CaptureStageAndHUD"
	capture.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	_pause_backdrop.add_child(capture)
	var blur := ColorRect.new()
	_pause_blur_material.shader = preload("res://scripts/ui/pause_stage_blur.gdshader")
	blur.material = _pause_blur_material
	blur.name = "Blur"
	var dim := ColorRect.new()
	dim.name = "IndigoDim"
	dim.color = Color(0.022, 0.030, 0.066, 0.56)
	var corners := ColorRect.new()
	corners.name = "CornerLight"
	var corner_material := ShaderMaterial.new()
	corner_material.shader = preload("res://scripts/ui/pause_corner_light.gdshader")
	corners.material = corner_material
	for layer in [blur, dim, corners]:
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_pause_backdrop.add_child(layer)
		layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _menu_button(text: String, action: Callable, primary: bool = false) -> Button:
	var button := AppStyle.button(text, action)
	button.custom_minimum_size.y = 76
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 18)
	var fill := Color("a98bd5") if primary else Color("211e2e")
	var ink := Color("171121") if primary else Color("e1d9ed")
	button.add_theme_stylebox_override("normal", AppStyle.box(fill, 12, Color.TRANSPARENT if primary else Color("3d334e")))
	button.add_theme_stylebox_override("hover", AppStyle.box(fill.lightened(0.09), 12, GameGrid.VIOLET))
	button.add_theme_stylebox_override("pressed", AppStyle.box(fill.darkened(0.12), 12, GameGrid.VIOLET))
	for button_state in ["font_color", "font_hover_color", "font_pressed_color"]:
		button.add_theme_color_override(button_state, ink)
	return button


func _build_settings() -> void:
	var detailed_row := HBoxContainer.new()
	settings_panel.add_child(detailed_row)
	detailed_judgment_check.text = "상세 판정 보기"
	detailed_judgment_check.focus_mode = Control.FOCUS_ALL
	detailed_judgment_check.button_pressed = detailed_judgment
	detailed_judgment_check.custom_minimum_size.y = 76
	detailed_judgment_check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detailed_judgment_check.add_theme_font_size_override("font_size", 16)
	for checkbox_state in ["normal", "hover", "pressed", "hover_pressed"]:
		detailed_judgment_check.add_theme_stylebox_override(checkbox_state, StyleBoxEmpty.new())
	detailed_judgment_check.toggled.connect(_set_detailed_judgment)
	detailed_row.add_child(detailed_judgment_check)
	var direction_hint := AppStyle.label("− 빠름 · + 늦음", 17, AppStyle.MUTED)
	direction_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	detailed_row.add_child(direction_hint)
	var sound_row := HBoxContainer.new()
	sound_row.add_theme_constant_override("separation", 8)
	settings_panel.add_child(sound_row)
	note_sound_check.text = "노트 효과음"
	note_sound_check.button_pressed = note_sounds.enabled
	note_sound_check.focus_mode = Control.FOCUS_ALL
	note_sound_check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note_sound_check.custom_minimum_size.y = 76
	note_sound_check.add_theme_font_size_override("font_size", 16)
	for checkbox_state in ["normal", "hover", "pressed", "hover_pressed"]:
		note_sound_check.add_theme_stylebox_override(checkbox_state, StyleBoxEmpty.new())
	note_sound_check.toggled.connect(note_sounds.set_enabled)
	note_sounds.enabled_changed.connect(note_sound_check.set_pressed_no_signal)
	sound_row.add_child(note_sound_check)
	note_volume = NoteVolumeControl.new(note_sounds)
	note_volume.slider.custom_minimum_size = Vector2(110, 76)
	note_volume.slider.focus_mode = Control.FOCUS_ALL
	note_volume.value_label.add_theme_font_size_override("font_size", 18)
	note_volume.value_label.custom_minimum_size.x = 52
	sound_row.add_child(note_volume)
	vibration_control = HitVibrationControl.new(hit_vibration, preferences_path)
	vibration_control.slider.focus_mode = Control.FOCUS_ALL
	vibration_control.value_label.add_theme_font_size_override("font_size", 18)
	vibration_control.value_label.custom_minimum_size.x = 52
	settings_panel.add_child(vibration_control)
	var timing_row := HBoxContainer.new()
	settings_panel.add_child(timing_row)
	var timing_caption := AppStyle.label("입력 판정 보정", 16, AppStyle.MUTED)
	timing_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timing_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	timing_row.add_child(timing_caption)
	timing_spin.min_value = -250
	timing_spin.max_value = 250
	timing_spin.step = 5
	timing_spin.suffix = " ms"
	timing_spin.value = offset_ms
	timing_spin.custom_minimum_size = Vector2(172, 76)
	timing_spin.add_theme_font_size_override("font_size", 16)
	timing_spin.value_changed.connect(_save_offset)
	timing_row.add_child(timing_spin)
	var hint := AppStyle.label("입력이 늦으면 + 방향으로 조정하세요.", 17, AppStyle.MUTED)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_panel.add_child(hint)
	var sync_row := HBoxContainer.new()
	settings_panel.add_child(sync_row)
	var sync_caption := AppStyle.label("음악·화면 싱크", 16, AppStyle.MUTED)
	sync_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sync_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sync_row.add_child(sync_caption)
	av_sync_spin.min_value = -500
	av_sync_spin.max_value = 500
	av_sync_spin.step = 1
	av_sync_spin.suffix = " ms"
	av_sync_spin.value = av_offset_ms
	av_sync_spin.custom_minimum_size = timing_spin.custom_minimum_size
	av_sync_spin.add_theme_font_size_override("font_size", 16)
	av_sync_spin.value_changed.connect(_save_av_offset)
	sync_row.add_child(av_sync_spin)
	var sync_hint := AppStyle.label("화면이 음악보다 빠르면 +로 조정하세요.", 17, AppStyle.MUTED)
	sync_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_panel.add_child(sync_hint)


func apply_gui_layout(layout: GuiLayout) -> void:
	gui_layout = layout
	if result_screen != null:
		result_screen.apply_gui_layout(layout)
	pause_sheet.apply_gui_layout(layout)
	repeat_indicators.apply_layout(layout)
	demo_pad.size = Vector2.ONE * layout.demo_grid_size
	demo_pad.position = Vector2(270, 368) - demo_pad.size * 0.5
	input_pad.size = Vector2.ONE * layout.play_grid_size
	input_pad.position = Vector2(270, 712) - input_pad.size * 0.5
	transition_warning.configure(layout, demo_pad.get_rect())
	_position_timing_readout()
	decor.configure(layout, Vector2(demo_pad.position.y + demo_pad.size.y, input_pad.position.y))
	if not preview_mode and not _visual_phase.is_empty():
		_set_phase(_visual_phase, _visual_phrase, true)
		if state in ["playing", "paused"]:
			_show_demo_at(_last_time)


func set_pause_preview(active: bool) -> void:
	if not preview_mode:
		return
	if active:
		var sample := TouchChart.read(TouchChart.SAMPLE)
		var song := TouchChart.playback_title(sample.chart) if sample.has("chart") else ""
		pause_sheet.present(song, true)
		menu_dim.hide()
		menu_scroller.hide()
	_pause_backdrop.visible = active
	pause_sheet.visible = active
	menu.visible = active


func _position_timing_readout() -> void:
	var scale_factor := gui_layout.timing_scale_percent / 100.0
	var bounds := TimingReadout.BASE_SIZE * scale_factor
	var center := Vector2(DESIGN_SIZE.x * 0.5, maxf(148.0, demo_pad.position.y - 70.0) + TimingReadout.BASE_SIZE.y * 0.5)
	center += Vector2(gui_layout.timing_offset_x, gui_layout.timing_offset_y)
	var origin := (center - bounds * 0.5).clamp(Vector2.ZERO, DESIGN_SIZE - bounds)
	# Only move a readout that would overlap the warning, then restore it when the warning clears.
	if transition_warning.visible and Rect2(origin, bounds).intersects(transition_warning.get_rect().grow(8.0)):
		scale_factor = minf(scale_factor, 0.82)
		origin.x = 10.0 if center.x <= DESIGN_SIZE.x * 0.5 else DESIGN_SIZE.x - TimingReadout.BASE_SIZE.x * scale_factor - 10.0
	timing_readout.position = origin
	timing_readout.scale = Vector2.ONE * scale_factor


func _layout_ui() -> void:
	var factor := minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y)
	factor = maxf(0.01, factor)
	for surface in [stage, menu_surface]:
		surface.size = DESIGN_SIZE
		surface.scale = Vector2.ONE * factor
		surface.position = (size - DESIGN_SIZE * factor) * 0.5
	pause_sheet.fit(size / factor)
	_pause_blur_material.set_shader_parameter("stage_width_uv", DESIGN_SIZE.x * factor / maxf(size.x, 1.0))


func _load_chart(path: String, from_phrase: int = -1) -> void:
	var result := TouchChart.read(path)
	if not str(result.error).is_empty():
		_message(str(result.error), AppStyle.RED)
		return
	var data: Dictionary = result.chart
	var audio := TouchChart.load_audio(TouchChart.audio_path(data, path))
	if audio == null:
		_message("음원을 열 수 없어요. WAV / OGG / MP3 경로를 확인해 주세요.", AppStyle.RED)
		return
	clock.stop()
	chart = data
	chart_path = path
	stream = audio
	_start_seconds = 0.0
	_session_start_beat = -INF
	if from_phrase >= 0 and from_phrase < chart.phrases.size():
		_session_start_beat = float(chart.phrases[from_phrase].show_beat)
		_start_seconds = TransitionWarning.section_start_seconds(chart, chart.phrases[from_phrase])
	state = "ready"
	title_label.text = TouchChart.playback_title(chart)
	detail_label.text = "%s · %s BPM%s" % [str(chart.get("artist", "TouchPattern")), str(chart.bpm), " · AUTO" if auto_mode else ""]
	timing_spin.set_value_no_signal(offset_ms)
	_reset_session()
	var music_end := _music_end_seconds()
	var auto_times := PackedFloat64Array()
	if auto_mode and note_sounds.config.input_enabled:
		for note in session.notes:
			if note.time >= 0.0 and note.time < music_end:
				auto_times.append(note.time)
	note_sounds.prepare_demo_mix(stream, session.demo_times, music_end, false, auto_times)
	progress.value = 0.0
	var first := from_phrase if from_phrase >= 0 and from_phrase < chart.phrases.size() else 0
	_set_phase("wait" if chart.phrases[first].get("rest", false) else "demo", first)
	menu_error.visible = false
	_show_menu()


func _reset_session(listening_session: RhythmSession = null) -> void:
	decor.clear_beat()
	snow.configure(chart)
	note_sounds.stop()
	_judging_finished = false
	_music_finished = false
	session = listening_session if listening_session != null else RhythmSession.new(chart, _session_start_beat)
	repeat_indicators.configure(session)
	session.judged.connect(_judged)
	demo_pad.visuals_paused = false
	input_pad.visuals_paused = false
	timing_readout.visuals_paused = false
	demo_pad.clear()
	input_pad.clear()
	timing_readout.clear()
	transition_warning.hide()
	_visual_phase = ""
	_visual_phrase = -1
	_update_stats()


func _start() -> void:
	if chart.is_empty() or stream == null or state == "leaving":
		return
	state = "playing"
	if result_screen != null:
		result_screen.hide()
	stage.show()
	_select_tap_position = Vector2.INF
	_reset_session()
	_last_time = _start_seconds - 0.000001
	_last_sound_time = _last_time
	var music: AudioStream = note_sounds.demo_mix if note_sounds.demo_mix != null else stream
	hud.show()
	clock.start(music, _start_seconds, _music_end_seconds(), TouchChart.audio_fade_out_seconds(chart, stream.get_length()))
	progress.value = clampf(_start_seconds / _run_end_seconds(), 0.0, 1.0) * 100.0
	menu.hide()
	input_pad.interactive = not auto_mode
	_update_phase(_chart_time(clock.seconds()))


func _toggle() -> void:
	match state:
		"playing": _pause()
		"paused":
			_music_finished = false
			clock.resume()
			state = "playing"
			menu.hide()
			hud.show()
			input_pad.interactive = not auto_mode and not _judging_finished
			demo_pad.visuals_paused = false
			input_pad.visuals_paused = false
			timing_readout.visuals_paused = false
			_update_phase(_chart_time(clock.seconds()))
		_: _start()


func _pause() -> void:
	if state != "playing":
		return
	clock.pause()
	note_sounds.stop()
	state = "paused"
	demo_pad.visuals_paused = true
	input_pad.visuals_paused = true
	timing_readout.visuals_paused = true
	_show_menu()


func _show_menu() -> void:
	input_pad.interactive = false
	var paused := state == "paused"
	_pause_backdrop.visible = paused
	menu_dim.visible = not paused
	menu_scroller.visible = not paused
	if paused:
		pause_sheet.present(TouchChart.playback_title(session.chart), show_song_select)
	else:
		transition_warning.hide()
		if settings_panel.get_parent() != summary_column:
			settings_panel.reparent(summary_column, false)
			summary_column.move_child(settings_panel, settings_button.get_index() + 1)
	pause_sheet.visible = paused
	settings_panel.hide()
	menu_scroller.scroll_vertical = 0
	menu.show()
	if paused:
		pause_sheet.resume_button.grab_focus(true)


func _process(_delta: float) -> void:
	if state != "playing":
		return
	var time := clock.seconds()
	# A selected start beyond the authored ending and a fade-out cut do not emit
	# the audio player's natural finished signal; both continue as a silent tail.
	if not _music_finished and clock.audio_finished() and time >= _music_end_seconds():
		_music_finished = true
	if not _judging_finished:
		var judge_time := _advance_gameplay(time)
		var end_seconds := TouchChart.beat_to_seconds(chart, session.end_beat)
		if judge_time > end_seconds + RhythmSession.WINDOW:
			# Seal the result at the original judgment deadline, then let the
			# audio clock and music continue through the outro without new hits.
			_judging_finished = true
			input_pad.interactive = false
			note_sounds.stop()
			_set_phase("complete")
	if _judging_finished:
		snow.show_at(_chart_time(time))
	progress.value = clampf(time / _run_end_seconds(), 0.0, 1.0) * 100.0
	# Waiting for both conditions preserves the audible tail and the final
	# judgment grace period, including silent chart time and timing compensation.
	if _judging_finished and _music_finished and time >= _run_end_seconds():
		_finish()


func _advance_gameplay(audio_time: float) -> float:
	var chart_time := _chart_time(audio_time)
	# Select the phrase color before its very first demonstration flash.
	_update_phase(chart_time)
	_show_demo_at(chart_time)
	var judge_time := chart_time if auto_mode else chart_time - offset_ms / 1000.0
	if auto_mode:
		session.auto_play(chart_time)
	else:
		session.advance(judge_time)
	if note_sounds.demo_mix != null:
		# The synchronized track covers notes strictly before the audio ends.
		# Charts extending into silence still need live feedback for later notes.
		var end := _music_end_seconds()
		if audio_time >= end:
			for _cell in session.demos_between(maxf(_last_sound_time, end - 0.000000001), audio_time):
				note_sounds.play_demo()
		_last_sound_time = maxf(_last_sound_time, audio_time)
	elif not preview_mode:
		var sound_time := clock.demo_sound_time(audio_time)
		for _cell in session.demos_between(_last_sound_time, sound_time):
			note_sounds.play_demo()
		_last_sound_time = maxf(_last_sound_time, sound_time)
	_update_stats()
	return judge_time


func _show_demo_at(time: float) -> void:
	_last_time = time
	_demo_onsets.fill(-INF)
	var strengths := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	if not _showing_rest() and _visual_phase != "complete":
		var times := session.demo_times
		var i := times.bsearch(time - GuiLayout.MAX_DEMO_GLOW_MS / 1000.0, false)
		while i < times.size() and times[i] <= time:
			var onset := times[i]
			var chord := session.demo_chords_at[onset]
			i += chord.cells.size()
			var gap_beats := session.demo_chords_at[times[i]].beat - chord.beat if i < times.size() else INF
			var duration := gui_layout.demo_glow_seconds(gap_beats)
			var strength := 0.0 if time >= onset + duration else 1.0 - (time - onset) / duration
			# A newer hit replaces only its own tile's tail.
			for cell in chord.cells:
				strengths[cell] = strength
				_demo_onsets[cell] = onset
	demo_pad.show_demo_glow(strengths)
	repeat_indicators.show_at(time, _demo_onsets, strengths)


func _run_end_seconds() -> float:
	var judgment_end := TouchChart.beat_to_seconds(chart, session.end_beat) + RhythmSession.WINDOW + av_offset_ms / 1000.0
	if not auto_mode:
		judgment_end += offset_ms / 1000.0
	return maxf(0.001, maxf(_music_end_seconds(), judgment_end))


func _music_end_seconds() -> float:
	return TouchChart.audio_end_seconds(chart, stream.get_length())


func _on_music_finished() -> void:
	if state == "playing" and not clock.player.playing:
		_music_finished = true


func _chart_time(audio_time: float) -> float:
	# The linked playtest follows the exact same timeline as the chart maker.
	return audio_time if preview_mode else audio_time - av_offset_ms / 1000.0


func _update_phase(time: float) -> void:
	snow.show_at(time)
	var phase := session.phase_at(time)
	_set_phase(str(phase.kind), int(phase.index))
	var beat: float = phase.song_beat
	if phase.kind != "complete" and not _showing_rest():
		decor.show_transition_cue(session.diamond_cue_at(beat))
	var next := session.warning_phrase_at(beat, TransitionWarning.LEAD_BEATS, transition_warning.gap_beats)
	if next < 0 or phase.kind == "complete":
		transition_warning.hide()
		return
	var phrase: Dictionary = session.chart.phrases[next]
	var start := float(phrase.show_beat) - TransitionWarning.LEAD_BEATS
	transition_warning.show_at(beat - start, TransitionWarning.LEAD_BEATS - transition_warning.gap_beats, gui_layout.demo_light_color(phrase.length_beats))


func _showing_rest() -> bool:
	return _visual_phase == "wait" and _visual_phrase >= 0


func _set_phase(kind: String, phrase_index: int = -1, refresh: bool = false) -> void:
	if phrase_index < 0 and kind in ["demo", "response"] and session != null:
		phrase_index = int(session.phase_at(_chart_time(clock.seconds())).index)
	if not refresh and _visual_phase == kind and _visual_phrase == phrase_index:
		return
	_visual_phase = kind
	_visual_phrase = phrase_index
	if kind == "complete" or _showing_rest():
		repeat_indicators.clear()
		decor.clear_beat()
	if _showing_rest():
		demo_pad.clear()
		input_pad.clear()
		timing_readout.clear()
	var phrases: Array = session.chart.phrases if session != null else []
	var length := 4.0
	if phrase_index >= 0 and phrase_index < phrases.size():
		var phrase: Dictionary = phrases[phrase_index]
		length = float(phrase.length_beats)
	if kind == "complete":
		transition_warning.hide()
	apply_phase_colors(kind, length)


func apply_phase_colors(kind: String, length: float) -> void:
	var demo_accent := gui_layout.demo_color(length)
	demo_pad.set_accent(demo_accent)
	demo_pad.set_active(kind == "demo")
	input_pad.set_active(kind == "response")
	decor.set_phase(kind, demo_accent)
	hud.set_phase(kind, demo_accent)


func _press(cell: int, event: InputEvent = null) -> void:
	if auto_mode or state != "playing" or _judging_finished:
		return
	# Keep the session's early/late window, including taps just before a phase boundary.
	var time := _chart_time(clock.seconds())
	if not is_zero_approx(offset_ms):
		var phase := session.phase_at(time)
		if phase.kind == "wait" and phase.index >= 0:
			return
	var result := session.hit(cell, time - offset_ms / 1000.0)
	if result != "IGNORED":
		manual_note_pressed.emit()
	if result in ["PERFECT", "GOOD", "OK"]:
		manual_hit_confirmed.emit(event)
	_update_stats()


func _judged(kind: String, cell: int, error_ms: float) -> void:
	if _showing_rest():
		return
	if auto_mode and not preview_mode and kind in ["PERFECT", "GOOD", "OK"]:
		# AUTO resolves in time order. Only the silent tail or a missing
		# synchronized track needs a live clap from the judgment frame.
		var mix := note_sounds.demo_mix
		var onset := float(session.notes[session.resolved - 1].time)
		note_sounds.play_input(mix != null and mix.stream_count > 2 and onset >= 0.0 and onset < _music_end_seconds())
	input_pad.show_judgment(cell, kind)
	if detailed_judgment:
		timing_readout.show_judgment(kind, error_ms)


func _update_stats() -> void:
	hud.update_stats(session)


func _finish() -> void:
	if state != "playing":
		return
	state = "finished"
	clock.stop()
	note_sounds.stop()
	if save_best_record and not auto_mode and not preview_mode and _session_start_beat == -INF:
		preload("res://scripts/core/best_records.gd").save_run(chart_path, session)
	input_pad.interactive = false
	timing_readout.clear()
	_set_phase("complete")
	progress.value = 100.0
	menu.hide()
	stage.hide()
	if result_screen == null:
		result_screen = ResultScreen.new()
		result_screen.hide()
		add_child(result_screen)
		result_screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		result_screen.restart_requested.connect(_start)
		result_screen.select_requested.connect(_return_to_songs)
		result_screen.select_button.gui_input.connect(_track_select_input.bind(result_screen.select_button))
	result_screen.select_button.visible = show_song_select
	var directory := chart_path.get_base_dir()
	var song_title := SongLibrary.display_title(directory, TouchChart.playback_title(chart))
	result_screen.present(song_title, SongLibrary.Difficulty.index_of(chart), SongLibrary.cover_path(directory),
			session, gui_layout, auto_mode)


func _message(text: String, color: Color) -> void:
	if state == "ready":
		_show_menu()
	else:
		_pause()
	menu_error.text = text
	menu_error.add_theme_color_override("font_color", color)
	menu_error.show()


func _track_select_input(event: InputEvent, button: Button) -> void:
	if event is InputEventScreenTouch or (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT):
		_select_tap_position = button.get_global_transform_with_canvas() * event.position
		select_confirm_key = KEY_NONE
	elif event is InputEventKey or event is InputEventJoypadButton:
		_select_tap_position = Vector2.INF
		if event is InputEventKey:
			select_confirm_key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		else:
			select_confirm_key = KEY_NONE


func _return_to_songs() -> void:
	if not show_song_select or state not in ["ready", "paused", "finished"]:
		return
	var tap_position := _select_tap_position
	_select_tap_position = Vector2.INF
	clock.stop()
	note_sounds.stop()
	input_pad.interactive = false
	state = "leaving"
	song_select_requested.emit(tap_position)


func _show_settings() -> void:
	if state == "playing":
		_pause()
	if state == "paused":
		var open := not pause_sheet.settings_view.visible
		if open and settings_panel.get_parent() != pause_sheet.options_scroller:
			settings_panel.reparent(pause_sheet.options_scroller, false)
		settings_panel.visible = open
		pause_sheet.show_options(open)
		if open:
			detailed_judgment_check.grab_focus(true)
		else:
			pause_sheet.settings_button.grab_focus()
		return
	settings_panel.visible = not settings_panel.visible


func back() -> void:
	if state == "finished":
		_select_tap_position = Vector2.INF
		select_confirm_key = KEY_NONE
		_return_to_songs()
	elif state == "paused" and pause_sheet.settings_view.visible:
		_show_settings()
	elif state == "paused":
		_toggle()
	else:
		_pause()


func _save_offset(value: float) -> void:
	offset_ms = value
	var settings := ConfigFile.new()
	settings.load(preferences_path)
	settings.set_value("timing", "offset_ms", offset_ms)
	settings.save(preferences_path)


func _save_av_offset(value: float) -> void:
	av_offset_ms = value
	if state == "paused":
		_last_time = _chart_time(clock.seconds())
	var settings := ConfigFile.new()
	settings.load(preferences_path)
	settings.set_value("timing", "av_offset_ms", av_offset_ms)
	settings.save(preferences_path)


func _set_detailed_judgment(enabled: bool) -> void:
	detailed_judgment = enabled
	if not enabled:
		timing_readout.clear()
	var settings := ConfigFile.new()
	settings.load(preferences_path)
	settings.set_value("display", "detailed_judgment", enabled)
	settings.save(preferences_path)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if KEY_CELLS.has(key):
		_press(int(KEY_CELLS[key]), event)
	elif preview_mode:
		return
	elif key == KEY_SPACE:
		# A focused result button uses ui_accept on release. Do not restart
		# playback underneath it while its Space press is still held.
		if state != "finished":
			_toggle()
	elif key == KEY_R:
		_start()
	elif key == KEY_ESCAPE:
		back()
	else:
		return
	get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and state == "playing" and not preview_mode:
		_pause()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready() and not preview_mode:
		apply_gui_layout(GuiLayout.read(gui_layout_path))
