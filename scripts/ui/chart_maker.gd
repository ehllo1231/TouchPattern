class_name ChartMaker
extends Control

const DEFAULT_BPM := 112.0
const PREVIEW_FLASH_SECONDS := 0.18
const PREVIEW_HINT := "입력 시점에 테두리가 빛나요."
const PLAY_ICON := preload("res://assets/ui/preview_play.svg")
const PAUSE_ICON := preload("res://assets/ui/preview_pause.svg")
const SongTime = preload("res://scripts/ui/editor_song_time.gd")
const RepeatIndicators = preload("res://scripts/core/repeat_indicator_groups.gd")

class PreviewClaps:
	var times: PackedFloat64Array
	var cursor := 0
	var mixed_count: int

	func _init(onsets: PackedFloat64Array, start: float, end: float, mix_until: float = -INF) -> void:
		times = onsets.slice(onsets.bsearch(start), onsets.bsearch(end, false))
		mixed_count = times.bsearch(mix_until, false)

	func mixed_times() -> PackedFloat64Array:
		return times.slice(0, mixed_count)

	func play_until(time: float, sounds: NoteSounds) -> void:
		while cursor < times.size() and times[cursor] <= time:
			sounds.play_preview(cursor < mixed_count and sounds.demo_mix != null)
			cursor += 1

var initial_path := TouchChart.SAMPLE
var preferences_path := "user://settings.cfg"
var remember_recent_chart := false
var restore_recent_chart := false
var chart_path := ""
var chart: Dictionary = {}
var selected := 0
var dirty := false
var _updating := false
var _preview_end := 0.0
var _preview_continuous := false
var _preview_notes_changed := false
var _preview_follow_from := 0.0
var _preview_paused: bool:
	get: return _preview_session != null and not clock.running
var _demo_claps: PreviewClaps
var _auto_claps: PreviewClaps
var clock := SongClock.new()
var note_sounds := NoteSounds.new()
var note_sound_check := CheckBox.new()
var note_volume: NoteVolumeControl
var _effects_audio_path := ""
var _effects_audio_length := 0.0
var song_time := SongTime.new()
var show_time_label: Label
var tabs := TabBar.new()
var effects := preload("res://scripts/ui/effects_editor.gd").new()
var difficulty := preload("res://scripts/ui/difficulty_editor.gd").new()
var timeline := PatternTimeline.new()
var repeat_mode := Button.new()
var repeat_apply: Button
var repeat_clear: Button
var note_edit_hint: Label
var preview_pad := GridPad.new()
var playtest_window := Window.new()
var playtest := preload("res://scripts/ui/chart_playtest.gd").new()
var auto_mode_check := CheckBox.new()
var title_edit := LineEdit.new()
var bpm_spin := SpinBox.new()
var bpm_find_button: Button
var variable_bpm_check := CheckBox.new()
var tempo_list_button: Button
var offset_spin := SpinBox.new()
var offset_align_button: Button
var _beat_analysis_thread: Thread
var _beat_detector: BpmDetector
var _beat_analysis_button: Button
var _beat_analysis_cancelled := false
var _beat_analysis_phase := 0.0
var _initial_grid_analysis := false
var _fixed_draft := false
var _initial_grid_phrases: Array = []
var audio_edit := LineEdit.new()
var show_spin := SpinBox.new()
var length_spin := SpinBox.new()
var rest_check := CheckBox.new()
var warning_check := CheckBox.new()
var fade_spin := SpinBox.new()
var audio_end_button: Button
var pattern_strip := PatternStrip.new()
var pattern_label: Label
var preview_transport_button: Button
var status_label: Label
var path_label: Label
var preview_label: Label
var open_dialog := FileDialog.new()
var save_dialog := FileDialog.new()
var audio_dialog := FileDialog.new()
var _preview_session: RhythmSession


func _ready() -> void:
	get_window().min_size = Vector2i(960, 740)
	get_tree().auto_accept_quit = false
	add_child(clock)
	add_child(note_sounds)
	timeline.song_time = song_time
	pattern_strip.song_time = song_time
	effects.track.song_time = song_time
	_build_ui()
	_build_playtest_window()
	var startup_path := initial_path
	if restore_recent_chart:
		var recent_path := _recent_chart_path()
		if not recent_path.is_empty():
			startup_path = recent_path
	if not _load_chart(startup_path) and startup_path != TouchChart.SAMPLE:
		_load_chart(TouchChart.SAMPLE)
		_status("최근 채보를 열 수 없어 기본 채보를 열었어요. 파일 위치를 확인해 주세요.", true)


func _build_playtest_window() -> void:
	playtest_window.title = "플레이테스트 · 듣기 대기"
	playtest_window.visible = false
	playtest_window.force_native = DisplayServer.has_feature(DisplayServer.FEATURE_SUBWINDOWS)
	playtest_window.min_size = Vector2i(240, 360)
	playtest_window.size = Vector2i(360, 640)
	playtest_window.theme = AppStyle.make_theme()
	add_child(playtest_window)
	playtest.clock = clock
	playtest.preferences_path = preferences_path
	playtest.gui_layout_applied.connect(timeline.apply_gui_layout)
	playtest.manual_note_pressed.connect(note_sounds.play_preview)
	playtest_window.add_child(playtest)
	playtest.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	auto_mode_check.toggled.connect(_set_preview_auto)
	playtest_window.close_requested.connect(playtest_window.hide)
	if playtest_window.force_native:
		_place_playtest_beside_editor()
	playtest_window.show()
	if playtest_window.force_native:
		get_window().grab_focus()


func _place_playtest_beside_editor() -> void:
	var host := get_window()
	var work := DisplayServer.screen_get_usable_rect(host.current_screen)
	var gap := 16
	var titlebar_room := 36
	var editor_space := work.size.x - playtest_window.min_size.x - gap * 3
	var windowed := host.mode == Window.MODE_WINDOWED
	if windowed:
		var editor_size := host.size
		editor_size.x = mini(editor_size.x, maxi(host.min_size.x, editor_space))
		editor_size.y = mini(editor_size.y, maxi(host.min_size.y, work.size.y - titlebar_room - gap))
		host.size = editor_size
	var height := host.size.y
	var width := clampi(work.size.x - host.size.x - gap * 3, playtest_window.min_size.x, roundi(height * 9.0 / 16.0))
	playtest_window.size = Vector2i(width, height)
	var x := host.position.x + host.size.x + gap
	if x + width > work.end.x - gap:
		x = host.position.x - width - gap
		if x < work.position.x + gap:
			host.position.x = maxi(work.position.x + gap, work.end.x - host.size.x - width - gap * 2)
			x = mini(host.position.x + host.size.x + gap, work.end.x - width - gap)
	var top := work.position.y + titlebar_room
	var y := clampi(host.position.y, top, maxi(top, work.end.y - height - gap))
	if windowed:
		host.position.y = y
	playtest_window.position = Vector2i(x, y)


