class_name GuiEditor
extends Control

enum Screen { GAME, TITLE, TRANSITION, SONG_SELECT, PAUSE, RESULT }

const PREVIEW_SIZES := [Vector2i(540, 960), Vector2i(390, 844), Vector2i(768, 1024), Vector2i(960, 540)]
const TRANSITIONS := [Vector2i(4, 2), Vector2i(2, 4), Vector2i(4, 1), Vector2i(2, 1), Vector2i(1, 2), Vector2i(1, 4)]
const REPEAT_PREVIEW_PHASE := 2
const REPEAT_LAYOUT_KEYS := [&"repeat_orientation", &"repeat_right_first_tiles", &"repeat_bottom_first_tiles", &"repeat_include_current", &"repeat_absorb_enabled"]

var layout_path := GuiLayout.PATH
var layout: GuiLayout
var unsaved := false
var saved_values: Dictionary
var size_sliders: Dictionary = {}
var size_spins: Dictionary = {}
var sky_quality := OptionButton.new()
var screen_select := OptionButton.new()
var size_select := OptionButton.new()
var phase_select := OptionButton.new()
var repeat_mode_select := OptionButton.new()
var repeat_count_select := OptionButton.new()
var repeat_direction_selects: Array[OptionButton] = []
var repeat_length_select := OptionButton.new()
var repeat_step_select := OptionButton.new()
var repeat_effect_settings := VBoxContainer.new()
var repeat_transport := VBoxContainer.new()
var repeat_interval_select := OptionButton.new()
var repeat_speed := SpinBox.new()
var repeat_scrub := HSlider.new()
var repeat_zoom := Button.new()
var repeat_time_label := AppStyle.label("", 13, AppStyle.MUTED)
var repeat_play_button: Button
var repeat_restart_button: Button
var repeat_playing := false
var repeat_time := 0.0
var _repeat_motion := false
var _repeat_cell := 1
var beat_select := OptionButton.new()
var color_button := ColorPickerButton.new()
var color_hex := AppStyle.label("", 14)
var cue_preview: RhythmSession
var fade_graph := preload("res://scripts/ui/diamond_fade_graph.gd").new()
var game_settings := VBoxContainer.new()
var transition_settings := VBoxContainer.new()
var direction_select := OptionButton.new()
var tempo_row := HBoxContainer.new()
var preview_bpm := SpinBox.new()
var preview_play_button: Button
var preview_beat_label := AppStyle.label("", 13, AppStyle.MUTED)
var cue_beat_label := AppStyle.label("", 14, AppStyle.MUTED)
var preview_beat := 0.0
var preview_start_beat := 0.0
var title_settings := VBoxContainer.new()
var song_settings := VBoxContainer.new()
var pause_settings := VBoxContainer.new()
var pause_part := OptionButton.new()
var pause_details := VBoxContainer.new()
var pause_scale_slider := HSlider.new()
var pause_percent := AppStyle.label("", 16)
var pause_reset: Button
var pause_canvas := preload("res://scripts/ui/pause_edit_canvas.gd").new()
var result_canvas := preload("res://scripts/ui/result_edit_canvas.gd").new()
var result_settings := preload("res://scripts/ui/result_edit_inspector.gd").new()
var result_preview := preload("res://scripts/ui/result_screen.gd").new()
var result_variant := OptionButton.new()
var song_sections := TabContainer.new()
var rank_settings := VBoxContainer.new()
var level_settings := VBoxContainer.new()
var record_settings := VBoxContainer.new()
var record_variant := OptionButton.new()
var sweep_hint := _hint("")
var _rank_preview_accuracy := 100.0
var level_choices := ButtonGroup.new()
var rank_choices := ButtonGroup.new()
var preview_song := OptionButton.new()
var dial_preview_button: Button
var status := AppStyle.label("", 13, AppStyle.MUTED)
var save_button: Button
var reset_button: Button
var preview_area := Control.new()
var preview_frame := SubViewportContainer.new()
var preview_viewport := SubViewport.new()
var player_preview := PlayerView.new()
var title_preview := FrontMenu.new()


func _ready() -> void:
	theme = AppStyle.make_theme()
	theme.set_stylebox("panel", "PopupPanel", AppStyle.box(AppStyle.PANEL, 12, AppStyle.LINE))
	layout = GuiLayout.read(layout_path)
	_build_ui()
	saved_values = _values()
	_build_preview()
	_sync_controls()
	_show_screen(Screen.GAME)
	_refresh_dirty()