func _build_ui() -> void:
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)
	var header := HBoxContainer.new()
	root.add_child(header)
	header.add_child(AppStyle.label("RINNER", 22, AppStyle.MINT))
	var edition := AppStyle.label("CHART MAKER", 13, AppStyle.MUTED)
	edition.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(edition)
	tabs.clip_tabs = false
	tabs.custom_minimum_size.x = 152
	tabs.add_tab("채보")
	tabs.add_tab("연출")
	tabs.add_tab("난이도")
	header.add_child(tabs)
	header.add_child(AppStyle.button("플레이어 창 보기", func() -> void:
		playtest_window.show()
		playtest_window.grab_focus()
	))
	var toolbar := HBoxContainer.new()
	root.add_child(toolbar)
	toolbar.add_child(AppStyle.button("새 채보", func() -> void: _confirm_discard(_new_chart)))
	toolbar.add_child(AppStyle.button("열기", func() -> void: _confirm_discard(func() -> void: open_dialog.popup_centered_ratio(0.8))))
	toolbar.add_child(AppStyle.button("저장  Ctrl+S", _save))
	toolbar.add_child(AppStyle.button("다른 이름으로", _save_as))
	path_label = AppStyle.label("", 11, AppStyle.MUTED)
	path_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	path_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	toolbar.add_child(path_label)
	var metadata := AppStyle.card()
	root.add_child(metadata)
	var fields := HBoxContainer.new()
	metadata.add_child(fields)
	title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field(fields, "곡 제목", title_edit, true)
	_setup_spin(bpm_spin, 30, 300, 0.001)
	var bpm_controls := HBoxContainer.new()
	bpm_spin.custom_minimum_size.x = 105
	bpm_controls.add_child(bpm_spin)
	bpm_find_button = AppStyle.button("BPM 자동 찾기", _find_bpm)
	bpm_find_button.tooltip_text = "음원에서 첫 박자와 구간 BPM을 찾아요. 변속 고려를 끄면 고정 BPM만 찾아요."
	bpm_controls.add_child(bpm_find_button)
	variable_bpm_check.text = "변속 고려"
	variable_bpm_check.tooltip_text = "패턴에서 반복되는 정박 위치로 구간 BPM을 찾아요. 기존 구간 BPM이 음원에 더 잘 맞으면 유지해요."
	bpm_controls.add_child(variable_bpm_check)
	_field(fields, "BPM", bpm_controls)
	variable_bpm_check.add_theme_stylebox_override("hover_pressed", variable_bpm_check.get_theme_stylebox("pressed"))
	_setup_spin(offset_spin, -600, 600, 0.001)
	offset_spin.suffix = " 초"
	# Keep the sign and integer part visible alongside milliseconds and the unit.
	offset_spin.custom_minimum_size.x = 148
	var offset_controls := HBoxContainer.new()
	offset_controls.add_child(offset_spin)
	offset_align_button = AppStyle.button("미세 보정", _start_beat_analysis.bind(true))
	offset_align_button.tooltip_text = "패턴에서 반복되는 정박을 음원과 맞춰 첫 박자 오프셋을 보정해요."
	offset_controls.add_child(offset_align_button)
	_field(fields, "첫 박자 오프셋", offset_controls)
	title_edit.text_changed.connect(func(value: String) -> void:
		if not _updating:
			chart.title = value
			_mark_dirty()
	)
	bpm_spin.value_changed.connect(func(value: float) -> void:
		if not _updating:
			_cancel_beat_analysis()
			_stop_preview()
			_fixed_draft = false
			chart.bpm = value
			_refresh_song_times()
			_mark_dirty()
	)
	bpm_spin.get_line_edit().text_changed.connect(func(_text: String) -> void: _cancel_beat_analysis())
	offset_spin.value_changed.connect(func(value: float) -> void:
		if not _updating:
			_cancel_offset_alignment()
			_stop_preview()
			_fixed_draft = false
			chart.offset_seconds = value
			_refresh_song_times()
			_mark_dirty()
	)
	offset_spin.get_line_edit().text_changed.connect(func(_text: String) -> void: _cancel_offset_alignment())
	var audio_row := HBoxContainer.new()
	root.add_child(audio_row)
	audio_row.add_child(AppStyle.label("음원", 12, AppStyle.MUTED))
	audio_edit.editable = false
	audio_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_row.add_child(audio_edit)
	tempo_list_button = AppStyle.button("구간 BPM", _edit_tempos)
	audio_row.add_child(tempo_list_button)
	audio_row.add_child(AppStyle.button("WAV / OGG / MP3 선택", func() -> void: audio_dialog.popup_centered_ratio(0.8)))
	var editor := VBoxContainer.new()
	editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor.add_theme_constant_override("separation", 8)
	root.add_child(editor)
	root.add_child(effects)
	effects.hide()
	effects.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(difficulty)
	difficulty.hide()
	difficulty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	difficulty.changed.connect(_mark_dirty)
	var phrase_fields := HBoxContainer.new()
	editor.add_child(phrase_fields)
	var phrase_caption := VBoxContainer.new()
	phrase_caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	phrase_caption.add_theme_constant_override("separation", 4)
	phrase_fields.add_child(phrase_caption)
	pattern_label = AppStyle.label("", 20, AppStyle.MINT)
	phrase_caption.add_child(pattern_label)
	note_edit_hint = AppStyle.label("", 11, AppStyle.MUTED)
	phrase_caption.add_child(note_edit_hint)
	_setup_spin(show_spin, 0, 10000, 0.25)
	_setup_spin(length_spin, 0.25, 32, 0.25)
	show_time_label = _field(phrase_fields, "시범 시작 (박)", show_spin)
	_field(phrase_fields, "길이 (박)", length_spin)
	show_spin.tooltip_text = "재현 시작은 시범 시작 + 길이로 자동 계산해요."
	length_spin.tooltip_text = "시범과 재현에 각각 적용되는 길이예요. 재현은 시범이 끝나면 바로 시작해요."
	_setup_spin(fade_spin, 0, TouchChart.MAX_FADE_OUT_SECONDS, 0.1)
	fade_spin.suffix = " 초"
	fade_spin.value = TouchChart.DEFAULT_FADE_OUT_SECONDS
	_field(phrase_fields, "페이드 아웃", fade_spin)
	audio_end_button = AppStyle.button("여기서 곡 종료", _toggle_audio_end)
	audio_end_button.tooltip_text = "선택한 패턴의 재현이 끝날 때 음악을 페이드 아웃하고, 이후 채보는 무음으로 진행해요."
	_field(phrase_fields, "음원 종료", audio_end_button)
	audio_end_button.custom_minimum_size.x = 142
	show_spin.value_changed.connect(func(value: float) -> void: _change_phrase("show_beat", value))
	length_spin.value_changed.connect(_change_length)
	fade_spin.value_changed.connect(_change_fade_out)
	var snap := OptionButton.new()
	for denominator in [1, 2, 4, 8]:
		snap.add_item("1/%d박" % denominator, denominator)
	snap.select(2)
	snap.item_selected.connect(func(index: int) -> void:
		timeline.snap = snap.get_item_id(index)
	)
	snap.tooltip_text = "셋잇단 구간은 유지하고, 나머지 칸과 드래그할 눈금의 간격을 바꿔요."
	_field(phrase_fields, "격자", snap)
	var timeline_card := AppStyle.card()
	timeline_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	editor.add_child(timeline_card)
	var stage := HBoxContainer.new()
	stage.add_theme_constant_override("separation", 20)
	timeline_card.add_child(stage)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.scroll_horizontal_by_default = true
	scroll.get_h_scroll_bar().value_changed.connect(timeline.set_scroll_offset)
	stage.add_child(scroll)
	timeline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline.size_flags_vertical = Control.SIZE_EXPAND_FILL
	timeline.note_toggled.connect(_toggle_note)
	timeline.triplet_edit_requested.connect(_edit_triplet)
	scroll.add_child(timeline)
	var timing_column := VBoxContainer.new()
	timing_column.custom_minimum_size.x = 112
	timing_column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	timing_column.add_theme_constant_override("separation", 6)
	stage.add_child(timing_column)
	var timing_title := AppStyle.label("PERFECT", 12, AppStyle.MINT)
	timing_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timing_column.add_child(timing_title)
	var timing_caption := AppStyle.label("입력 타이밍", 11, AppStyle.MUTED)
	timing_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timing_column.add_child(timing_caption)
	var pad_center := CenterContainer.new()
	timing_column.add_child(pad_center)
	preview_pad.custom_minimum_size = Vector2(96, 96)
	preview_pad.show_keys = true
	preview_pad.outline_only = true
	pad_center.add_child(preview_pad)
	# The song clock drives preview brightness, including frames after a seek.
	preview_pad.set_process(false)
	preview_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_label = AppStyle.label(PREVIEW_HINT, 11, AppStyle.MUTED)
	preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	timing_column.add_child(preview_label)
	var transport := HBoxContainer.new()
	editor.add_child(transport)
	var section_button := AppStyle.button("구간 듣기", _listen)
	transport.add_child(section_button)
	var continuous_button := AppStyle.button("연속 듣기", _listen.bind(true))
	continuous_button.tooltip_text = "선택한 패턴부터 마지막 재현 구간까지 이어서 들어요."
	transport.add_child(continuous_button)
	preview_transport_button = AppStyle.button("", _toggle_preview)
	preview_transport_button.custom_minimum_size.x = 58
	preview_transport_button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_transport_button.focus_mode = Control.FOCUS_ALL
	transport.add_child(preview_transport_button)
	note_sound_check.text = "박수 소리"
	note_sound_check.button_pressed = note_sounds.enabled
	note_sound_check.focus_mode = Control.FOCUS_NONE
	note_sound_check.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	note_sound_check.tooltip_text = "시범에서는 노트에 맞춰, 재현에서는 직접 누를 때 박수가 나요. AUTO를 켜면 정답 타이밍에 박수가 나요."
	note_sound_check.toggled.connect(note_sounds.set_enabled)
	note_sounds.enabled_changed.connect(note_sound_check.set_pressed_no_signal)
	transport.add_child(note_sound_check)
	note_sound_check.add_theme_stylebox_override("hover_pressed", note_sound_check.get_theme_stylebox("pressed"))
	note_volume = NoteVolumeControl.new(note_sounds)
	transport.add_child(note_volume)
	auto_mode_check.text = "AUTO"
	auto_mode_check.focus_mode = Control.FOCUS_NONE
	auto_mode_check.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	auto_mode_check.tooltip_text = "PC가 정답 타이밍에 자동으로 입력하는 시범 플레이를 보여줘요."
	transport.add_child(auto_mode_check)
	var repeat_tools := HBoxContainer.new()
	repeat_tools.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repeat_tools.alignment = BoxContainer.ALIGNMENT_END
	repeat_tools.add_theme_constant_override("separation", 6)
	transport.add_child(repeat_tools)
	repeat_mode.text = "연타 표시 편집"
	repeat_mode.toggle_mode = true
	repeat_mode.focus_mode = Control.FOCUS_NONE
	repeat_mode.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	repeat_mode.tooltip_text = "타임라인에서 한 타 또는 같은 칸의 연속 노트를 선택해 시범 별빛을 설정해요."
	repeat_mode.toggled.connect(timeline.set_repeat_editing)
	repeat_tools.add_child(repeat_mode)
	repeat_apply = AppStyle.button("적용", _edit_repeat_group.bind(true))
	repeat_apply.tooltip_text = "선택한 노트에 별빛을 설정해요. 같은 칸의 연속 노트는 한 묶음으로 표시해요."
	repeat_tools.add_child(repeat_apply)
	repeat_clear = AppStyle.button("해제", _edit_repeat_group.bind(false))
	repeat_clear.tooltip_text = "선택한 노트가 속한 연타 묶음의 별빛을 모두 해제해요."
	repeat_tools.add_child(repeat_clear)
	timeline.repeat_selection_changed.connect(_refresh_repeat_controls)
	var strip_header := HBoxContainer.new()
	editor.add_child(strip_header)
	strip_header.add_child(AppStyle.label("패턴 미리보기", 15))
	var strip_hint := AppStyle.label("클릭해서 선택 · 휠로 가로 이동", 11, AppStyle.MUTED)
	strip_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip_header.add_child(strip_hint)
	rest_check.text = "쉬기"
	rest_check.tooltip_text = "선택한 패턴의 시범과 재현을 모두 쉬어요. 체크를 해제하면 기존 노트가 다시 재생돼요."
	rest_check.toggled.connect(_set_rest)
	strip_header.add_child(rest_check)
	warning_check.text = "경고 켜기"
	warning_check.tooltip_text = "앞 패턴과 길이가 같아도 이 패턴의 시범 전에 경고등을 켜요."
	warning_check.toggled.connect(_set_force_warning)
	strip_header.add_child(warning_check)
	for length in [4, 2, 1]:
		strip_header.add_child(AppStyle.button("+%d박" % length, _add_phrase.bind(length)))
	strip_header.add_child(AppStyle.button("− 삭제", _delete_phrase))
	var strip_tracks := HBoxContainer.new()
	strip_tracks.add_theme_constant_override("separation", 0)
	editor.add_child(strip_tracks)
	var track_labels := VBoxContainer.new()
	track_labels.custom_minimum_size.x = 28
	track_labels.add_theme_constant_override("separation", 0)
	strip_tracks.add_child(track_labels)
	var track_header := Control.new()
	track_header.custom_minimum_size.y = PatternStrip.RULER_HEIGHT + PatternThumbnail.HEADER_HEIGHT
	track_labels.add_child(track_header)
	for cell in range(4):
		var track_label := AppStyle.label(AppStyle.KEYS[cell], 11, AppStyle.CELLS[cell])
		track_label.custom_minimum_size.y = PatternThumbnail.ROW_HEIGHT
		track_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		track_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		track_labels.add_child(track_label)
	pattern_strip.phrase_selected.connect(_select_phrase)
	strip_tracks.add_child(pattern_strip)
	tabs.tab_changed.connect(func(index: int):
		for control in [metadata, audio_row, editor, section_button, continuous_button, repeat_tools]:
			control.visible = index == 0
		if index == 1 and transport.get_parent() != effects:
			preview_transport_button.reparent(effects.transport_header, false)
			effects.transport_header.move_child(preview_transport_button, 1)
			transport.reparent(effects, false)
		elif index == 0 and transport.get_parent() != editor:
			transport.reparent(editor, false)
			editor.move_child(transport, strip_header.get_index())
			preview_transport_button.reparent(transport, false)
			transport.move_child(preview_transport_button, continuous_button.get_index() + 1)
		effects.visible = index == 1
		difficulty.visible = index == 2
		_refresh_preview_transport()
		if index == 1 and not chart.is_empty():
			_sync_effects_extent()
			effects.select_effect(effects.selected)
			effects.set_cursor(effects.track.cursor)
			if _preview_session == null:
				_preview_effects_at(effects.track.cursor)
	)
	effects.changed.connect(func():
		_mark_dirty()
		if _preview_session != null:
			playtest.snow.configure(chart)
			playtest.snow.show_at(clock.seconds())
		else:
			_preview_effects_at(effects.track.cursor)
	)
	effects.seek_requested.connect(_seek_effects)
	_refresh_preview_transport()
	status_label = AppStyle.label("", 12, AppStyle.MUTED)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size.y = 42
	root.add_child(status_label)
	_setup_dialog(open_dialog, FileDialog.FILE_MODE_OPEN_FILE, PackedStringArray(["*.json ; TouchPattern 채보"]))
	open_dialog.file_selected.connect(_load_chart)
	_setup_dialog(save_dialog, FileDialog.FILE_MODE_SAVE_FILE, PackedStringArray(["*.json ; TouchPattern 채보"]))
	save_dialog.file_selected.connect(_save_to)
	_setup_dialog(audio_dialog, FileDialog.FILE_MODE_OPEN_FILE, PackedStringArray(["*.wav,*.ogg,*.mp3 ; 음원 파일"]))
	audio_dialog.file_selected.connect(_set_audio)


func _field(parent: Control, caption: String, control: Control, expand: bool = false) -> Label:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL if expand else Control.SIZE_FILL
	var label := AppStyle.label(caption, 11, AppStyle.MUTED)
	column.add_child(label)
	control.custom_minimum_size.x = 105 if not expand else 130
	column.add_child(control)
	parent.add_child(column)
	return label


func _setup_spin(spin: SpinBox, minimum: float, maximum: float, step: float) -> void:
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = step


func _setup_dialog(dialog: FileDialog, mode: FileDialog.FileMode, filters: PackedStringArray) -> void:
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = filters
	add_child(dialog)


func _load_chart(path: String) -> bool:
	var result := TouchChart.read(path)
	if not str(result.error).is_empty():
		_status(str(result.error), true)
		return false
	_stop_preview()
	_cancel_beat_analysis()
	chart = result.chart
	_fixed_draft = false
	# A saved chart with only an average BPM may still need a tempo map.
	variable_bpm_check.button_pressed = true
	chart_path = path
	selected = 0
	dirty = false
	_refresh()
	_remember_chart(path)
	_status("채보를 열었어요. 구간 듣기나 연속 듣기를 누르면 옆 창에서 플레이테스트가 시작돼요.")
	return true


func _recent_chart_path() -> String:
	var settings := ConfigFile.new()
	if settings.load(preferences_path) != OK:
		return ""
	return SongLibrary.restored_chart_path(str(settings.get_value("chart_maker", "recent_chart_path", "")))