func _build_ui() -> void:
	var background := ColorRect.new()
	background.color = Color("0d101b")
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	margin.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	var heading := AppStyle.label("GUI 에디터", 26)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	var live := AppStyle.label("●  LIVE PREVIEW", 12, GameGrid.TEAL)
	live.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(live)
	reset_button = AppStyle.button("기본값으로", _reset)
	reset_button.custom_minimum_size.y = 42
	header.add_child(reset_button)
	save_button = AppStyle.button("저장·적용  Ctrl+S", _save)
	save_button.custom_minimum_size = Vector2(140, 42)
	header.add_child(save_button)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 24)
	column.add_child(body)
	var sidebar := AppStyle.card()
	sidebar.custom_minimum_size.x = 320
	body.add_child(sidebar)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sidebar.add_child(scroll)
	var inspector := VBoxContainer.new()
	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector.add_theme_constant_override("separation", 22)
	scroll.add_child(inspector)
	inspector.add_child(AppStyle.label("편집할 화면", 13, AppStyle.MUTED))
	screen_select.add_item("게임 화면")
	screen_select.add_item("시작 화면")
	screen_select.add_item("전환 화면")
	screen_select.add_item("곡 선택 화면")
	screen_select.add_item("일시정지 화면")
	screen_select.add_item("리절트 화면")
	screen_select.custom_minimum_size.y = 44
	screen_select.item_selected.connect(_show_screen)
	inspector.add_child(screen_select)
	inspector.add_child(HSeparator.new())
	game_settings.add_theme_constant_override("separation", 24)
	inspector.add_child(game_settings)
	_build_palette()
	_build_repeat_settings()
	var glow_settings := VBoxContainer.new()
	game_settings.add_child(glow_settings)
	glow_settings.add_child(AppStyle.label("시범 타일 잔광", 16))
	_add_control(glow_settings, "demo_glow_quarter_ms", "4분음표 이상", AppStyle.TEXT, GuiLayout.MIN_DEMO_GLOW_MS, GuiLayout.MAX_DEMO_GLOW_MS, 1, "ms")
	_add_control(glow_settings, "demo_glow_eighth_ms", "8분 이상 · 4분 미만", AppStyle.TEXT, GuiLayout.MIN_DEMO_GLOW_MS, GuiLayout.MAX_DEMO_GLOW_MS, 1, "ms")
	_add_control(glow_settings, "demo_glow_sixteenth_ms", "16분 이상 · 8분 미만", AppStyle.TEXT, GuiLayout.MIN_DEMO_GLOW_MS, GuiLayout.MAX_DEMO_GLOW_MS, 1, "ms")
	glow_settings.add_child(_hint("다음 시범 노트까지의 간격으로 선택합니다. 16분보다 짧으면 16분 설정을, 마지막 타는 4분 설정을 씁니다. 저장하면 플레이테스트에 바로 적용됩니다."))
	_add_control(game_settings, "demo_grid_size", "시범 그리드", AppStyle.TEXT, GuiLayout.MIN_GRID_SIZE, GuiLayout.MAX_GRID_SIZE, 1, "px")
	_add_control(game_settings, "play_grid_size", "플레이 그리드", GameGrid.TEAL, GuiLayout.MIN_GRID_SIZE, GuiLayout.MAX_GRID_SIZE, 1, "px")
	game_settings.add_child(_hint("2×2 그리드의 한 변 길이를 조절합니다.\n중심 위치는 유지됩니다.\n\n기준 화면: 540 × 960\n기본 크기: 260 × 260"))
	var orbit_settings := VBoxContainer.new()
	orbit_settings.add_theme_constant_override("separation", 12)
	game_settings.add_child(orbit_settings)
	orbit_settings.add_child(AppStyle.label("시범 타일 원호", 16))
	_add_control(orbit_settings, "orbit_range_percent", "그라데이션 범위", AppStyle.TEXT, 0, 100, 1, "%")
	_add_control(orbit_settings, "orbit_offset_y", "세로 이동", AppStyle.TEXT, -GuiLayout.MAX_ORBIT_OFFSET_Y, GuiLayout.MAX_ORBIT_OFFSET_Y, 1, "px")
	orbit_settings.add_child(_hint("범위를 넓히면 원호가 위아래로 길어집니다. 0%에서는 양옆 마름모만 보입니다.\n세로 이동 값이 양수면 원호와 양옆 마름모가 함께 내려갑니다."))
	var cue_settings := VBoxContainer.new()
	game_settings.add_child(cue_settings)
	cue_settings.add_child(AppStyle.label("전환 마름모", 16))
	cue_settings.add_child(AppStyle.label("페이드인 밝기", 16))
	cue_settings.add_child(fade_graph)
	cue_settings.add_child(_hint("점을 좌우로 끌어 박자를, 위아래로 끌어 밝기를 조절하세요."))
	fade_graph.edited.connect(_change_fade_points)
	_add_control(cue_settings, "diamond_distance", "이동 거리", AppStyle.TEXT, 0, GuiLayout.MAX_DIAMOND_DISTANCE, 1, "px")
	cue_settings.add_child(_hint("플레이와 다음 시범의 첫 박에 테두리가 모입니다. 전환 2박 전부터 움직이며, 1박 패턴에서는 한 박에 모입니다."))
	var timing_settings := VBoxContainer.new()
	timing_settings.add_theme_constant_override("separation", 12)
	game_settings.add_child(timing_settings)
	timing_settings.add_child(AppStyle.label("상세 판정 보기", 16))
	_add_control(timing_settings, "timing_scale_percent", "글자 크기", AppStyle.TEXT, GuiLayout.MIN_TIMING_SCALE, GuiLayout.MAX_TIMING_SCALE, 1, "%")
	_add_control(timing_settings, "timing_offset_x", "가로 이동", AppStyle.TEXT, -GuiLayout.MAX_TIMING_OFFSET_X, GuiLayout.MAX_TIMING_OFFSET_X, 1, "px")
	_add_control(timing_settings, "timing_offset_y", "세로 이동", AppStyle.TEXT, GuiLayout.MIN_TIMING_OFFSET_Y, GuiLayout.MAX_TIMING_OFFSET_Y, 1, "px")
	timing_settings.add_child(_hint("기본 위치에서 이동합니다. +값은 오른쪽·아래 방향입니다."))
	inspector.add_child(title_settings)
	title_settings.add_child(AppStyle.label("시작 화면 로고", 16))
	_add_control(title_settings, "title_glow_percent", "네온 번짐 범위", AppStyle.TEXT, 0, 200, 1, "%")
	_add_control(title_settings, "title_frame_percent", "큰 마름모 두께", AppStyle.TEXT, 40, 200, 1, "%")
	_add_control(title_settings, "title_marker_percent", "작은 마름모 두께", AppStyle.TEXT, 40, 200, 1, "%")
	_add_control(title_settings, "title_tile_outline_percent", "정사각형 테두리 두께", AppStyle.TEXT, 40, 200, 1, "%")
	title_settings.add_child(HSeparator.new())
	title_settings.add_child(AppStyle.label("성운과 별", 16))
	title_settings.add_child(AppStyle.label("배경 렌더링 품질", 16))
	for tier in ["Low", "Medium", "High", "Ultra"]:
		sky_quality.add_item(tier)
	sky_quality.item_selected.connect(_change_setting.bind("title_sky_quality"))
	title_settings.add_child(sky_quality)
	_add_control(title_settings, "title_bloom_percent", "고휘도 광채", AppStyle.TEXT, 0, 200, 1, "%")
	_add_control(title_settings, "title_nebula_percent", "성운 밝기", AppStyle.TEXT, 0, 200, 1, "%")
	_add_control(title_settings, "title_stars_percent", "별 밝기", AppStyle.TEXT, 0, 200, 1, "%")
	_add_control(title_settings, "title_star_core_percent", "별 중심핵 크기", AppStyle.TEXT, 50, 150, 1, "%")
	_add_control(title_settings, "title_star_halo_percent", "밝은 별의 외부 광채 크기", AppStyle.TEXT, 50, 200, 1, "%")
	_add_control(title_settings, "title_breath_percent", "성운 밝기 변화 폭", AppStyle.TEXT, 0, 40, 1, "%")
	_add_control(title_settings, "title_reveal_seconds", "등장 시간", AppStyle.TEXT, 0, 30, 0.5, "초")
	title_settings.add_child(AppStyle.button("등장 연출 다시 보기", title_preview.replay_sky_intro))
	inspector.add_child(tempo_row)
	inspector.add_child(transition_settings)
	_build_transition_settings()
	inspector.add_child(song_settings)
	_build_song_settings()
	inspector.add_child(pause_settings)
	_build_pause_settings()
	result_settings.canvas = result_canvas
	inspector.add_child(result_settings)
	result_canvas.edited.connect(_refresh_dirty)
	result_settings.pending_edit.connect(_refresh_dirty.bind(true))
	result_settings.size_spin.get_line_edit().focus_exited.connect(_refresh_dirty, CONNECT_DEFERRED)
	var preview_column := VBoxContainer.new()
	preview_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(preview_column)
	var toolbar := HBoxContainer.new()
	preview_column.add_child(toolbar)
	var caption := AppStyle.label("실제 화면 미리보기", 14, AppStyle.MUTED)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toolbar.add_child(caption)
	preview_song.fit_to_longest_item = false
	preview_song.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	preview_song.custom_minimum_size = Vector2(186, 40)
	preview_song.accessibility_name = "미리보기 곡"
	preview_song.item_selected.connect(func(index: int) -> void: title_preview.dial.select_index(index, false))
	toolbar.add_child(preview_song)
	toolbar.add_child(cue_beat_label)
	phase_select.add_item("시범")
	phase_select.add_item("플레이")
	phase_select.add_item("연타 시범")
	phase_select.custom_minimum_size.y = 40
	phase_select.item_selected.connect(_select_phase)
	toolbar.add_child(phase_select)
	for pair: Vector2i in TRANSITIONS:
		direction_select.add_item("%d박 → %d박" % [pair.x, pair.y])
	direction_select.custom_minimum_size.y = 40
	direction_select.item_selected.connect(func(_index: int) -> void: _prepare_transition_preview())
	toolbar.add_child(direction_select)
	result_variant.add_item("일반 결과")
	result_variant.add_item("FULL COMBO")
	result_variant.add_item("ALL PERFECT")
	result_variant.select(RhythmSession.Achievement.FULL_COMBO)
	result_variant.accessibility_name = "리절트 달성 상태 미리보기"
	result_variant.custom_minimum_size.y = 40
	result_variant.item_selected.connect(func(_index: int) -> void: _show_result_preview())
	toolbar.add_child(result_variant)
	for dimensions in PREVIEW_SIZES:
		size_select.add_item("%d × %d" % [dimensions.x, dimensions.y])
	size_select.custom_minimum_size.y = 40
	size_select.item_selected.connect(func(_index: int) -> void: _layout_preview())
	toolbar.add_child(size_select)
	var preview_panel := PanelContainer.new()
	preview_panel.add_theme_stylebox_override("panel", AppStyle.box(Color("080a12"), 16, AppStyle.LINE))
	preview_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	preview_column.add_child(preview_panel)
	preview_area.custom_minimum_size = Vector2(280, 400)
	preview_area.clip_contents = true
	preview_panel.add_child(preview_area)
	preview_area.resized.connect(_layout_preview)
	preview_area.gui_input.connect(_song_preview_input)
	_build_repeat_transport(preview_column)
	status.custom_minimum_size.y = 24
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(status)


func _hint(text: String) -> Label:
	var label := AppStyle.label(text, 13, AppStyle.MUTED)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _build_palette() -> void:
	var column := VBoxContainer.new()
	game_settings.add_child(column)
	column.add_child(AppStyle.label("시범 색상", 16))
	var row := HBoxContainer.new()
	column.add_child(row)
	for beats: int in GuiLayout.BEAT_COLORS:
		beat_select.add_item("%d박" % beats, beats)
	beat_select.custom_minimum_size = Vector2(78, 40)
	beat_select.item_selected.connect(func(_index: int) -> void: _show_palette())
	row.add_child(beat_select)
	color_button.edit_alpha = false
	color_button.edit_intensity = false
	color_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	color_button.custom_minimum_size = Vector2(52, 40)
	color_button.tooltip_text = "팔레트 열기 · RGB, HSV 또는 HEX로 조정"
	color_button.color_changed.connect(_change_color)
	row.add_child(color_button)
	color_hex.custom_minimum_size.x = 78
	color_hex.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(color_hex)


func _show_palette() -> void:
	var color := layout.demo_color(beat_select.get_selected_id())
	color_button.color = color
	color_hex.text = "#" + color.to_html(false).to_upper()
	_show_phase(phase_select.selected)


func _change_color(color: Color) -> void:
	layout.set(GuiLayout.BEAT_COLORS[beat_select.get_selected_id()], color)
	color_hex.text = "#" + color.to_html(false).to_upper()
	_show_phase(phase_select.selected)
	_refresh_dirty()


func _build_repeat_settings() -> void:
	var column := VBoxContainer.new()
	game_settings.add_child(column)
	column.add_child(AppStyle.label("연타 별빛", 16))
	repeat_count_select.add_item("현재 타 포함 · 3연타에 별 3개")
	repeat_count_select.add_item("다음 타부터 · 3연타에 별 2개")
	repeat_count_select.add_item("타격에 맞춰 테두리로 흡수")
	repeat_count_select.allow_reselect = true
	repeat_count_select.custom_minimum_size.y = 40
	repeat_count_select.item_selected.connect(_change_repeat_count)
	column.add_child(repeat_count_select)
	repeat_mode_select.add_item("가로 · 타일 위아래", HORIZONTAL)
	repeat_mode_select.add_item("세로 · 타일 좌우", VERTICAL)
	repeat_mode_select.allow_reselect = true
	repeat_mode_select.custom_minimum_size.y = 40
	repeat_mode_select.item_selected.connect(_change_repeat_mode)
	column.add_child(repeat_mode_select)
	column.add_child(AppStyle.label("타일별 시작 방향", 13, AppStyle.MUTED))
	var cells := GridContainer.new()
	cells.columns = 2
	cells.add_theme_constant_override("h_separation", 12)
	cells.add_theme_constant_override("v_separation", 6)
	column.add_child(cells)
	var tile_names := ["1 좌상", "2 우상", "3 좌하", "4 우하"]
	for cell in 4:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 4)
		cells.add_child(row)
		row.add_child(AppStyle.label(tile_names[cell], 13))
		var direction := OptionButton.new()
		direction.add_item("왼쪽")
		direction.add_item("오른쪽")
		direction.allow_reselect = true
		direction.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		direction.custom_minimum_size.y = 36
		direction.item_selected.connect(_change_repeat_direction.bind(cell))
		row.add_child(direction)
		repeat_direction_selects.append(direction)
	var preview_row := HBoxContainer.new()
	column.add_child(preview_row)
	preview_row.add_child(AppStyle.label("미리보기", 13, AppStyle.MUTED))
	for hits in range(1, TouchChart.RepeatIndicators.MAX_LIGHTS + 1):
		repeat_length_select.add_item("1타" if hits == 1 else "%d연타" % hits, hits)
	repeat_length_select.select(2)
	repeat_length_select.allow_reselect = true
	repeat_length_select.custom_minimum_size.y = 36
	repeat_length_select.item_selected.connect(_change_repeat_length)
	preview_row.add_child(repeat_length_select)
	repeat_step_select.allow_reselect = true
	repeat_step_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repeat_step_select.custom_minimum_size.y = 36
	repeat_step_select.item_selected.connect(_choose_repeat_step)
	preview_row.add_child(repeat_step_select)
	column.add_child(repeat_effect_settings)
	_add_control(repeat_effect_settings, "repeat_travel_ms", "별 이동 시간", AppStyle.TEXT, GuiLayout.MIN_REPEAT_TRAVEL_MS, GuiLayout.MAX_REPEAT_TRAVEL_MS, 1, "ms")
	_add_control(repeat_effect_settings, "repeat_trail_percent", "별 꼬리 강도", AppStyle.TEXT, 0, 200, 1, "%")
	_add_control(repeat_effect_settings, "repeat_rim_percent", "테두리 반짝임", AppStyle.TEXT, 0, 200, 1, "%")
	repeat_effect_settings.add_child(_hint("빠른 연타에서는 다음 타가 보이도록 이동 시간이 짧아집니다."))


func _build_repeat_transport(parent: VBoxContainer) -> void:
	parent.add_child(repeat_transport)
	var row := HBoxContainer.new()
	repeat_transport.add_child(row)
	repeat_play_button = AppStyle.button("반복 재생", _toggle_repeat_playback)
	repeat_restart_button = AppStyle.button("처음부터", _restart_repeat)
	for button: Button in [repeat_play_button, repeat_restart_button]:
		button.custom_minimum_size.y = 36
		row.add_child(button)
	repeat_interval_select.add_item("8분음표", 8)
	repeat_interval_select.add_item("16분음표", 16)
	repeat_interval_select.tooltip_text = "미리보기 BPM에서의 타격 간격"
	repeat_interval_select.item_selected.connect(func(_index: int) -> void: _repeat_tempo_changed())
	row.add_child(repeat_interval_select)
	row.add_child(AppStyle.label("속도", 14))
	var speed_slider := HSlider.new()
	speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speed_slider.custom_minimum_size.x = 50
	for control: Range in [repeat_speed, speed_slider]:
		control.min_value = 0.05
		control.max_value = 4.0
		control.step = 0.01
		control.value = 1.0
	row.add_child(speed_slider)
	repeat_speed.suffix = "×"
	repeat_speed.custom_minimum_size.x = 92
	repeat_speed.tooltip_text = "미리보기 배속 · 0.05–4.00×"
	row.add_child(repeat_speed)
	repeat_speed.share(speed_slider)
	var timeline := HBoxContainer.new()
	repeat_transport.add_child(timeline)
	timeline.add_child(AppStyle.label("재생 위치", 13, AppStyle.MUTED))
	repeat_scrub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	repeat_scrub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	repeat_scrub.step = 1
	repeat_scrub.tooltip_text = "원하는 시점에서 일시정지 · 밀리초"
	repeat_scrub.value_changed.connect(_seek_repeat)
	timeline.add_child(repeat_scrub)
	repeat_time_label.custom_minimum_size.x = 75
	repeat_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	timeline.add_child(repeat_time_label)
	repeat_zoom.text = "타일 확대"
	repeat_zoom.toggle_mode = true
	repeat_zoom.toggled.connect(func(_pressed: bool) -> void: _layout_preview())
	timeline.add_child(repeat_zoom)
	preview_bpm.value_changed.connect(func(_value: float) -> void: _repeat_tempo_changed())