func _remember_chart(path: String) -> void:
	if not remember_recent_chart:
		return
	var settings := ConfigFile.new()
	settings.load(preferences_path)
	settings.set_value("chart_maker", "recent_chart_path", path)
	settings.save(preferences_path)


func _refresh(keep_paused_position: bool = false) -> void:
	_updating = true
	song_time.bind_chart(chart)
	title_edit.text = str(chart.title)
	bpm_spin.value = float(chart.bpm)
	_refresh_tempo_count()
	offset_spin.value = float(chart.offset_seconds)
	audio_edit.text = TouchChart.audio_path(chart, chart_path)
	difficulty.bind_chart(chart)
	if effects.visible:
		_sync_effects_extent()
	effects.bind_chart(chart)
	if not effects.visible:
		playtest.snow.configure(chart)
	_refresh_strip()
	_updating = false
	if keep_paused_position:
		_display_phrase(selected, pattern_strip.response_selected)
		_update_preview(clock.seconds())
	else:
		_select_phrase(selected)
	_update_path()


func _refresh_strip() -> void:
	pattern_strip.set_phrases(chart.phrases, TouchChart.audio_end_beat(chart))
	pattern_strip.select(selected, pattern_strip.selected == selected and pattern_strip.response_selected)
	pattern_label.text = "패턴 %02d / %02d" % [selected + 1, chart.phrases.size()]


func _select_phrase(index: int, response: bool = false) -> void:
	_stop_preview()
	_display_phrase(index, response)
	var phrase: Dictionary = chart.phrases[index]
	effects.set_cursor(phrase.response_beat if response else phrase.show_beat)
	if effects.visible:
		_preview_effects_at(effects.track.cursor)


func _display_phrase(index: int, response: bool = false) -> void:
	selected = index
	var phrase: Dictionary = chart.phrases[selected]
	_updating = true
	show_spin.value = float(phrase.show_beat)
	length_spin.value = float(phrase.length_beats)
	rest_check.set_pressed_no_signal(phrase.get("rest", false))
	warning_check.set_pressed_no_signal(phrase.get("force_warning", false))
	warning_check.disabled = rest_check.button_pressed
	_refresh_audio_end_controls()
	_updating = false
	timeline.set_phrase(phrase)
	timeline.response_selected = response
	_update_show_time()
	pattern_strip.select(selected, response)
	pattern_label.text = "패턴 %02d / %02d" % [selected + 1, chart.phrases.size()]


func _change_phrase(key: String, value: Variant) -> void:
	if _updating or chart.is_empty():
		return
	_stop_preview()
	var moves_audio_end := _selected_has_audio_end()
	chart.phrases[selected][key] = value
	var phrase: Dictionary = chart.phrases[selected]
	phrase.response_beat = float(phrase.show_beat) + float(phrase.length_beats)
	if moves_audio_end:
		chart.audio_end_beat = _selected_response_end()
	_refresh_strip()
	_update_show_time()
	timeline.queue_redraw()
	_refresh_audio_end_controls()
	_mark_dirty()


func _change_length(value: float) -> void:
	if _updating or chart.is_empty():
		return
	var phrase: Dictionary = chart.phrases[selected]
	for note in phrase.notes:
		if float(note.beat) >= value:
			length_spin.set_value_no_signal(float(phrase.length_beats))
			_status("쉬기를 해제하고 줄일 구간의 노트를 먼저 지워 주세요." if phrase.get("rest", false) else "줄일 구간에 노트가 있어요. 먼저 해당 노트를 지워 주세요.", true)
			return
	for group: Dictionary in phrase.get("triplets", []):
		if group.end_beat > value:
			length_spin.set_value_no_signal(float(phrase.length_beats))
			_status("쉬기를 해제하고 줄일 구간의 셋잇단을 먼저 해제해 주세요." if phrase.get("rest", false) else "줄일 구간에 셋잇단이 있어요. 위 눈금의 괄호를 우클릭해 해제해 주세요.", true)
			return
	_change_phrase("length_beats", value)
	timeline.set_phrase(phrase)


func _edit_triplet(span: Dictionary, remove: bool) -> void:
	var phrase: Dictionary = chart.phrases[selected]
	var groups: Array = phrase.get("triplets", [])
	if remove:
		groups.erase(span)
	else:
		if timeline.overlaps_triplet(span.start_beat, span.end_beat):
			_status("이미 셋잇단이 있는 구간이에요. 바꾸려면 위 눈금의 괄호를 우클릭해 먼저 해제해 주세요.", true)
			return
		groups.append(span)
		groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.start_beat < b.start_beat)
	if groups.is_empty():
		phrase.erase("triplets")
	else:
		phrase.triplets = groups
	timeline.queue_redraw()
	_refresh_strip()
	_mark_dirty()


func _toggle_note(beat: float, cell: int) -> void:
	if chart.phrases[selected].get("rest", false):
		return
	var notes: Array = chart.phrases[selected].notes
	var previous_groups := RepeatIndicators.group_sizes(notes)
	var found := -1
	for index in range(notes.size()):
		if int(notes[index].cell) == cell and is_equal_approx(float(notes[index].beat), beat):
			found = index
			break
	if found >= 0:
		notes.remove_at(found)
	else:
		notes.append({"beat": beat, "cell": cell})
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.beat) < float(b.beat) if not is_equal_approx(float(a.beat), float(b.beat)) else int(a.cell) < int(b.cell)
	)
	RepeatIndicators.repair(notes, previous_groups)
	_finish_note_edit()


func _finish_note_edit() -> void:
	if _preview_paused:
		_preview_notes_changed = true
		_update_preview(clock.seconds())
	else:
		_stop_preview()
	timeline.refresh_repeat_notes()
	_refresh_strip()
	_mark_dirty()


func _refresh_repeat_controls() -> void:
	repeat_mode.disabled = timeline.phrase.get("rest", false)
	repeat_apply.visible = timeline.repeat_editing and not repeat_mode.disabled
	repeat_clear.visible = repeat_apply.visible
	note_edit_hint.text = "연타 편집 · 클릭해서 선택 / 취소" if repeat_apply.visible else "노트 편집 · 클릭해서 추가 / 제거"
	repeat_apply.disabled = not RepeatIndicators.can_group(timeline.phrase.notes, timeline.repeat_selection)
	repeat_clear.disabled = not timeline.repeat_selection.any(func(index: int) -> bool: return timeline.repeat_counts.has(index))


func _edit_repeat_group(apply: bool) -> void:
	var notes: Array = timeline.phrase.notes
	if not timeline.repeat_editing or timeline.phrase.get("rest", false):
		return
	var changed := RepeatIndicators.apply_group(notes, timeline.repeat_selection) if apply else RepeatIndicators.clear_groups(notes, timeline.repeat_selection)
	if not changed:
		if apply and not repeat_apply.disabled:
			_status("이미 같은 별빛 설정이 적용돼 있어요.")
		return
	_finish_note_edit()
	_status("선택한 노트에 별빛을 설정했어요. 각 타의 별빛 수는 타임라인에 표시돼요." if apply else "선택한 노트의 별빛 설정을 해제했어요.")


func _set_rest(resting: bool) -> void:
	_stop_preview()
	var phrase: Dictionary = chart.phrases[selected]
	if resting:
		phrase.rest = true
	else:
		phrase.erase("rest")
	warning_check.disabled = resting
	timeline.set_phrase(phrase)
	_refresh_strip()
	_mark_dirty()


func _set_force_warning(enabled: bool) -> void:
	_stop_preview()
	var phrase: Dictionary = chart.phrases[selected]
	if enabled:
		phrase.force_warning = true
	else:
		phrase.erase("force_warning")
	_mark_dirty()


func _add_phrase(length: float = 4.0) -> void:
	var start := _selected_response_end()
	var response := start + length
	var end := response + length
	for index in chart.phrases.size():
		var phrase: Dictionary = chart.phrases[index]
		for section_start: float in [phrase.show_beat, phrase.response_beat]:
			var section_end := section_start + float(phrase.length_beats)
			if start < section_end - TouchChart.OVERLAP_TOLERANCE_BEATS and section_start < end - TouchChart.OVERLAP_TOLERANCE_BEATS:
				_status("패턴 %02d와 겹쳐서 추가할 수 없어요." % (index + 1), true)
				return
	_stop_preview()
	selected += 1
	chart.phrases.insert(selected, {"show_beat": start, "response_beat": response, "length_beats": length, "notes": []})
	_refresh_strip()
	_select_phrase(selected)
	_mark_dirty()