func _sync_repeat_controls() -> void:
	repeat_count_select.select(2 if layout.repeat_absorb_enabled else int(not layout.repeat_include_current))
	repeat_effect_settings.visible = layout.repeat_absorb_enabled
	repeat_mode_select.select(repeat_mode_select.get_item_index(layout.repeat_orientation))
	var horizontal := layout.repeat_orientation == HORIZONTAL
	for cell in 4:
		var direction := repeat_direction_selects[cell]
		direction.set_item_text(0, "왼쪽" if horizontal else "위")
		direction.set_item_text(1, "오른쪽" if horizontal else "아래")
		direction.select(int(layout.repeat_from_end(cell)))
	_sync_repeat_steps()


func _sync_repeat_steps() -> void:
	var hits := repeat_length_select.get_selected_id()
	var selected := clampi(repeat_step_select.selected, 0, hits - 1)
	repeat_step_select.item_count = hits
	for step in hits:
		var stars := TouchChart.RepeatIndicators.display_count(hits - step, layout.repeat_counts_include_current())
		var format := "%d타 시작 · 별 %d개" if layout.repeat_absorb_enabled else "%d타 · 별 %d개"
		repeat_step_select.set_item_text(step, format % [step + 1, stars])
	repeat_step_select.select(selected)


func _change_repeat_count(index: int) -> void:
	layout.repeat_absorb_enabled = index == 2
	if not layout.repeat_absorb_enabled:
		layout.repeat_include_current = index == 0
	_sync_repeat_controls()
	repeat_playing = layout.repeat_absorb_enabled
	_repeat_motion = repeat_playing
	repeat_time = _repeat_selected_time()
	_preview_repeat()
	_refresh_dirty()


func _change_repeat_length(_index: int) -> void:
	_sync_repeat_steps()
	repeat_time = 0.0 if repeat_playing else _repeat_selected_time()
	_preview_repeat()


func _change_repeat_mode(index: int) -> void:
	layout.repeat_orientation = repeat_mode_select.get_item_id(index)
	_sync_repeat_controls()
	_preview_repeat()
	_refresh_dirty()


func _change_repeat_direction(index: int, cell: int) -> void:
	layout.set_repeat_from_end(cell, index == 1)
	_repeat_cell = cell
	_preview_repeat()
	_refresh_dirty()


func _preview_repeat() -> void:
	player_preview.apply_gui_layout(layout)
	phase_select.select(REPEAT_PREVIEW_PHASE)
	_show_phase(REPEAT_PREVIEW_PHASE)


func _choose_repeat_step(_index: int) -> void:
	repeat_playing = false
	_repeat_motion = layout.repeat_absorb_enabled
	repeat_time = _repeat_selected_time()
	_preview_repeat()


func _repeat_spacing_beats() -> float:
	return 4.0 / repeat_interval_select.get_selected_id()


func _repeat_selected_time() -> float:
	return repeat_step_select.selected * _repeat_spacing_beats() * (60.0 / preview_bpm.value)


func _repeat_tempo_changed() -> void:
	if not repeat_transport.visible:
		return
	repeat_time = 0.0 if repeat_playing else _repeat_selected_time()
	_preview_repeat()


func _toggle_repeat_playback() -> void:
	_apply_repeat_speed()
	repeat_playing = not repeat_playing
	_repeat_motion = true
	_preview_repeat()


func _restart_repeat() -> void:
	_apply_repeat_speed()
	repeat_time = 0.0
	repeat_playing = true
	_repeat_motion = true
	_preview_repeat()


func _apply_repeat_speed() -> void:
	if repeat_speed.get_line_edit().has_focus():
		repeat_speed.apply()


func _seek_repeat(milliseconds: float) -> void:
	repeat_time = milliseconds / 1000.0
	repeat_playing = false
	if not _repeat_motion:
		_repeat_motion = true
		_preview_repeat()
	else:
		set_process(false)
		_render_repeat()


func _prepare_repeat_sample(length: int) -> void:
	var hits := repeat_length_select.get_selected_id()
	var notes := []
	for step in hits:
		notes.append({"cell": _repeat_cell, "beat": step * _repeat_spacing_beats(), "repeat_group": 1})
	var chart := {"bpm": preview_bpm.value, "offset_seconds": 0.0, "phrases": [
		{"show_beat": 0.0, "response_beat": length, "length_beats": length, "notes": notes}
	]}
	var session := RhythmSession.new(chart)
	player_preview.session = session
	player_preview.repeat_indicators.configure(session)
	var tail := maxf(0.45, layout.demo_glow_quarter_ms / 1000.0 + 0.15)
	repeat_scrub.set_block_signals(true)
	repeat_scrub.max_value = ceilf((session.demo_times[-1] + tail) * 1000.0)
	repeat_scrub.set_block_signals(false)
	repeat_time = minf(repeat_time, repeat_scrub.max_value / 1000.0)
	if _repeat_motion or layout.repeat_absorb_enabled:
		_repeat_motion = true
		_render_repeat()
	else:
		for cell in 4:
			player_preview.demo_pad.hold_preview_note(cell)
		player_preview.repeat_indicators.show_preview(hits - repeat_step_select.selected, length, hits)
		_update_repeat_transport()


func _render_repeat() -> void:
	player_preview._show_demo_at(repeat_time)
	var times := player_preview.session.demo_times
	repeat_step_select.select(maxi(0, times.bsearch(repeat_time, false) - 1))
	_update_repeat_transport()


func _update_repeat_transport() -> void:
	repeat_play_button.text = "일시정지" if repeat_playing else "반복 재생"
	repeat_scrub.set_value_no_signal(repeat_time * 1000.0)
	repeat_time_label.text = "%d ms" % roundi(repeat_time * 1000.0)
	if _repeat_motion:
		cue_beat_label.text = "%d번 타일 · %d / %d타" % [_repeat_cell + 1, repeat_step_select.selected + 1, repeat_length_select.get_selected_id()]
	else:
		cue_beat_label.text = repeat_step_select.get_item_text(repeat_step_select.selected)


func _build_song_settings() -> void:
	# Keep all five tabs visible at once, including the record controls.
	song_settings.custom_minimum_size.x = 330
	song_settings.add_theme_constant_override("separation", 14)
	song_settings.add_child(AppStyle.label("모든 곡에 적용", 14, AppStyle.MUTED))
	var content := StyleBoxEmpty.new()
	content.content_margin_top = 14
	song_sections.add_theme_stylebox_override("panel", content)
	var active := AppStyle.box(Color("263c47"), 8, AppStyle.MINT)
	var inactive := AppStyle.box(Color("192638"), 8, AppStyle.LINE)
	for style in [active, inactive]:
		style.content_margin_left = 6
		style.content_margin_right = 6
	song_sections.add_theme_stylebox_override("tab_selected", active)
	song_sections.add_theme_stylebox_override("tab_unselected", inactive)
	song_sections.add_theme_color_override("font_selected_color", AppStyle.MINT)
	song_settings.add_child(song_sections)
	var info := VBoxContainer.new()
	var plates := VBoxContainer.new()
	info.add_theme_constant_override("separation", 8)
	plates.add_theme_constant_override("separation", 8)
	for section in [info, plates, rank_settings, level_settings, record_settings]:
		song_sections.add_child(section)
	song_sections.set_tab_title(0, "곡 정보")
	song_sections.set_tab_title(1, "다이얼 네임판")
	song_sections.set_tab_title(2, "랭크")
	song_sections.set_tab_title(3, "난이도")
	song_sections.set_tab_title(4, "기록")
	_add_control(info, "song_shade_percent", "배경 암부 농도", AppStyle.TEXT, 0, 100, 1, "%")
	_add_control(info, "song_title_weight", "곡명 글자 두께", AppStyle.TEXT, 100, 900, 10, "")
	_add_control(info, "song_title_size_pt", "곡명 글자 크기", AppStyle.TEXT, GuiLayout.MIN_SONG_TITLE_PT, GuiLayout.MAX_SONG_TITLE_PT, 0.1, "pt")
	_add_control(info, "song_title_spacing", "곡명 자간", AppStyle.TEXT, -1, 6, 0.1, "px")
	_add_control(info, "song_rule_thickness_percent", "BPM 구분선 두께", AppStyle.TEXT, 25, 400, 5, "%")
	_add_control(plates, "dial_title_weight", "네임판 글자 두께", AppStyle.TEXT, 100, 900, 5, "")
	_add_control(plates, "dial_title_size_pt", "네임판 글자 크기", AppStyle.TEXT, GuiLayout.MIN_DIAL_TITLE_PT, GuiLayout.MAX_DIAL_TITLE_PT, 0.1, "pt")
	_add_control(plates, "dial_title_spacing", "네임판 자간", AppStyle.TEXT, -1, 6, 0.1, "px")
	_add_control(plates, "dial_title_zoom_percent", "중앙 확대율", AppStyle.TEXT, 0, GuiLayout.MAX_DIAL_TITLE_ZOOM_PERCENT, 1, "%")
	dial_preview_button = AppStyle.button("다음 곡 미리보기", title_preview.dial.move_selection.bind(1))
	dial_preview_button.focus_mode = Control.FOCUS_ALL
	dial_preview_button.tooltip_text = "누를 때마다 다음 곡이 중앙으로 한 칸 이동합니다."
	plates.add_child(dial_preview_button)
	_build_rank_settings()
	_build_level_settings()
	_build_record_settings()


func _build_record_settings() -> void:
	record_settings.add_theme_constant_override("separation", 6)
	var row := HBoxContainer.new()
	record_settings.add_child(row)
	record_variant.add_item("FULL COMBO", RhythmSession.Achievement.FULL_COMBO)
	record_variant.add_item("ALL PERFECT", RhythmSession.Achievement.ALL_PERFECT)
	record_variant.accessibility_name = "달성 문구 미리보기"
	record_variant.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	record_variant.custom_minimum_size.y = 40
	record_variant.item_selected.connect(func(_index: int) -> void: _preview_record())
	row.add_child(record_variant)
	var replay := AppStyle.button("다시 보기", title_preview.record_heading.restart)
	replay.focus_mode = Control.FOCUS_ALL
	row.add_child(replay)
	_add_control(record_settings, "song_achievement_seconds", "달성 문구 표시", AppStyle.TEXT,
			GuiLayout.MIN_RECORD_HOLD, GuiLayout.MAX_RECORD_HOLD, 0.1, "초")
	_add_control(record_settings, "song_best_record_seconds", "BEST RECORD 표시", AppStyle.TEXT,
			GuiLayout.MIN_RECORD_HOLD, GuiLayout.MAX_RECORD_HOLD, 0.1, "초")
	_add_control(record_settings, "song_record_fade_seconds", "문구 전환 시간", AppStyle.TEXT,
			0, GuiLayout.MAX_RECORD_FADE, 0.1, "초")
	_add_control(record_settings, "song_sweep_seconds", "반짝임 이동 시간", AppStyle.TEXT,
			GuiLayout.MIN_RECORD_HOLD, GuiLayout.MAX_RECORD_HOLD, 0.01, "초")
	record_settings.add_child(sweep_hint)
	record_settings.add_child(_hint("전환 시간은 양방향에 각각 적용됩니다."))
	record_settings.visibility_changed.connect(_preview_record)


func _preview_record() -> void:
	if record_settings.is_visible_in_tree():
		title_preview.preview_achievement = record_variant.get_selected_id() as RhythmSession.Achievement
		title_preview.preview_accuracy = 100.0 if title_preview.preview_achievement == RhythmSession.Achievement.ALL_PERFECT else 97.7
	else:
		title_preview.preview_achievement = RhythmSession.Achievement.NONE
		title_preview.preview_accuracy = _rank_preview_accuracy


func _build_level_settings() -> void:
	level_settings.add_theme_constant_override("separation", 12)
	_add_control(level_settings, "dial_level_scale_percent", "난이도 숫자 크기", AppStyle.TEXT,
			GuiLayout.MIN_DIAL_LEVEL_SCALE, GuiLayout.MAX_DIAL_LEVEL_SCALE, 1, "%")
	level_settings.add_child(_hint("숫자가 마름모를 벗어나면 자동으로 줄어듭니다."))
	level_settings.add_child(AppStyle.label("숫자 미리보기", 14, AppStyle.MUTED))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	level_settings.add_child(row)
	for level: int in [0, 7, 12, 888]:
		var choice := AppStyle.button("곡 레벨" if level == 0 else str(level), func() -> void:
			title_preview.dial.preview_level = level
		)
		choice.focus_mode = FOCUS_ALL
		choice.toggle_mode = true
		choice.button_group = level_choices
		choice.button_pressed = level == 0
		choice.size_flags_horizontal = SIZE_EXPAND_FILL
		choice.custom_minimum_size.y = 40
		choice.add_theme_stylebox_override("pressed", AppStyle.box(Color("19323d"), 8, AppStyle.MINT))
		choice.add_theme_color_override("font_pressed_color", AppStyle.MINT)
		row.add_child(choice)
		if level == 0:
			level_settings.hidden.connect(func() -> void:
				choice.button_pressed = true
				title_preview.dial.preview_level = 0
			)


func _build_rank_settings() -> void:
	rank_settings.add_theme_constant_override("separation", 10)
	_add_control(rank_settings, "song_rank_scale_percent", "랭크 크기", AppStyle.TEXT,
			GuiLayout.MIN_SONG_RANK_SCALE, GuiLayout.MAX_SONG_RANK_SCALE, 1, "%")
	rank_settings.add_child(AppStyle.label("정확도별 랭크 미리보기", 14, AppStyle.MUTED))
	var upper := 100
	for rank: String in FrontMenu.BestRecords.RANK_MINIMUMS:
		var lower: int = FrontMenu.BestRecords.RANK_MINIMUMS[rank]
		var caption := "%d%% 이상" % lower
		if rank == "D":
			caption = "%d%% 미만" % upper
		elif rank != "S":
			caption += "  ·  %d%% 미만" % upper
		var choice := Button.new()
		choice.text = caption
		choice.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		choice.accessibility_name = rank + "  " + caption
		choice.custom_minimum_size.y = 44
		choice.toggle_mode = true
		choice.button_group = rank_choices
		choice.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		choice.add_theme_stylebox_override("pressed", AppStyle.box(Color("19323d"), 8, AppStyle.MINT))
		choice.add_theme_color_override("font_pressed_color", AppStyle.MINT)
		var art := preload("res://scripts/ui/result_art.gd").new()
		choice.add_child(art)
		art.size = Vector2(32, 32)
		art.position = Vector2(12, 6)
		# S and A follow the current palette, including unsaved color edits.
		rank_settings.visibility_changed.connect(func() -> void:
			if rank_settings.is_visible_in_tree():
				art.set_select_grade(rank, layout.rank_color(rank))
		)
		var sample := 100.0 if rank == "S" else (lower + upper) * 0.5
		choice.pressed.connect(func() -> void:
			_rank_preview_accuracy = sample
			title_preview.preview_accuracy = sample
		)
		choice.button_pressed = rank == "S"
		rank_settings.add_child(choice)
		upper = lower
	title_preview.preview_accuracy = 100.0