func _delete_phrase() -> void:
	if chart.phrases.size() <= 1:
		_status("패턴은 하나 이상 남겨 주세요.", true)
		return
	_stop_preview()
	if _selected_has_audio_end():
		chart.erase("audio_end_beat")
		chart.erase("fade_out_seconds")
	chart.phrases.remove_at(selected)
	selected = mini(selected, chart.phrases.size() - 1)
	_refresh_strip()
	_select_phrase(selected)
	_mark_dirty()


func _selected_response_end() -> float:
	var phrase: Dictionary = chart.phrases[selected]
	return float(phrase.response_beat) + float(phrase.length_beats)


func _selected_has_audio_end() -> bool:
	return TouchChart.has_audio_end(chart) and is_equal_approx(TouchChart.audio_end_beat(chart), _selected_response_end())


func _refresh_audio_end_controls() -> void:
	if audio_end_button == null or chart.is_empty():
		return
	var selected_end := _selected_has_audio_end()
	audio_end_button.text = "✓ 여기서 곡 종료" if selected_end else "여기서 곡 종료"
	fade_spin.set_value_no_signal(TouchChart.fade_out_seconds(chart) if TouchChart.has_audio_end(chart) else TouchChart.DEFAULT_FADE_OUT_SECONDS)


func _toggle_audio_end() -> void:
	if chart.is_empty():
		return
	_stop_preview()
	if _selected_has_audio_end():
		chart.erase("audio_end_beat")
		chart.erase("fade_out_seconds")
		_refresh_strip()
		_refresh_audio_end_controls()
		_mark_dirty()
		_status("곡 종료 지점을 해제했어요. 음원을 원래 끝까지 재생해요.")
		return
	chart.audio_end_beat = _selected_response_end()
	chart.fade_out_seconds = fade_spin.value
	_refresh_strip()
	_refresh_audio_end_controls()
	_mark_dirty()
	_status("패턴 %d 재현 끝에서 곡을 종료해요. %.1f초 동안 페이드 아웃해요." % [selected + 1, fade_spin.value])


func _change_fade_out(value: float) -> void:
	if _updating or not TouchChart.has_audio_end(chart):
		return
	_stop_preview()
	chart.fade_out_seconds = value
	_mark_dirty()
	_status("곡 종료 전 %.1f초 동안 페이드 아웃해요." % value)


func _new_chart() -> void:
	_stop_preview()
	_cancel_beat_analysis()
	var audio := TouchChart.audio_path(chart, chart_path)
	chart = {"format_version": 1, "title": TouchChart.DEFAULT_TITLE, "artist": "", "bpm": DEFAULT_BPM, "offset_seconds": 0.0, "audio": audio, "grid": {"rows": 2, "columns": 2}, "phrases": [{"show_beat": 4.0, "response_beat": 8.0, "length_beats": 4.0, "notes": []}]}
	# A new document has no destination until the user confirms a save.
	chart_path = ""
	_fixed_draft = false
	variable_bpm_check.button_pressed = true
	selected = 0
	_refresh()
	_mark_dirty()


func _set_audio(path: String) -> void:
	var audio := TouchChart.load_audio(path)
	if audio == null:
		_status("음원을 열 수 없어요. 지원하는 WAV / OGG / MP3 파일을 선택해 주세요.", true)
		return
	_stop_preview()
	_cancel_beat_analysis()
	_fixed_draft = false
	chart.audio = path
	audio_edit.text = path
	_mark_dirty()
	var duration := int(ceil(audio.get_length()))
	_status("음원을 불러왔어요: %s · %d:%02d · 구간 듣기로 확인해 보세요." % [path.get_file(), duration / 60, duration % 60])


func _find_bpm() -> void:
	_start_beat_analysis(false)


func _edit_tempos() -> void:
	var dialog := preload("res://scripts/ui/bpm_changes_dialog.gd").new()
	add_child(dialog)
	dialog.applied.connect(_set_tempos)
	dialog.edit(chart)


func _refresh_tempo_count() -> void:
	tempo_list_button.text = "구간 BPM · %d개" % (1 + chart.get("bpm_changes", []).size())


func _update_show_time() -> void:
	show_time_label.text = "시범 시작 (박)  ·  %s" % song_time.ruler_time(chart.phrases[selected].show_beat)


func _refresh_song_times() -> void:
	song_time.bind_chart(chart)
	_update_show_time()
	timeline.queue_redraw()
	pattern_strip.refresh_ruler()
	effects.set_cursor(effects.track.cursor, false)


func _set_tempos(initial_bpm: float, changes: Array) -> void:
	_fixed_draft = false
	if absf(float(chart.bpm) - initial_bpm) < 0.0000001 and TouchChart.same_bpm_changes(chart.get("bpm_changes", []), changes):
		return
	_stop_preview()
	chart.bpm = initial_bpm
	bpm_spin.set_value_no_signal(initial_bpm)
	if changes.is_empty():
		chart.erase("bpm_changes")
	else:
		chart.bpm_changes = changes
		variable_bpm_check.button_pressed = true
	_refresh_tempo_count()
	_refresh_song_times()
	_mark_dirty()


# Only infer a fractional pulse from a sustained run of local whole-beat
# notes. A pickup or a single syncopated note cannot establish a new grid.
func _pattern_pulse_phase() -> float:
	var phase := -1.0
	for phrase in chart.phrases:
		var beats := {}
		for note in TouchChart.playable_notes(phrase):
			if is_equal_approx(float(note.beat), roundf(float(note.beat))):
				beats[roundi(float(note.beat))] = true
		var has_run := false
		for beat: int in beats:
			if beats.has(beat + 1) and beats.has(beat + 2):
				has_run = true
				break
		if not has_run:
			continue
		for start in [phrase.show_beat, phrase.response_beat]:
			var fraction := fposmod(float(start), 1.0)
			if phase >= 0.0 and not is_equal_approx(fraction, phase):
				return 0.0
			phase = fraction
	return maxf(0.0, phase)


func _needs_initial_grid() -> bool:
	if float(chart.offset_seconds) != 0.0 or not chart.get("bpm_changes", []).is_empty():
		return false
	# A new draft can contain a run of test claps. A pickup, a gap or a
	# custom tempo still belongs to the authored timeline.
	for phrase in chart.phrases:
		if TouchChart.playable_notes(phrase).is_empty():
			continue
		if chart.bpm != DEFAULT_BPM and not _fixed_draft:
			return false
		if not is_equal_approx(phrase.show_beat, roundf(phrase.show_beat)):
			return false
		var beats := {}
		for note in phrase.notes:
			beats[float(note.beat)] = true
		# Count distinct positions so chords do not affect the interval.
		var step := 0.5 if beats.has(0.5) else 1.0
		for i in beats.size():
			if not beats.has(i * step):
				return false
		if not is_equal_approx(phrase.response_beat, roundf(phrase.response_beat)):
			# An odd number of eighths puts the mirrored response on a
			# half beat. Only accept it if the test run fills both halves.
			var span := beats.size() * 0.5
			if (beats.size() > 1 and step != 0.5) or not is_equal_approx(phrase.length_beats, span) or not is_equal_approx(phrase.response_beat - phrase.show_beat, span):
				return false
	return true


func _start_beat_analysis(aligning_offset: bool) -> void:
	if _beat_analysis_thread != null:
		return
	if bpm_spin.get_line_edit().has_focus():
		bpm_spin.apply()
	if offset_spin.get_line_edit().has_focus():
		offset_spin.apply()
	# A no-op or cancelled analysis should not discard a paused audition.
	# _set_tempos and the offset setter stop it if the grid actually changes.
	if not _preview_paused:
		_stop_preview()
	var audio := TouchChart.load_audio(TouchChart.audio_path(chart, chart_path))
	if audio == null:
		_status("음원을 열 수 없어요. 음원 경로를 확인해 주세요.", true)
		return
	var detector := BpmDetector.new()
	var thread := Thread.new()
	var analysis_audio := audio.duplicate() as AudioStream
	_beat_analysis_phase = _pattern_pulse_phase()
	var action := detector.analyze.bind(analysis_audio, bpm_spin.value)
	_initial_grid_analysis = not aligning_offset and variable_bpm_check.button_pressed and _needs_initial_grid()
	if _initial_grid_analysis:
		_initial_grid_phrases = chart.phrases.duplicate(true)
		action = detector.analyze_new_song.bind(analysis_audio, bpm_spin.value)
	elif aligning_offset:
		action = detector.align_offset.bind(analysis_audio, float(chart.bpm), float(chart.offset_seconds), chart.get("bpm_changes", []).duplicate(true), _beat_analysis_phase)
	elif variable_bpm_check.button_pressed:
		action = detector.analyze_changes.bind(analysis_audio, bpm_spin.value, float(chart.offset_seconds), chart.get("bpm_changes", []).duplicate(true), _beat_analysis_phase)
	if thread.start(action, Thread.PRIORITY_LOW) != OK:
		_status("음원 분석을 시작할 수 없어요. 다시 시도해 주세요.", true)
		return
	_beat_analysis_thread = thread
	_beat_detector = detector
	_beat_analysis_cancelled = false
	_beat_analysis_button = offset_align_button if aligning_offset else bpm_find_button
	bpm_find_button.disabled = true
	variable_bpm_check.disabled = true
	tempo_list_button.disabled = true
	offset_align_button.disabled = true
	# Progress must not move the spin arrows under a click or long press.
	_beat_analysis_button.custom_minimum_size.x = _beat_analysis_button.size.x
	_beat_analysis_button.add_theme_color_override("font_disabled_color", AppStyle.MUTED)
	_show_analysis_progress(0)
	_status("현재 오프셋 주변의 박자를 찾고 있어요." if aligning_offset else "음원에서 BPM을 찾고 있어요. 분석이 끝나면 BPM 칸에 입력해요.")


func _show_analysis_progress(percent: int) -> void:
	var format_text := "%d%%" if _beat_analysis_button == offset_align_button else "분석 %d%%"
	_beat_analysis_button.text = format_text % percent


func _cancel_beat_analysis() -> void:
	if _beat_detector != null and not _beat_analysis_cancelled:
		_beat_analysis_cancelled = true
		_beat_detector.cancel()
		_status("음원 분석을 취소했어요.")


func _cancel_offset_alignment() -> void:
	if _beat_analysis_button == offset_align_button or variable_bpm_check.button_pressed:
		_cancel_beat_analysis()


func _poll_beat_analysis() -> void:
	if _beat_analysis_thread == null:
		return
	if _beat_analysis_thread.is_alive():
		_show_analysis_progress(_beat_detector.progress())
		return
	var result: Dictionary = _beat_analysis_thread.wait_to_finish()
	var aligning_offset := _beat_analysis_button == offset_align_button
	_beat_analysis_button.text = "미세 보정" if aligning_offset else "BPM 자동 찾기"
	_beat_analysis_button.remove_theme_color_override("font_disabled_color")
	_beat_analysis_button = null
	_beat_analysis_thread = null
	_beat_detector = null
	bpm_find_button.disabled = false
	variable_bpm_check.disabled = false
	tempo_list_button.disabled = false
	offset_align_button.disabled = false
	if _beat_analysis_cancelled:
		return
	if (aligning_offset or variable_bpm_check.button_pressed) and not is_equal_approx(_beat_analysis_phase, _pattern_pulse_phase()):
		_status("분석 중 패턴의 정박 위치가 바뀌었어요. 다시 분석해 주세요.")
		return
	if aligning_offset and result.has("suggested_offset"):
		_confirm_offset(float(result.suggested_offset))
		return
	if not str(result.error).is_empty():
		_status(str(result.error), true)
		return
	if aligning_offset:
		var before := float(chart.offset_seconds)
		_apply_alignment(float(result.offset_seconds))
		var after := float(chart.offset_seconds)
		var change_ms := roundi((after - before) * 1000.0)
		if result.get("grid_drifts", false):
			_status("첫 박 %.3f초 (%+dms) · 구간별 차이가 있어요. ‘변속 고려’를 켜고 BPM 자동 찾기를 눌러 주세요." % [after, change_ms])
		elif change_ms == 0:
			_status("찾은 첫 박자가 현재 값과 같아요 · %.3f초" % after)
		else:
			_status("첫 박자 보정 · %.3f초 → %.3f초 (%+dms) · 구간 듣기로 확인해 보세요." % [before, after, change_ms])
		return
	if _initial_grid_analysis:
		if not _needs_initial_grid() or chart.phrases != _initial_grid_phrases:
			_status("분석 중 채보가 바뀌어 자동 박자 설정을 취소했어요.")
			return
		_set_tempos(float(result.bpm), result.get("bpm_changes", []))
		if result.has("offset_seconds"):
			offset_spin.value = float(result.offset_seconds)
			var source := " (후속 박자에서 추정)" if result.get("first_beat_inferred", false) else ""
			_status("새 곡 분석 완료 · 시작 %.3f BPM · 첫 박 %.3f초%s · 변속 %d곳" % [float(result.bpm), offset_spin.value, source, result.bpm_changes.size()])
		else:
			_status("시작 %.3f BPM · 첫 박을 확정하지 못했어요. 오프셋을 확인해 주세요." % float(result.bpm))
		return
	if result.get("kept_timing", false):
		_status("현재 구간 BPM이 음원의 반복 박자에 더 잘 맞아 기존 타이밍을 유지했어요.")
		return
	# Trying fixed mode on a new draft gives us a tempo hint, but has
	# not located beat zero yet. Preserve that distinction until an edit.
	var fixed_hint := not variable_bpm_check.button_pressed and _needs_initial_grid()
	_set_tempos(float(result.bpm), result.get("bpm_changes", []))
	_fixed_draft = fixed_hint
	if result.get("measured_grid", false):
		offset_spin.value = float(result.offset_seconds)
		_status("변속 분석 완료 · 시작 %.3f BPM · 첫 박 %.3f초 · 변속 %d곳" % [float(result.bpm), offset_spin.value, result.bpm_changes.size()])
	elif result.has("bpm_changes"):
		_status("변속 분석 완료 · 시작 %.3f BPM, 변속 %d곳 · 구간 BPM에서 시작 박과 BPM을 확인하세요." % [float(result.bpm), result.bpm_changes.size()])
	elif result.get("grid_drifts", false):
		_status("고정 %.3f BPM에서는 구간에 따라 정박이 밀려요. 첫 박자 오프셋을 맞춘 뒤 ‘변속 고려’를 켜고 다시 찾아 주세요." % float(result.bpm))
	else:
		_status("BPM 자동 찾기 완료 · %.3f BPM을 입력했어요. 구간 듣기로 박자를 확인해 주세요." % float(result.bpm))


# A fine offset translates every note equally. Keep a paused phrase on
# its musical beat, including earlier judgments. Cursor previews and
# explicit audio cuts have separate end times and use the normal restart.
func _apply_alignment(offset: float) -> void:
	if not _preview_paused or not is_finite(_preview_session.start_beat) or TouchChart.has_audio_end(chart):
		offset_spin.value = offset
		return
	offset_spin.set_value_no_signal(offset)
	var shift := offset_spin.value - float(chart.offset_seconds)
	if absf(shift) < 0.000001:
		return
	chart.offset_seconds = offset_spin.value
	_fixed_draft = false
	_preview_follow_from += shift
	_preview_end += shift
	for note in _preview_session.notes:
		note.time += shift
	clock.shift_pause(shift)
	playtest.shift_pause(shift)
	_preview_notes_changed = true
	_refresh_song_times()
	_update_preview(clock.seconds())
	_mark_dirty()