func _song_preview_input(event: InputEvent) -> void:
	if not song_settings.visible or not event is InputEventMouse:
		return
	var point: Vector2 = preview_frame.get_transform().affine_inverse() * event.position
	var dial := title_preview.dial
	var local := dial.get_global_transform_with_canvas().affine_inverse() * point
	var over_level := dial.is_diamond_at(local)
	var art := title_preview.rank_art
	var over_rank := art.is_visible_in_tree() and art.get_global_rect().grow(7.0 / preview_frame.scale.x).has_point(point)
	var heading := title_preview.record_heading
	var over_heading := heading.is_visible_in_tree() and heading.get_global_rect().has_point(point)
	preview_area.mouse_default_cursor_shape = CURSOR_POINTING_HAND if over_level or over_rank or over_heading else CURSOR_ARROW
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT or not event.pressed:
		return
	if over_level:
		song_sections.current_tab = level_settings.get_index()
		size_sliders.dial_level_scale_percent.grab_focus()
		preview_area.accept_event()
	elif over_rank:
		song_sections.current_tab = rank_settings.get_index()
		size_sliders.song_rank_scale_percent.grab_focus()
		preview_area.accept_event()
	elif over_heading:
		song_sections.current_tab = record_settings.get_index()
		size_sliders.song_achievement_seconds.grab_focus()
		preview_area.accept_event()


func _build_pause_settings() -> void:
	pause_settings.add_theme_constant_override("separation", 12)
	pause_settings.add_child(AppStyle.label("편집할 요소", 16))
	pause_part.add_item("요소 선택")
	pause_part.set_item_disabled(0, true)
	for part: StringName in pause_canvas.PART_NAMES:
		pause_part.add_item(pause_canvas.PART_NAMES[part])
		pause_part.set_item_metadata(pause_part.item_count - 1, part)
	pause_part.custom_minimum_size.y = 42
	pause_part.accessibility_name = "편집할 일시정지 요소"
	pause_part.item_selected.connect(func(index: int) -> void: pause_canvas.select(pause_part.get_item_metadata(index)))
	pause_settings.add_child(pause_part)
	pause_settings.add_child(_hint("미리보기에서 문양이나 글씨를 클릭한 뒤 드래그해 위치를 옮기세요."))
	pause_details.add_theme_constant_override("separation", 10)
	pause_settings.add_child(pause_details)
	var row := HBoxContainer.new()
	pause_details.add_child(row)
	var caption := AppStyle.label("크기", 16)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	row.add_child(pause_percent)
	pause_scale_slider.custom_minimum_size.y = 36
	pause_scale_slider.min_value = GuiLayout.MIN_PAUSE_SCALE
	pause_scale_slider.max_value = GuiLayout.MAX_PAUSE_SCALE
	pause_scale_slider.step = 1
	pause_scale_slider.scrollable = false
	pause_scale_slider.accessibility_name = "선택한 요소 크기"
	pause_scale_slider.value_changed.connect(pause_canvas.resize_selected)
	pause_details.add_child(pause_scale_slider)
	pause_reset = AppStyle.button("선택한 요소 기본값", pause_canvas.reset_selected)
	pause_reset.custom_minimum_size.y = 38
	pause_details.add_child(pause_reset)
	pause_canvas.selection_changed.connect(_sync_pause_details)
	pause_canvas.edited.connect(_sync_pause_details)
	pause_canvas.edited.connect(_refresh_dirty)


func _sync_pause_details() -> void:
	var selected := pause_canvas.selected
	pause_details.visible = not selected.is_empty()
	pause_part.select(pause_canvas.PART_NAMES.keys().find(selected) + 1)
	if pause_details.visible:
		var percent := layout.pause_scale(selected)
		pause_scale_slider.set_value_no_signal(percent)
		pause_percent.text = "%d%%" % roundi(percent)
		pause_reset.disabled = is_equal_approx(percent, 100.0) and layout.pause_offset(selected).is_zero_approx()


func _build_transition_settings() -> void:
	_add_control(transition_settings, "warning_size", "느낌표 크기", AppStyle.TEXT, 24, 64, 1, "px")
	_add_control(transition_settings, "warning_flicker_beats", "깜빡임 길이", AppStyle.TEXT, 0, 1, 0.05, "박")
	_add_control(transition_settings, "warning_flicker_percent", "깜빡임 강도", AppStyle.TEXT, 0, 100, 1, "%")
	_add_control(transition_settings, "warning_gap_beats", "시범 전 소등 간격", AppStyle.TEXT, 0, TransitionWarning.LEAD_BEATS, 0.05, "박")
	transition_settings.add_child(HSeparator.new())
	var label := AppStyle.label("미리보기 BPM", 14)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tempo_row.add_child(label)
	preview_bpm.min_value = 30
	preview_bpm.max_value = 300
	preview_bpm.value = 120
	preview_bpm.custom_minimum_size = Vector2(116, 38)
	tempo_row.add_child(preview_bpm)
	preview_play_button = AppStyle.button("재생", _start_transition_preview)
	transition_settings.add_child(preview_play_button)
	transition_settings.add_child(preview_beat_label)


func _add_control(parent: VBoxContainer, key: String, caption: String, accent: Color, minimum: float, maximum: float, increment: float, unit: String) -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3 if parent == record_settings else 8)
	parent.add_child(column)
	var row := HBoxContainer.new()
	column.add_child(row)
	var label := AppStyle.label(caption, 16, accent)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = minimum
	spin.max_value = maximum
	spin.step = increment
	spin.suffix = unit
	spin.custom_minimum_size = Vector2(120, 40)
	row.add_child(spin)
	var slider := HSlider.new()
	# Keep wheel scrolling through the inspector from editing values on the way.
	if song_settings.is_ancestor_of(parent) or parent == game_settings or game_settings.is_ancestor_of(parent):
		slider.scrollable = false
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = increment
	slider.custom_minimum_size.y = 32
	column.add_child(slider)
	size_sliders[key] = slider
	size_spins[key] = spin
	spin.value_changed.connect(_change_setting.bind(key))
	var entry := spin.get_line_edit()
	entry.text_changed.connect(func(draft: String) -> void:
		var number := draft.strip_edges().replace(",", ".")
		_refresh_dirty(not number.is_valid_float() or not is_equal_approx(number.to_float(), spin.value))
	)
	entry.focus_exited.connect(_refresh_dirty, CONNECT_DEFERRED)
	entry.text_submitted.connect(func(_text: String) -> void: _refresh_dirty.call_deferred())
	slider.value_changed.connect(_change_setting.bind(key))


func _build_preview() -> void:
	preview_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_area.add_child(preview_frame)
	preview_viewport.size = PREVIEW_SIZES[0]
	preview_viewport.gui_disable_input = true
	preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	preview_frame.add_child(preview_viewport)
	player_preview.preview_mode = true
	player_preview.gui_layout_path = layout_path
	preview_viewport.add_child(player_preview)
	player_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	player_preview.apply_gui_layout(layout)
	player_preview.demo_pad.item_rect_changed.connect(_layout_preview)
	player_preview.hud.score_label.text = "024000"
	player_preview.hud.combo_label.text = "24"
	player_preview.progress.value = 42
	title_preview.gui_layout_path = layout_path
	title_preview.title_music_enabled = false
	title_preview.song_preview_enabled = false
	preview_viewport.add_child(title_preview)
	title_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title_preview.set_process_unhandled_key_input(false)
	for song in title_preview.tracks:
		preview_song.add_item(str(song.title))
	preview_song.select(title_preview.dial.selected)
	title_preview.dial.selection_changed.connect(preview_song.select)
	preview_song.disabled = title_preview.tracks.is_empty()
	dial_preview_button.disabled = title_preview.tracks.size() < 2
	pause_canvas.sheet = player_preview.pause_sheet
	pause_canvas.frame = preview_frame
	pause_canvas.layout = layout
	preview_area.add_child(pause_canvas)
	pause_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	player_preview.pause_sheet.item_rect_changed.connect(pause_canvas.queue_redraw)
	result_preview.hide()
	preview_viewport.add_child(result_preview)
	result_preview.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	result_preview.set_process_input(false)
	result_canvas.screen = result_preview
	result_canvas.frame = preview_frame
	result_canvas.layout = layout
	preview_area.add_child(result_canvas)
	result_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	result_preview.resized.connect(result_canvas.prune_selection)
	_layout_preview()