func _confirm_offset(suggested: float) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "첫 박자 오프셋 후보"
	dialog.dialog_text = "미세 보정 범위 밖에서 반복되는 박자를 찾았어요.\n첫 박자를 %.3f초에서 %.3f초로 옮길까요?" % [float(chart.offset_seconds), suggested]
	dialog.ok_button_text = "적용"
	dialog.cancel_button_text = "취소"
	dialog.confirmed.connect(func() -> void:
		offset_spin.value = suggested
		_status("첫 박자를 %.3f초로 옮겼어요. 구간 듣기로 확인해 주세요." % suggested)
	)
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible: dialog.queue_free()
	)
	add_child(dialog)
	_status("미세 보정 범위 밖에서 첫 박자 후보 %.3f초를 찾았어요." % suggested)
	dialog.popup_centered()


func _exit_tree() -> void:
	if _beat_analysis_thread != null:
		_beat_detector.cancel()
		_beat_analysis_thread.wait_to_finish()


func _save() -> void:
	if chart_path.is_empty() or chart_path.begins_with("res://") or not FileAccess.file_exists(chart_path):
		_save_as()
	else:
		_save_to(chart_path)


func _save_as() -> void:
	var directory := _save_directory()
	var filename := chart_path.get_file() if not chart_path.is_empty() and not chart_path.begins_with("res://") else str(chart.title).validate_filename() + ".json"
	# Set folder and filename together, including for the Windows native dialog.
	save_dialog.current_path = directory.path_join(filename)
	save_dialog.popup_centered_ratio(0.8)


func _save_directory() -> String:
	# Save As stays beside the current document. New charts start beside their
	# external audio, so a song and its charts can travel together between PCs.
	var candidates: Array[String] = []
	if not chart_path.is_empty() and not chart_path.begins_with("res://"):
		candidates.append(ProjectSettings.globalize_path(chart_path).get_base_dir())
	var audio := TouchChart.audio_path(chart, chart_path)
	if not audio.begins_with("res://"):
		candidates.append(ProjectSettings.globalize_path(audio).get_base_dir())
	candidates.append(ProjectSettings.globalize_path("res://Songs"))
	candidates.append(OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS))
	for directory in candidates:
		if not directory.is_empty() and DirAccess.dir_exists_absolute(directory):
			return directory
	return OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP)


func _save_to(path: String) -> void:
	effects.apply_focused_field()
	if path.get_extension().to_lower() != "json":
		path += ".json"
	var error := TouchChart.write(chart, chart_path, path)
	if not error.is_empty():
		_status(error, true)
		return
	var result := TouchChart.read(path)
	if not str(result.error).is_empty():
		_status("저장한 채보를 다시 열 수 없어요: " + str(result.error), true)
		return
	var effect_index := effects.selected
	var cursor := effects.track.cursor
	chart = result.chart
	chart_path = path
	dirty = false
	if _preview_paused:
		_preview_session.chart = chart
		playtest.chart = chart
	_refresh(_preview_paused)
	effects.select_effect(effect_index)
	if effects.visible and not _preview_paused:
		_preview_effects_at(cursor)
	_remember_chart(path)
	_status("저장했어요: " + ProjectSettings.globalize_path(path))


func _audio_for_preview() -> AudioStream:
	var error := TouchChart.validate(chart, false)
	if not error.is_empty():
		_status(error, true)
		return null
	var audio := TouchChart.load_audio(TouchChart.audio_path(chart, chart_path))
	if audio == null:
		_status("음원 경로를 확인해 주세요.", true)
		return null
	return audio


func _sync_effects_extent() -> void:
	var path := TouchChart.audio_path(chart, chart_path)
	if path != _effects_audio_path:
		var stream := TouchChart.load_audio(path)
		_effects_audio_length = stream.get_length() if stream != null else 0.0
		_effects_audio_path = path
	effects.audio_end = TouchChart.seconds_to_beat(chart, TouchChart.audio_end_seconds(chart, _effects_audio_length))


func _seek_effects(beat: float) -> void:
	if clock.running:
		_listen(true, beat)
	else:
		if _preview_paused:
			_stop_preview()
		_preview_effects_at(beat)


func _preview_effects_at(beat: float) -> void:
	var time := TouchChart.beat_to_seconds(chart, beat)
	playtest.chart = chart
	playtest._reset_session(RhythmSession.new(chart))
	playtest._update_phase(time)
	playtest._show_demo_at(time)
	var phase := playtest.session.phase_at(time)
	playtest.demo_pad.visuals_paused = true
	playtest.state = "paused"
	playtest.input_pad.interactive = false
	if phase.index >= 0:
		_display_phrase(phase.index, beat >= float(chart.phrases[phase.index].response_beat))
	timeline.playhead = float(phase.beat) if phase.index >= 0 else -1.0
	timeline.queue_redraw()
	effects.set_cursor(beat)


func _refresh_preview_transport() -> void:
	preview_transport_button.icon = PAUSE_ICON if clock.running else PLAY_ICON
	var action := "선택한 패턴의 시범부터 듣기" if not effects.visible else "여기부터 재생"
	if clock.running:
		action = "일시정지"
	elif _preview_paused:
		action = "이어서 재생"
	preview_transport_button.tooltip_text = action
	preview_transport_button.accessibility_name = action


func _toggle_preview() -> void:
	if clock.running:
		clock.pause()
		var time := clock.seconds()
		if time >= _preview_end:
			_stop_preview()
			return
		_update_preview(time)
		playtest.stop_listening()
		note_sounds.stop()
	elif _preview_paused:
		if _preview_notes_changed:
			var audio := _audio_for_preview()
			if audio == null:
				return
			var time := clock.seconds()
			_refresh_edited_preview_notes(time)
			_prepare_preview_sounds(audio, TouchChart.audio_end_seconds(chart, audio.get_length()), time)
			clock.resume(note_sounds.demo_mix if note_sounds.demo_mix != null else audio)
			_preview_notes_changed = false
		else:
			clock.resume()
		playtest.resume_listening()
	elif effects.visible:
		var end_beat := maxf(TouchChart.end_beat(chart), effects.audio_end)
		var cursor := effects.track.cursor
		_listen(true, 0.0 if is_equal_approx(cursor, end_beat) else cursor)
	else:
		_listen()
	_refresh_preview_transport()


func _listen(continuous: bool = false, cursor_beat: float = -INF) -> void:
	_stop_preview()
	var audio := _audio_for_preview()
	if audio == null:
		return
	var phrase: Dictionary = chart.phrases[selected]
	_preview_continuous = continuous
	var start: float
	if is_finite(cursor_beat):
		start = maxf(0, TouchChart.beat_to_seconds(chart, cursor_beat))
		_preview_follow_from = start
		_preview_session = RhythmSession.new(chart)
		_preview_session.notes = _preview_session.notes.filter(func(note: Dictionary): return note.time >= start)
		_preview_end = maxf(TouchChart.beat_to_seconds(chart, _preview_session.end_beat), TouchChart.audio_end_seconds(chart, audio.get_length()))
		if start >= _preview_end:
			_stop_preview()
			_status("재생할 구간의 끝에 도착했어요. 앞쪽 박자를 선택해 주세요.")
			return
	else:
		_preview_follow_from = TouchChart.beat_to_seconds(chart, float(phrase.show_beat))
		_preview_session = RhythmSession.new(chart, float(phrase.show_beat), -1 if continuous else selected)
		_preview_end = TouchChart.beat_to_seconds(chart, _preview_session.end_beat)
		start = TransitionWarning.section_start_seconds(chart, phrase)
	var audio_end := TouchChart.audio_end_seconds(chart, audio.get_length())
	_prepare_preview_sounds(audio, audio_end)
	playtest_window.show()
	playtest_window.title = "플레이테스트 · %s" % str(chart.title)
	playtest.begin(_preview_session, start, _preview_end)
	var mix: AudioStream = note_sounds.demo_mix if note_sounds.demo_mix != null else audio
	# The synchronized clap stem may ring out just past the music's EOF.
	if audio_end == audio.get_length() and not TouchChart.has_audio_end(chart):
		audio_end = mix.get_length()
	clock.start(mix, start, audio_end, TouchChart.audio_fade_out_seconds(chart, audio.get_length()))
	_update_preview(clock.seconds())
	_refresh_preview_transport()