func _layout_preview() -> void:
	if not is_instance_valid(player_preview) or not player_preview.is_node_ready():
		return
	var dimensions: Vector2i = PREVIEW_SIZES[size_select.selected]
	preview_viewport.size = dimensions
	preview_frame.size = Vector2(dimensions)
	var bounds := Rect2(Vector2.ZERO, Vector2(dimensions))
	if repeat_zoom.button_pressed:
		var pad := player_preview.demo_pad
		var margin := pad.cell_rect(0).size.x * 0.4
		bounds = pad.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, pad.size).grow(margin)
	var factor := maxf(0.01, minf(preview_area.size.x / bounds.size.x, preview_area.size.y / bounds.size.y))
	preview_frame.scale = Vector2.ONE * factor
	preview_frame.position = preview_area.size * 0.5 - bounds.get_center() * factor
	pause_canvas.queue_redraw()
	result_canvas.queue_redraw()


func _show_screen(index: int) -> void:
	preview_area.mouse_default_cursor_shape = CURSOR_ARROW
	repeat_playing = false
	repeat_transport.hide()
	repeat_zoom.button_pressed = false
	game_settings.visible = index == Screen.GAME
	title_settings.visible = index == Screen.TITLE
	transition_settings.visible = index == Screen.TRANSITION
	song_settings.visible = index == Screen.SONG_SELECT
	pause_settings.visible = index == Screen.PAUSE
	pause_canvas.visible = pause_settings.visible
	result_settings.visible = index == Screen.RESULT
	result_canvas.visible = result_settings.visible
	result_preview.visible = result_settings.visible
	result_variant.visible = result_settings.visible
	preview_song.visible = song_settings.visible
	cue_beat_label.visible = game_settings.visible
	phase_select.visible = game_settings.visible
	direction_select.visible = transition_settings.visible
	tempo_row.visible = game_settings.visible or transition_settings.visible
	player_preview.visible = tempo_row.visible or pause_settings.visible
	title_preview.visible = title_settings.visible or song_settings.visible
	if song_settings.visible:
		title_preview.apply_song_layout(layout)
		title_preview.show_library(false)
	elif title_preview.screen == "songs":
		title_preview.show_title(false)
	if game_settings.visible:
		player_preview.timing_readout.show_judgment("PERFECT", 40.0, false)
	else:
		player_preview.timing_readout.clear()
	preview_beat = 0.0
	set_process(game_settings.visible)
	player_preview.set_pause_preview(pause_settings.visible)
	if result_settings.visible:
		if result_preview.song_label.text.is_empty():
			_show_result_preview()
		else:
			result_preview.apply_gui_layout(layout)
		result_settings.sync()
		return
	if pause_settings.visible:
		_sync_pause_details()
		return
	if transition_settings.visible:
		_prepare_transition_preview()
	else:
		player_preview.session = null
		player_preview.transition_warning.hide()
		player_preview.demo_pad.clear()
		_show_palette()


func _show_result_preview() -> void:
	var sample_title := "First Echo"
	var cover_path := SongLibrary.DEFAULT_COVER
	var chart_path := TouchChart.SAMPLE
	for track in title_preview.tracks:
		if track.cover_path != SongLibrary.DEFAULT_COVER:
			sample_title = track.title
			cover_path = track.cover_path
			var chart: Dictionary = track.charts.back()
			if chart.get("notes", 0) > 0:
				chart_path = chart.path
			if track.charts.size() > 1:
				break
	var source := TouchChart.read(chart_path)
	if not str(source.error).is_empty():
		source = TouchChart.read(TouchChart.SAMPLE)
	var sample := RhythmSession.new(source.chart)
	sample.resolved = sample.notes.size()
	var misses := int(result_variant.selected == RhythmSession.Achievement.NONE)
	var good := 0 if result_variant.selected == RhythmSession.Achievement.ALL_PERFECT else mini(6, sample.resolved - misses)
	var ok := int(good > 0 and sample.resolved > good + misses)
	var perfect := sample.resolved - good - ok - misses
	sample.counts = {"PERFECT": perfect, "GOOD": good, "OK": ok, "MISS": misses}
	sample.score = perfect * 1000 + good * 700 + ok * 400
	sample.max_combo = sample.resolved if misses == 0 else roundi(sample.resolved * 0.69)
	result_preview.present(sample_title, 2, cover_path, sample, layout, false, false)
	result_canvas.prune_selection()


func _select_phase(index: int) -> void:
	repeat_playing = index == REPEAT_PREVIEW_PHASE
	_repeat_motion = repeat_playing
	repeat_time = 0.0
	_show_phase(index)


func _show_phase(index: int) -> void:
	var length := beat_select.get_selected_id()
	repeat_transport.visible = game_settings.visible and index == REPEAT_PREVIEW_PHASE
	if not repeat_transport.visible:
		repeat_zoom.button_pressed = false
	if game_settings.visible:
		set_process(index != REPEAT_PREVIEW_PHASE or repeat_playing)
	cue_preview = RhythmSession.new({"phrases": [
		{"show_beat": 0, "response_beat": length, "length_beats": length, "notes": []},
		{"show_beat": length * 2, "response_beat": length * 3, "length_beats": length, "notes": []}
	]})
	player_preview.demo_pad.clear()
	player_preview.repeat_indicators.clear()
	player_preview.apply_phase_colors("response" if index == 1 else "demo", length)
	if index == 0:
		player_preview.demo_pad.hold_preview_note(1)
	elif index == REPEAT_PREVIEW_PHASE and game_settings.visible:
		player_preview.decor.clear_beat()
		_prepare_repeat_sample(length)


func _prepare_transition_preview() -> void:
	player_preview.decor.clear_beat()
	set_process(false)
	preview_play_button.disabled = false
	preview_beat_label.text = "재생 대기"
	preview_beat = 0.0
	player_preview.session = null
	player_preview.transition_warning.hide()
	player_preview.demo_pad.clear()
	player_preview.repeat_indicators.clear()
	var current: int = TRANSITIONS[direction_select.selected].x
	player_preview.apply_phase_colors("demo" if current == 1 else "response", current)


func _start_transition_preview() -> void:
	if not transition_settings.visible:
		return
	for spin in size_spins.values():
		if spin.get_line_edit().has_focus():
			spin.apply()
	if preview_bpm.get_line_edit().has_focus():
		preview_bpm.apply()
	var direction: Vector2i = TRANSITIONS[direction_select.selected]
	var current := direction.x
	var upcoming := direction.y
	var boundary := current * 2
	var example := {"bpm": preview_bpm.value, "offset_seconds": 0.0, "phrases": [
		{"show_beat": 0, "response_beat": current, "length_beats": current, "notes": [{"beat": 0, "cell": 0}]},
		{"show_beat": boundary, "response_beat": boundary + upcoming, "length_beats": upcoming, "notes": [{"beat": 0, "cell": 0}]}
	]}
	player_preview.session = RhythmSession.new(example)
	player_preview.repeat_indicators.configure(player_preview.session)
	player_preview._set_phase("wait")
	preview_start_beat = boundary - TransitionWarning.LEAD_BEATS
	preview_beat = 0.0
	player_preview.demo_pad.clear()
	preview_play_button.disabled = true
	set_process(true)
	_render_transition()


func _process(delta: float) -> void:
	if game_settings.visible:
		if phase_select.selected == REPEAT_PREVIEW_PHASE:
			if repeat_playing:
				repeat_time = fposmod(repeat_time + delta * repeat_speed.value, repeat_scrub.max_value / 1000.0)
				_render_repeat()
			return
		preview_beat += delta * preview_bpm.value / 60.0
		var length := beat_select.get_selected_id()
		var elapsed := fposmod(preview_beat, length)
		var start := length if phase_select.selected == 1 else length * 2
		cue_beat_label.text = "%s까지 %d박" % ["시범" if phase_select.selected == 1 else "플레이", ceili(length - elapsed)]
		player_preview.decor.show_transition_cue(cue_preview.diamond_cue_at(start + elapsed))
		return
	var end_beat := TransitionWarning.LEAD_BEATS + 1.0
	preview_beat = minf(preview_beat + delta * preview_bpm.value / 60.0, end_beat)
	_render_transition()
	if preview_beat >= end_beat:
		set_process(false)
		preview_play_button.disabled = false
		preview_beat_label.text = "재생 완료"


func _render_transition() -> void:
	# Hold the last demo frame when the upcoming one-beat phrase ends here.
	var display_beat := minf(preview_beat, TransitionWarning.LEAD_BEATS + 1.0 - 0.000001)
	var time := TouchChart.beat_to_seconds(player_preview.session.chart, preview_start_beat + display_beat)
	player_preview._update_phase(time)
	player_preview._show_demo_at(time)
	var demo := player_preview.demo_pad.emphasis
	var left := ceili(TransitionWarning.LEAD_BEATS - preview_beat)
	var phase := "시범" if demo else "플레이"
	preview_beat_label.text = "%s · 다음 시범까지 %d박" % [phase, left] if left > 0 else "다음 시범 시작"


func _change_setting(value: Variant, key: String) -> void:
	layout.set(key, value)
	_sync_controls()
	if key.begins_with("repeat_"):
		if not repeat_transport.visible:
			repeat_playing = true
			_repeat_motion = true
			repeat_time = 0.0
		_preview_repeat()
	elif song_settings.visible:
		title_preview.apply_song_layout(layout)
	elif title_settings.visible:
		title_preview.apply_title_layout(layout)
	else:
		player_preview.apply_gui_layout(layout)
	_refresh_dirty()


func _change_fade_points(points: PackedVector2Array) -> void:
	layout.diamond_fade_points = points
	player_preview.apply_gui_layout(layout)
	_refresh_dirty()


func _sync_controls() -> void:
	_sync_repeat_controls()
	if layout.song_sweep_seconds > layout.song_achievement_seconds:
		sweep_hint.text = "표시 시간에 맞춰 %.1f초 동안 반짝입니다." % layout.song_achievement_seconds
	else:
		sweep_hint.text = "반짝임이 왼쪽에서 오른쪽으로 한 번 지나갑니다."
	sky_quality.select(clampi(layout.title_sky_quality, 0, 3))
	fade_graph.configure(layout.fade_points(), RhythmSession.DIAMOND_LEAD_BEATS)
	for key in size_spins:
		var value := float(layout.get(key))
		size_sliders[key].set_value_no_signal(value)
		size_spins[key].set_value_no_signal(value)


func _values() -> Dictionary:
	var values := {"diamond_fade_points": layout.fade_points().duplicate(), "title_sky_quality": layout.title_sky_quality}
	values.result_offsets = layout.result_offsets.duplicate()
	values.result_sizes = layout.result_sizes.duplicate()
	values.result_rank_reflection = layout.result_rank_reflection
	for part: StringName in GuiLayout.PAUSE_PARTS:
		values[part] = [layout.pause_offset(part), layout.pause_scale(part)]
	for key in REPEAT_LAYOUT_KEYS:
		values[key] = layout.get(key)
	for key in size_spins:
		values[key] = layout.get(key)
	for key in GuiLayout.BEAT_COLORS.values():
		values[key] = layout.get(key)
	return values


func _refresh_dirty(pending_number := false) -> void:
	unsaved = pending_number or _values() != saved_values
	save_button.disabled = not unsaved
	status.text = "● 저장하지 않은 변경 · 저장하면 게임에 적용됩니다." if unsaved else "저장된 레이아웃"
	status.add_theme_color_override("font_color", GameGrid.VIOLET if unsaved else AppStyle.MUTED)


func _save() -> void:
	if result_settings.visible and result_settings.size_spin.get_line_edit().has_focus():
		result_settings.size_spin.apply()
	for spin in size_spins.values():
		if spin.get_line_edit().has_focus():
			spin.apply()
	var error := ResourceSaver.save(layout, layout_path)
	if error != OK:
		status.text = "저장 실패: " + error_string(error)
		status.add_theme_color_override("font_color", AppStyle.RED)
		return
	saved_values = _values()
	_refresh_dirty()
	status.text = "저장됨 · 채보 플레이테스트에 바로 적용됩니다. 게임 창은 돌아가면 갱신됩니다."


func _reset() -> void:
	for spin in size_spins.values():
		spin.get_line_edit().release_focus()
	var defaults := GuiLayout.new()
	if title_settings.visible:
		layout.title_sky_quality = defaults.title_sky_quality
	var section: Control = [game_settings, title_settings, transition_settings, song_settings, pause_settings, result_settings][screen_select.selected]
	if result_settings.visible:
		result_settings.size_spin.get_line_edit().release_focus()
		layout.result_offsets.clear()
		layout.result_sizes.clear()
		layout.result_rank_reflection = true
		result_canvas.refresh()
		return
	if pause_settings.visible:
		for part: StringName in GuiLayout.PAUSE_PARTS:
			layout.set_pause_offset(part, Vector2.ZERO)
			layout.set_pause_scale(part, 100.0)
		pause_canvas.queue_redraw()
		_sync_pause_details()
	if song_settings.visible:
		section = song_sections.get_current_tab_control()
	for key: String in size_spins:
		if section.is_ancestor_of(size_spins[key]):
			layout.set(key, defaults.get(key))
	if game_settings.visible:
		for key in REPEAT_LAYOUT_KEYS:
			layout.set(key, defaults.get(key))
		layout.diamond_fade_points = defaults.fade_points()
		for key in GuiLayout.BEAT_COLORS.values():
			layout.set(key, defaults.get(key))
	_sync_controls()
	if game_settings.visible:
		_show_palette()
	if song_settings.visible:
		title_preview.apply_song_layout(layout)
	elif title_settings.visible:
		title_preview.apply_title_layout(layout)
	else:
		player_preview.apply_gui_layout(layout)
	_refresh_dirty()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and get_viewport().gui_get_focus_owner() is LineEdit:
		var spin := result_settings.size_spin
		if spin.get_line_edit().has_focus():
			# SpinBox applies the draft on focus loss, even when Esc caused it.
			spin.get_line_edit().text = str(int(spin.value))
			result_canvas.grab_focus()
			get_viewport().set_input_as_handled()
		_refresh_dirty.call_deferred()
	if event is InputEventKey and event.pressed and not event.echo and event.is_command_or_control_pressed() and event.keycode == KEY_S:
		_save()
		get_viewport().set_input_as_handled()