func _refresh_edited_preview_notes(time: float) -> void:
	var edited := RhythmSession.new(chart, _preview_session.start_beat, -1 if _preview_continuous else selected)
	# Match by authored time and cell so simultaneous hits and early judgments
	# survive the edit. A note newly inserted behind the playhead has no input to judge.
	var previous := {}
	for note in _preview_session.notes:
		# Offset translation and re-integrating the BPM map can differ
		# by floating-point roundoff. Match the same source microsecond.
		previous.get_or_add(roundi(note.time * 1000000.0), {})[note.cell] = note
	_preview_session.notes.clear()
	for note in edited.notes:
		var existing: Dictionary = previous.get(roundi(note.time * 1000000.0), {}).get(note.cell, {})
		if not existing.is_empty():
			_preview_session.notes.append(existing)
		elif note.time >= time:
			_preview_session.notes.append(note)
	_preview_session.demo_times = edited.demo_times
	_preview_session.demo_chords_at = edited.demo_chords_at
	playtest.repeat_indicators.configure(_preview_session)


func _prepare_preview_sounds(audio: AudioStream, audio_end: float, from_seconds: float = 0.0) -> void:
	var start := maxf(from_seconds, _preview_follow_from)
	var end := minf(audio_end, _preview_end)
	var sound := note_sounds.config.sound
	var mix_until := end - sound.get_length() if sound != null else -INF
	# A clap starting in the last few samples still belongs on the music
	# clock. Give its stem room to decay after a natural end. Section stops
	# and authored cutoffs keep their existing live feedback tail.
	if sound != null and not TouchChart.has_audio_end(chart) and _preview_end > audio_end:
		end = minf(_preview_end, audio_end + sound.get_length())
		mix_until = end - sound.get_length()
	_demo_claps = PreviewClaps.new(_preview_session.demo_times, start, _preview_end, mix_until)
	var auto_times := PackedFloat64Array()
	if playtest.auto_mode:
		_auto_claps = _remaining_auto_claps(start, mix_until)
		auto_times = _auto_claps.mixed_times()
	note_sounds.prepare_demo_mix(audio, _demo_claps.mixed_times(), end, true, auto_times)


func _remaining_auto_claps(start: float, mix_until: float = -INF) -> PreviewClaps:
	var times := PackedFloat64Array()
	for note in _preview_session.notes:
		if not note.done:
			times.append(note.time)
	return PreviewClaps.new(times, start, _preview_end, mix_until)


func _set_preview_auto(enabled: bool) -> void:
	if _preview_session != null:
		var time := minf(clock.seconds(), _preview_end)
		playtest.advance_to(time)
		_play_preview_sounds(time)
		# After manual play, only schedule remaining answers. An early hit
		# may already have resolved a note whose authored onset is ahead.
		_auto_claps = _remaining_auto_claps(maxf(time, _preview_follow_from)) if enabled else null
		note_sounds.disable_auto_track()
	playtest.set_auto(enabled)


func _play_preview_sounds(time: float) -> void:
	if not clock.running:
		return
	_demo_claps.play_until(time, note_sounds)
	if _auto_claps != null:
		_auto_claps.play_until(time, note_sounds)


func _stop_preview(stop_feedback: bool = true) -> void:
	if clock.running and _preview_session != null:
		var stop_time := minf(clock.seconds(), _preview_end)
		playtest.advance_to(stop_time)
		effects.set_cursor(TouchChart.seconds_to_beat(chart, stop_time), effects.visible)
	playtest.stop_listening()
	playtest_window.title = "플레이테스트 · 듣기 대기"
	clock.stop()
	note_sounds.demo_mix = null
	if stop_feedback:
		note_sounds.stop()
	_demo_claps = null
	_auto_claps = null
	_preview_continuous = false
	_preview_notes_changed = false
	_preview_follow_from = 0.0
	_preview_session = null
	_refresh_preview_transport()
	timeline.clear_preview()
	preview_pad.clear()
	if preview_label != null:
		preview_label.text = PREVIEW_HINT


func _process(_delta: float) -> void:
	_poll_beat_analysis()
	if not clock.running:
		return
	var time := clock.seconds()
	if time >= _preview_end:
		_play_preview_sounds(_preview_end)
		# Let the last clap finish when a section ends naturally.
		_stop_preview(false)
		return
	_update_preview(time)


func _update_preview(time: float) -> void:
	playtest.advance_to(time)
	_play_preview_sounds(time)
	preview_pad.clear()
	timeline.preview_highlights.clear()
	var phase := _preview_session.phase_at(time)
	effects.set_cursor(phase.song_beat, effects.visible, time)
	# Follow the song without restarting audio or treating selection as an edit.
	# Keep the chosen phrase visible during its one-beat lead-in.
	if _preview_continuous and time >= _preview_follow_from and int(phase.index) >= 0 and int(phase.index) != selected:
		_display_phrase(int(phase.index))
	if int(phase.index) == selected:
		var in_response := float(phase.song_beat) >= float(chart.phrases[selected].response_beat)
		if pattern_strip.response_selected != in_response:
			pattern_strip.select(selected, in_response)
		timeline.response_selected = in_response
		timeline.playhead = float(phase.beat)
		if phase.kind == "wait":
			preview_label.text = "쉬기 · 양쪽 대기  ·  " + SongTime.format_seconds(time)
		else:
			preview_label.text = "%s · %.2f박  ·  %s" % ["시범" if phase.kind == "demo" else "재현", float(phase.beat), SongTime.format_seconds(time)]
		if _preview_continuous:
			preview_label.text = "연속 · %02d/%02d\n%s" % [selected + 1, chart.phrases.size(), preview_label.text]
	else:
		timeline.playhead = -1.0
		preview_label.text = ("연속 듣기\n다음 구간 대기" if _preview_continuous else "재생 준비") + "  ·  " + SongTime.format_seconds(time)
	var phrase: Dictionary = chart.phrases[selected]
	var notes := TouchChart.playable_notes(phrase)
	for start_beat in [float(phrase.show_beat), float(phrase.response_beat)]:
		for index in range(notes.size()):
			var note: Dictionary = notes[index]
			var note_time := TouchChart.beat_to_seconds(chart, start_beat + float(note.beat))
			var elapsed := time - note_time
			if elapsed < 0.0 or elapsed >= PREVIEW_FLASH_SECONDS:
				continue
			var strength := 1.0 - elapsed / PREVIEW_FLASH_SECONDS
			# Multiple nearby notes may share a cell; keep its most recent pulse.
			var cell := int(note.cell)
			preview_pad.flash(cell, false, strength)
			timeline.preview_highlights[index] = maxf(float(timeline.preview_highlights.get(index, 0.0)), strength)
	timeline.queue_redraw()


func _mark_dirty() -> void:
	dirty = true
	_update_path()
	var error := TouchChart.validate(chart)
	_status("편집 중 · 저장되지 않은 변경사항이 있어요." if error.is_empty() else error, not error.is_empty())


func _update_path() -> void:
	path_label.text = ("● " if dirty else "") + ("아직 저장하지 않은 채보" if chart_path.is_empty() else chart_path)
	path_label.tooltip_text = "저장을 눌러 폴더와 파일 이름을 선택해 주세요." if chart_path.is_empty() else ProjectSettings.globalize_path(chart_path)
	DisplayServer.window_set_title("%s%s · TouchPattern Chart Maker" % ["* " if dirty else "", str(chart.get("title", ""))])


func _status(text: String, failed: bool = false) -> void:
	status_label.text = text
	status_label.add_theme_color_override("font_color", AppStyle.RED if failed else AppStyle.MUTED)


func _confirm_discard(action: Callable) -> void:
	if not dirty:
		action.call()
		return
	_stop_preview()
	var dialog := ConfirmationDialog.new()
	dialog.title = "저장되지 않은 변경사항"
	dialog.dialog_text = "저장되지 않은 편집 내용을 버리고 계속할까요?"
	dialog.ok_button_text = "버리고 계속"
	dialog.cancel_button_text = "취소"
	dialog.confirmed.connect(action)
	dialog.visibility_changed.connect(func() -> void:
		if not dialog.visible: dialog.queue_free()
	)
	add_child(dialog)
	dialog.popup_centered()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.is_command_or_control_pressed() and event.keycode == KEY_S:
		if event.shift_pressed: _save_as()
		else: _save()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_confirm_discard(func() -> void: get_tree().quit())
