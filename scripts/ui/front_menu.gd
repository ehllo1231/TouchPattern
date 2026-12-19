class_name FrontMenu
extends Control

signal play_requested(chart_path: String)

const DESIGN_SIZE := Vector2(540, 960)
const HEADER_TOP_PADDING := 19.0
const BACKDROP_SHADER = preload("res://scripts/ui/game_backdrop.gdshader")
const COVER_SHADER = preload("res://scripts/ui/song_cover.gdshader")

const BestRecords = preload("res://scripts/core/best_records.gd")
const Difficulty = preload("res://scripts/ui/chart_difficulty.gd")
const Store = preload("res://scripts/store/rinner_store.gd")
const UpgradeSheet = preload("res://scripts/ui/upgrade_sheet.gd")

var store: Store
var upgrade: UpgradeSheet
var brand: Label
var _android_back_until := 0

var records_directory := BestRecords.DIRECTORY
var preview_achievement := RhythmSession.Achievement.NONE
var preview_accuracy := -1.0:
	set(value):
		preview_accuracy = value
		if selected_track >= 0 and selected_chart >= 0:
			_show_record(tracks[selected_track].charts[selected_chart])
var record_score: Label
var record_rank := ""
var rank_slot := Control.new()
var rank_art := preload("res://scripts/ui/result_art.gd").new()
var empty_rank: Label
var record_accuracy: Label
var initial_chart := ""
var songs_root := SongLibrary.ROOT
var screen := "title"
var tracks: Array[Dictionary] = []
var dial := preload("res://scripts/ui/song_dial.gd").new()
var song_info := Control.new()
var song_title_label: Label
var _title_units := 1
var song_metadata := HBoxContainer.new()
var bpm_value: Label
var bpm_unit: Label
var meta_dot: Label
var duration_label: Label
var difficulty_dot: Label
var difficulty_label: Label
var long_level_label: Label
var song_status: Label
var song_rule := ColorRect.new()
var best_record := VBoxContainer.new()
var record_heading := preload("res://scripts/ui/record_heading.gd").new()
var record_values := VBoxContainer.new()
var _layout: GuiLayout
var _info_theme := Theme.new()
var _compact_info_type := false
var cover_layer := Control.new()
var cover := TextureRect.new()
var previous_cover := TextureRect.new()
var stage := Control.new()
var title_view := Control.new()
var library_view := Control.new()
var library_header := ColorRect.new()
var title_touch := Button.new()
var back_button := Button.new()
var gui_layout_path := GuiLayout.PATH
var title_material := ShaderMaterial.new()
var title_art := TextureRect.new()
var title_music := AudioStreamPlayer.new()
var song_preview := preload("res://scripts/ui/song_preview.gd").new()
var title_music_enabled := true
var song_preview_enabled := true
var _sky_intro: Tween
var _sky_intro_seconds := 9.0
var start_in_library := false
var return_chart_path := ""
var return_difficulty := Difficulty.EASY
var selected_track := -1
var selected_chart := -1
var _settled_song := -1
var _preview_dwell := Timer.new()
var _switching := false
var _transition: Tween
var _cover_fade: Tween
var _cover_dwell := Timer.new()
var _next_cover_path := ""
var _cover_path := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := ColorRect.new()
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader_material := ShaderMaterial.new()
	shader_material.shader = BACKDROP_SHADER
	background.material = shader_material
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_cover_layer()
	stage.name = "FrontStage"
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	for view in [title_view, library_view]:
		view.size = DESIGN_SIZE
		view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage.add_child(view)
	if initial_chart.is_empty():
		tracks = SongLibrary.tracks(songs_root)
	else:
		var entry := SongLibrary.track(initial_chart)
		var charts: Array[Dictionary] = [entry.duplicate()]
		entry["charts"] = charts
		tracks.append(entry)
	_layout = GuiLayout.read(gui_layout_path)
	_build_title()
	add_child(song_preview)
	_preview_dwell.one_shot = true
	_preview_dwell.wait_time = 0.5
	_preview_dwell.timeout.connect(_play_settled_preview)
	add_child(_preview_dwell)
	_build_library()
	library_view.hide()
	# The title's entire viewport is a touch target, including tall/wide margins.
	_flat_button(title_touch)
	add_child(title_touch)
	title_touch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title_touch.accessibility_name = "RINNER · 곡 선택으로"
	title_touch.pressed.connect(show_library)
	if store:
		upgrade = UpgradeSheet.new()
		upgrade.store = store
		upgrade.total = tracks.size()
		add_child(upgrade)
		upgrade.dismissed.connect(_resume_selection)
		store.changed.connect(_update_access)
		_update_access()
	resized.connect(_layout_ui)
	get_viewport().size_changed.connect(_layout_ui)
	_layout_ui()
	if start_in_library:
		show_library(false)
	else:
		replay_sky_intro()
		if title_music_enabled:
			title_music.play()


func _build_title() -> void:
	title_art.texture = preload("res://assets/ui/title_screen.png")
	title_material.shader = preload("res://scripts/ui/title_neon.gdshader")
	title_material.set_shader_parameter("nebula_columns", preload("res://assets/ui/title_volume.png"))
	title_material.set_shader_parameter("lens_glare", preload("res://assets/ui/title_glare.png"))
	title_art.material = title_material
	apply_title_layout(_layout)
	title_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title_art.stretch_mode = TextureRect.STRETCH_SCALE
	title_art.texture_repeat = CanvasItem.TEXTURE_REPEAT_DISABLED
	title_art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	title_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_view.add_child(title_art)
	if title_music_enabled:
		title_music.stream = preload("res://assets/audio/title_theme.mp3")
	add_child(title_music)


func apply_title_layout(layout: GuiLayout) -> void:
	title_material.set_shader_parameter("glow_scale", clampf(layout.title_glow_percent, 0, 200) / 100.0)
	title_material.set_shader_parameter("frame_scale", clampf(layout.title_frame_percent, 40, 200) / 100.0)
	title_material.set_shader_parameter("marker_scale", clampf(layout.title_marker_percent, 40, 200) / 100.0)
	title_material.set_shader_parameter("tile_outline_scale", clampf(layout.title_tile_outline_percent, 40, 200) / 100.0)
	title_material.set_shader_parameter("nebula_brightness", clampf(layout.title_nebula_percent, 0, 200) / 100.0)
	title_material.set_shader_parameter("star_brightness", clampf(layout.title_stars_percent, 0, 200) / 100.0)
	title_material.set_shader_parameter("star_core_scale", clampf(layout.title_star_core_percent, 50, 150) / 100.0)
	title_material.set_shader_parameter("star_halo_scale", clampf(layout.title_star_halo_percent, 50, 200) / 100.0)
	title_material.set_shader_parameter("breath_depth", clampf(layout.title_breath_percent, 0, 40) / 100.0)
	title_material.set_shader_parameter("sky_quality", clampi(layout.title_sky_quality, 0, 3))
	title_material.set_shader_parameter("bloom_strength", clampf(layout.title_bloom_percent, 0, 200) / 100.0)
	_sky_intro_seconds = clampf(layout.title_reveal_seconds, 0, 30)


func replay_sky_intro() -> void:
	if _sky_intro:
		_sky_intro.kill()
	if _sky_intro_seconds <= 0.0:
		title_material.set_shader_parameter("sky_reveal", 1.0)
		return
	title_material.set_shader_parameter("sky_reveal", 0.0)
	_sky_intro = create_tween()
	_sky_intro.tween_property(title_material, "shader_parameter/sky_reveal", 1.0, _sky_intro_seconds)


func apply_song_layout(layout: GuiLayout) -> void:
	_layout = layout
	for image: TextureRect in [previous_cover, cover]:
		image.material.set_shader_parameter("shade_strength", layout.song_shade_percent / 100.0)
	record_heading.apply_layout(layout)
	dial.apply_nameplate_layout(layout)
	_title_units = GuiLayout.font_layout_units(layout.song_title_size_pt, layout.song_title_spacing)
	var spacing := roundi(layout.song_title_spacing * _title_units)
	song_title_label.scale = Vector2.ONE / _title_units
	song_title_label.add_theme_constant_override("shadow_offset_y", _title_units)
	song_title_label.add_theme_constant_override("shadow_outline_size", _title_units)
	song_title_label.add_theme_font_override("font", AppStyle.display_font(layout.song_title_weight, spacing))
	song_rule.material.set_shader_parameter("stroke_scale", layout.song_rule_thickness_percent / 100.0)
	_refresh_song_title()
	_refresh_rank()


func _reload_layout() -> void:
	var saved := GuiLayout.read(gui_layout_path)
	apply_title_layout(saved)
	apply_song_layout(saved)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready() and title_music_enabled:
		_reload_layout()


func _build_library() -> void:
	library_view.theme = _info_theme
	_build_back(library_view, back_button)
	back_button.tooltip_text = "타이틀로"
	back_button.accessibility_name = "타이틀로 돌아가기"
	_build_library_header()
	_build_song_info()
	_build_best_record()
	apply_song_layout(_layout)
	_set_info_type(false)
	library_view.add_child(dial)
	dial.position = Vector2(0, 535)
	dial.size = Vector2(525, 350)
	var titles := PackedStringArray()
	var restore_index := 0
	var restore_chart := -1
	for index in tracks.size():
		titles.append(str(tracks[index].title))
		if not return_chart_path.is_empty() and tracks[index].get("directory") == return_chart_path.get_base_dir():
			restore_index = index
			var charts: Array = tracks[index].charts
			for chart in charts.size():
				if charts[chart].path == return_chart_path and str(charts[chart].error).is_empty():
					restore_chart = chart
					break
	dial.set_titles(titles, tracks, return_difficulty)
	if restore_chart >= 0:
		dial.select_chart(restore_index, restore_chart, false)
	elif not titles.is_empty():
		dial.select_index(restore_index, false)
	dial.selection_changed.connect(_show_song_details)
	dial.chart_changed.connect(_show_song_details)
	dial.dragged_off_selection.connect(_stop_song_preview)
	dial.settled.connect(_on_dial_settled)
	dial.activated.connect(_play_track)
	_show_song_details(dial.selected)


func _build_library_header() -> void:
	library_header.size = Vector2(350, 80)
	library_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	library_header.color = dial.NEUTRAL
	dial.accent_color_changed.connect(library_header.set_color)
	_style_select_rule(library_header, false)
	library_view.add_child(library_header)
	brand = _label(library_header, "RINNER", &"SelectBrand", Color("fbf9ff"))
	brand.position.y = HEADER_TOP_PADDING
	brand.size = Vector2(library_header.size.x, 30)
	var caption := _label(library_header, "SONG SELECT", &"SelectCaption", Color("f3f1fa"))
	caption.position.y = 47
	caption.size = Vector2(library_header.size.x, 22)
	for line: Label in [brand, caption]:
		line.pivot_offset = library_header.size * 0.5 - line.position
		# A resize on the title screen leaves hidden labels sampled at the old scale.
		line.visibility_changed.connect(func() -> void:
			line.oversampling_with_scale = (CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
					if line.is_visible_in_tree() else CanvasItem.OVERSAMPLING_WITH_SCALE_PARENT_NODE)
		)
		line.add_theme_color_override("font_outline_color", Color(0.025, 0.04, 0.075, 0.36))
		line.add_theme_constant_override("outline_size", 2)
		line.add_theme_color_override("font_shadow_color", Color(0.025, 0.04, 0.075, 0.25))
		line.add_theme_constant_override("shadow_offset_x", 0)
		line.add_theme_constant_override("shadow_offset_y", 1)
		line.add_theme_constant_override("shadow_outline_size", 3)


func _update_access() -> void:
	brand.text = "RINNER" if store.full else "RINNER Lite"
	if store.full:
		brand.remove_theme_font_override("font")
	else:
		brand.add_theme_font_override("font", AppStyle.game_font(390, 4))
	var locked := PackedByteArray()
	for song in tracks:
		locked.append(int(not store.can_play(song.path)))
	dial.set_locked(locked)


func _resume_selection(tap_position: Vector2, key: Key) -> void:
	# A single Android Back can reach the menu again just after closing the sheet.
	if OS.has_feature("android"):
		_android_back_until = Time.get_ticks_msec() + 280
	back_button.disabled = false
	dial.mouse_filter = Control.MOUSE_FILTER_STOP
	dial.focus_mode = Control.FOCUS_ALL
	dial.grab_focus()
	# Confirming and returning use the same spot. Absorb the entire tap burst.
	dial.ignore_repeated_return_input(tap_position, key, true)


func _style_select_rule(rect: ColorRect, fade_right_only: bool) -> void:
	var accents := ShaderMaterial.new()
	accents.shader = preload("res://scripts/ui/song_select_header.gdshader")
	accents.set_shader_parameter("rect_size", rect.size)
	accents.set_shader_parameter("fade_right_only", fade_right_only)
	rect.material = accents


func _build_best_record() -> void:
	best_record.mouse_filter = Control.MOUSE_FILTER_IGNORE
	best_record.alignment = BoxContainer.ALIGNMENT_CENTER
	best_record.add_theme_constant_override("separation", 0)
	library_view.add_child(best_record)
	best_record.add_child(record_heading)
	_shadow_caption(record_heading)
	record_values.size_flags_horizontal = Control.SIZE_SHRINK_END
	record_values.mouse_filter = Control.MOUSE_FILTER_IGNORE
	record_values.add_theme_constant_override("separation", -2)
	best_record.add_child(record_values)
	record_score = _label(record_values, "—", &"RecordScore", Color("f4f6fd"))
	record_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	record_score.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	record_score.accessibility_description = "최고 점수"
	_shadow_caption(record_score)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	record_values.add_child(row)
	empty_rank = _label(row, "—", &"EmptyRecordRank", _layout.rank_color(""))
	empty_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	empty_rank.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	empty_rank.accessibility_description = "랭크"
	rank_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(rank_slot)
	rank_slot.add_child(rank_art)
	record_accuracy = _label(row, "—", &"RecordAccuracy", Color("d8dce6"))
	record_accuracy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	record_accuracy.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	record_accuracy.accessibility_description = "정확도"
	_shadow_caption(record_accuracy)


func _refresh_rank() -> void:
	empty_rank.visible = record_rank.is_empty()
	rank_slot.visible = not record_rank.is_empty()
	if rank_slot.visible:
		rank_art.set_select_grade(record_rank, _layout.rank_color(record_rank))
		_size_rank()


func _size_rank() -> void:
	# Only the artwork scales. Its slot keeps the score and accuracy aligned.
	rank_art.size = Vector2.ONE * rank_slot.custom_minimum_size.x * _layout.song_rank_scale_percent / 100.0
	rank_art.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)


func _build_cover_layer() -> void:
	# A finger resting on the dial can hold a new selection without a settled signal.
	_cover_dwell.one_shot = true
	_cover_dwell.wait_time = 0.2
	_cover_dwell.timeout.connect(func() -> void: _request_cover(dial.selected))
	add_child(_cover_dwell)
	cover_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(cover_layer)
	cover_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for image: TextureRect in [previous_cover, cover]:
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var shader := ShaderMaterial.new()
		shader.shader = COVER_SHADER
		image.material = shader
		cover_layer.add_child(image)
		image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover_layer.hide()


func _show_song_details(index: int, changed_chart: int = -1) -> void:
	if _settled_song >= 0 and index != _settled_song:
		_stop_song_preview()
	if screen == "songs" and not _switching and index != selected_track:
		_cover_dwell.start()
	selected_track = index
	selected_chart = dial.chart_index(index)
	best_record.visible = selected_chart >= 0
	song_metadata.visible = selected_chart >= 0
	long_level_label.hide()
	song_rule.visible = selected_chart >= 0
	song_status.visible = selected_chart < 0
	_refresh_song_title()
	if index < 0 or tracks.is_empty():
		song_status.text = ""
		return
	var song := tracks[index]
	if selected_chart < 0:
		song_status.text = str(song.error)
		return
	var chart: Dictionary = song.charts[selected_chart]
	if changed_chart >= 0 and _settled_song == index and _preview_dwell.is_stopped() and song_preview.audio_path != chart.audio_path:
		_play_settled_preview()
	_show_record(chart)
	var seconds := ceili(chart.duration)
	bpm_value.text = str(roundi(chart.bpm))
	duration_label.text = "%d:%02d" % [seconds / 60, seconds % 60]
	var difficulty := Difficulty.index_of(chart)
	difficulty_dot.visible = difficulty >= 0
	difficulty_label.visible = difficulty >= 0
	if difficulty >= 0:
		difficulty_label.text = Difficulty.LABELS[difficulty]
		difficulty_label.add_theme_color_override("font_color", Difficulty.COLORS[difficulty])
	var level := Difficulty.level_of(chart)
	if level > Difficulty.MAX_BADGE_LEVEL:
		long_level_label.text = "Lv. %d" % level
		long_level_label.add_theme_color_override("font_color", Difficulty.COLORS[difficulty] if difficulty >= 0 else AppStyle.TEXT)
		long_level_label.show()


func _show_record(chart: Dictionary) -> void:
	var record: Dictionary
	if preview_accuracy >= 0.0:
		record = {"score": roundi(chart.notes * 1000 * preview_accuracy / 100.0), "accuracy": preview_accuracy}
		record_heading.show_achievement(preview_achievement)
	else:
		record = BestRecords.read_record(chart.path, records_directory)
		record_heading.show_achievement(BestRecords.achievement_for(record))
	record_score.text = AppStyle.score_text(record.score) if not record.is_empty() else "—"
	record_rank = BestRecords.rank_for(record.accuracy) if not record.is_empty() else ""
	record_accuracy.text = "%.1f%%" % record.accuracy if not record.is_empty() else "—"
	_refresh_rank()


func _on_dial_settled(index: int) -> void:
	if screen == "songs" and not _switching:
		_cover_dwell.stop()
		_request_cover(index)
		_wait_for_preview(index)


func _wait_for_preview(index: int) -> void:
	if not song_preview_enabled or _settled_song == index:
		return
	_settled_song = index
	if dial.chart_index(index) >= 0:
		_preview_dwell.start()


func _play_settled_preview() -> void:
	var chart_index := dial.chart_index(_settled_song)
	if chart_index < 0:
		return
	var chart: Dictionary = tracks[_settled_song].charts[chart_index]
	song_preview.play_song(chart.audio_path, chart.preview_start_seconds, chart.preview_end_seconds)


func _stop_song_preview() -> void:
	_preview_dwell.stop()
	_settled_song = -1
	song_preview.stop()


func _request_cover(index: int, animated: bool = true) -> void:
	_next_cover_path = str(tracks[index].cover_path) if index >= 0 else SongLibrary.DEFAULT_COVER
	if not animated:
		if _cover_fade:
			_cover_fade.kill()
		previous_cover.texture = null
		cover.modulate.a = 1.0
	if _cover_fade == null or not _cover_fade.is_running():
		_update_cover(animated)


func _update_cover(animated: bool = true) -> void:
	if _next_cover_path == _cover_path:
		return
	_cover_path = _next_cover_path
	var texture := SongLibrary.load_cover(_cover_path)
	if texture == cover.texture:
		return
	previous_cover.texture = cover.texture
	previous_cover.material.set_shader_parameter("is_default", cover.material.get_shader_parameter("is_default"))
	cover.texture = texture
	cover.material.set_shader_parameter("is_default", texture.resource_path == SongLibrary.DEFAULT_COVER)
	_layout_covers()
	if not animated or previous_cover.texture == null or not cover_layer.visible:
		previous_cover.texture = null
		cover.modulate.a = 1.0
		return
	cover.modulate.a = 0.0
	_cover_fade = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_cover_fade.tween_property(cover, "modulate:a", 1.0, 0.22)
	_cover_fade.tween_callback(func() -> void:
		previous_cover.texture = null
		_update_cover()
	)


func _build_back(view: Control, back: Button) -> void:
	_flat_button(back)
	back.size = Vector2(80, 80)
	back.draw.connect(func() -> void:
		var center := back.size * 0.5
		var chevron := PackedVector2Array([center + Vector2(5, -11), center + Vector2(-6, 0), center + Vector2(5, 11)])
		back.draw_polyline(chevron, Color("11132090"), 4.0, true)
		back.draw_polyline(chevron, Color("f5f4fa"), 2.0, true)
	)
	back.pressed.connect(go_back)
	view.add_child(back)


func _build_song_info() -> void:
	song_info.position = Vector2(38, 396)
	song_info.size = Vector2(286, 126)
	song_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	library_view.add_child(song_info)
	song_title_label = _label(song_info, "", &"Label", Color("f8f8fd"))
	# Reserve room above the fixed baseline for two lines at the largest editor size.
	song_title_label.position.y = -32
	song_title_label.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	song_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	song_title_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	song_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	song_title_label.max_lines_visible = 2
	song_title_label.add_theme_constant_override("line_spacing", 0)
	_shadow_caption(song_title_label)
	song_rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	song_rule.position.y = 82
	song_rule.size = Vector2(song_info.size.x, 12)
	song_rule.color = dial.NEUTRAL
	song_rule.self_modulate.a = 0.65
	_style_select_rule(song_rule, true)
	song_info.add_child(song_rule)
	dial.accent_color_changed.connect(song_rule.set_color)

	# The metadata row has its own baseline even when the title wraps above it.
	song_metadata.position.y = 94
	song_metadata.mouse_filter = Control.MOUSE_FILTER_IGNORE
	song_info.add_child(song_metadata)
	bpm_value = _label(song_metadata, "", &"SongMetadata", Color("d8dce6"))
	bpm_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bpm_unit = _label(song_metadata, "BPM", &"SongMetadata", Color("d8dce6"))
	meta_dot = _label(song_metadata, "·", &"SongMetadata", Color("919bab"))
	duration_label = _label(song_metadata, "", &"SongMetadata", Color("d8dce6"))
	duration_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	difficulty_dot = _label(song_metadata, "·", &"SongMetadata", Color("919bab"))
	difficulty_label = _label(song_metadata, "", &"SongMetadata", Color.WHITE)
	for label: Label in [bpm_value, bpm_unit, meta_dot, duration_label, difficulty_dot, difficulty_label]:
		label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		_shadow_caption(label)
	long_level_label = _label(song_info, "", &"SongMetadata", AppStyle.TEXT)
	long_level_label.position.y = 119
	long_level_label.size.x = song_info.size.x
	long_level_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	long_level_label.hide()
	_shadow_caption(long_level_label)
	song_status = _label(song_info, "", &"SongMetadata", Color("d8dce6"))
	song_status.position = song_metadata.position
	song_status.size.x = song_info.size.x
	song_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_shadow_caption(song_status)


func _refresh_song_title() -> void:
	var title := str(tracks[selected_track].title) if selected_track >= 0 else "등록된 곡이 없어요"
	_set_title_text(song_title_label, title)


func _set_title_text(label: Label, title: String) -> void:
	# Keep the gutter between the song and its record, including on a two-line title.
	var font := label.get_theme_font("font")
	label.text = title
	var size_units := roundi(_layout.song_title_size_pt * GuiLayout.PIXELS_PER_POINT * _title_units)
	var wrap_size := size_units - 3 * _title_units
	for candidate in range(size_units, wrap_size - 1, -_title_units):
		label.add_theme_font_size_override("font_size", candidate)
		label.size = Vector2(song_info.size.x, 114) * _title_units
		if label.get_line_count() == 1:
			return
	var best_width := label.size.x + 1.0
	var space := title.find(" ")
	while space >= 0:
		var left := title.left(space).strip_edges()
		var right := title.substr(space + 1).strip_edges()
		var wider := maxf(font.get_string_size(left, HORIZONTAL_ALIGNMENT_LEFT, -1, wrap_size).x,
				font.get_string_size(right, HORIZONTAL_ALIGNMENT_LEFT, -1, wrap_size).x)
		if not left.is_empty() and not right.is_empty() and wider < best_width:
			best_width = wider
			label.text = left + "\n" + right
		space = title.find(" ", space + 1)


func _shadow_caption(label: Label) -> void:
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.55))
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.add_theme_constant_override("shadow_outline_size", 1)


func _label(parent: Control, text: String, style: StringName, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = style
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _set_info_type(compact: bool) -> void:
	_compact_info_type = compact
	best_record.position = Vector2(358, 418)
	best_record.size = Vector2(148, 104)
	_set_label_style(&"RecordHeading", 17 if compact else 13, AppStyle.game_font(495, 1))
	record_heading.set_compact(compact)
	var score_face := AppStyle.display_font(325 if compact else 250)
	score_face.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("tnum"): 1}
	_set_label_style(&"RecordScore", 29 if compact else 26, score_face)
	var rank_face := AppStyle.display_font(360 if compact else 305)
	var rank_size := 24 if compact else 21
	_set_label_style(&"EmptyRecordRank", rank_size, rank_face)
	# Keep the score in place when the dash and the grade swap.
	rank_slot.custom_minimum_size = Vector2(rank_size + 4, rank_face.get_height(rank_size))
	_size_rank()
	_set_label_style(&"RecordAccuracy", 19 if compact else 16, AppStyle.game_font(455))
	var score_font := _info_theme.get_font("font", &"RecordScore")
	var score_size := _info_theme.get_font_size("font_size", &"RecordScore")
	record_values.custom_minimum_size.x = ceilf(score_font.get_string_size("888,888", HORIZONTAL_ALIGNMENT_LEFT, -1, score_size).x)
	_set_label_style(&"SongMetadata", 18 if compact else 15, AppStyle.game_font(455 if compact else 390, 1))
	var font := _info_theme.get_font("font", &"SongMetadata")
	var font_size := _info_theme.get_font_size("font_size", &"SongMetadata")
	var number_width := 0.0
	for digit in "0123456789":
		number_width = maxf(number_width, font.get_string_size(digit.repeat(3), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	bpm_value.custom_minimum_size.x = ceilf(number_width)
	song_metadata.add_theme_constant_override("separation", 5)
	_set_label_style(&"SelectBrand", 17, AppStyle.game_font(350 if compact else 320, 11))
	_set_label_style(&"SelectCaption", 9, AppStyle.game_font(480 if compact else 365, 5))


func _set_label_style(style: StringName, font_size: int, font: Font) -> void:
	_info_theme.set_type_variation(style, &"Label")
	_info_theme.set_font("font", style, font)
	_info_theme.set_font_size("font_size", style, font_size)


func _flat_button(button: Button) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for button_state in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(button_state, StyleBoxEmpty.new())


func _layout_ui() -> void:
	var factor := maxf(0.01, minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y))
	stage.size = DESIGN_SIZE
	stage.scale = Vector2.ONE * factor
	stage.position = (size - DESIGN_SIZE * factor) * 0.5
	var pixel_scale := _stage_pixel_scale()
	dial.set_text_pixel_scale(pixel_scale)
	if (pixel_scale < 0.8) != _compact_info_type:
		_set_info_type(pixel_scale < 0.8)
	_layout_library_header()
	# Fill the letterbox with the sky while keeping the illustration at design scale.
	title_art.position = -stage.position / factor
	title_art.size = size / factor
	title_material.set_shader_parameter("title_extent", title_art.size / DESIGN_SIZE)
	_layout_covers()


func _stage_pixel_scale() -> float:
	return stage.scale.y * get_viewport().get_stretch_transform().get_scale().y


func _layout_library_header() -> void:
	var safe_top_px := 0
	if OS.has_feature("mobile") and get_viewport() == get_window():
		safe_top_px = DisplayServer.get_display_safe_area().position.y
	_position_library_header(safe_top_px, _stage_pixel_scale())


func _position_library_header(safe_top_px: int, pixel_scale: float) -> void:
	# The cover is centered, but the heading and back button share the viewport's top row.
	var origin := -stage.position / stage.scale
	# Android reports physical pixels. Allow the cutout to use the existing top padding.
	origin.y += maxf(0.0, safe_top_px / pixel_scale - HEADER_TOP_PADDING)
	back_button.position = origin + Vector2(0, 6)
	library_header.position = Vector2((DESIGN_SIZE.x - library_header.size.x) * 0.5, origin.y)
	# Keep both lines at native resolution down to 320 x 568. Snap their shared
	# center so that thin strokes don't blend into their shadows between pixels.
	var text_scale := clampf(1.0 / pixel_scale, 1.0, 1.7)
	var center := library_header.size * 0.5
	var center_px := get_viewport().get_stretch_transform() * library_header.get_global_transform_with_canvas() * center
	var snapped_center := center + (center_px.round() - center_px) / pixel_scale
	for line: Label in library_header.get_children():
		line.position = snapped_center - line.pivot_offset
		line.scale = Vector2.ONE * text_scale
	library_header.material.set_shader_parameter("text_scale", text_scale)


func _layout_covers() -> void:
	_fit_cover(cover)
	_fit_cover(previous_cover)


func _fit_cover(image: TextureRect) -> void:
	var view_size := size.max(Vector2.ONE)
	var art_size := view_size
	if image.texture != null:
		var source_size := image.texture.get_size()
		art_size = source_size * minf(view_size.x / source_size.x, view_size.y / source_size.y)
	image.material.set_shader_parameter("view_size", view_size)
	image.material.set_shader_parameter("stage_size", DESIGN_SIZE * stage.scale)
	image.material.set_shader_parameter("art_size", art_size)


func show_library(animated: bool = true) -> void:
	if _switching or screen == "songs":
		return
	_layout_library_header()
	_request_cover(dial.selected, animated)
	_switch_screen("songs", animated)


func show_title(animated: bool = true) -> void:
	_switch_screen("title", animated)


func go_back() -> void:
	if upgrade and upgrade.visible:
		upgrade.dismiss()
	elif screen == "songs" and Time.get_ticks_msec() >= _android_back_until:
		show_title()


func _switch_screen(target: String, animated: bool) -> void:
	if _switching or screen == target:
		return
	_switching = true
	if screen == "title":
		title_music.stop()
	else:
		_cover_dwell.stop()
		_stop_song_preview()
	title_touch.disabled = true
	dial.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dial.focus_mode = Control.FOCUS_NONE
	var previous := title_view if screen == "title" else library_view
	var next := title_view if target == "title" else library_view
	var leaving_title := screen == "title"
	var swap := func() -> void:
		previous.hide()
		next.show()
		screen = target
		cover_layer.visible = screen != "title"
		if leaving_title:
			cover_layer.modulate.a = 0.0 if animated else 1.0
			# Even the shortest achievement hold should start at full brightness.
			record_heading.process_mode = Node.PROCESS_MODE_DISABLED
		if screen == "title":
			replay_sky_intro()
			if title_music_enabled:
				title_music.play()
	var complete := func() -> void:
		_switching = false
		title_touch.visible = screen == "title"
		title_touch.disabled = false
		if screen == "songs":
			record_heading.process_mode = Node.PROCESS_MODE_INHERIT
			dial.mouse_filter = Control.MOUSE_FILTER_STOP
			dial.focus_mode = Control.FOCUS_ALL
			if not tracks.is_empty():
				dial.grab_focus()
				_wait_for_preview(dial.selected)
	if not animated:
		swap.call()
		previous.modulate.a = 1.0
		next.modulate.a = 1.0
		complete.call()
		return
	_transition = create_tween()
	_transition.tween_property(previous, "modulate:a", 0.0, 0.14)
	if target == "title":
		_transition.parallel().tween_property(cover_layer, "modulate:a", 0.0, 0.14)
	_transition.tween_callback(swap)
	_transition.tween_property(next, "modulate:a", 0.0, 0.0)
	_transition.tween_property(next, "modulate:a", 1.0, 0.2)
	if leaving_title:
		_transition.parallel().tween_property(cover_layer, "modulate:a", 1.0, 0.2)
	_transition.tween_callback(complete)


func _play_track(index: int) -> void:
	if _switching or screen != "songs" or index < 0 or index >= tracks.size() or (upgrade and upgrade.visible):
		return
	var chart := dial.chart_index(index)
	if chart < 0:
		return
	if store and not store.can_play(tracks[index].charts[chart].path):
		dial.select_index(index, false)
		dial.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dial.focus_mode = Control.FOCUS_NONE
		back_button.disabled = true
		upgrade.open()
		return
	_switching = true
	_stop_song_preview()
	play_requested.emit(str(tracks[index].charts[chart].path))


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or _switching:
		return
	var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if upgrade and upgrade.visible:
		if key == KEY_ESCAPE:
			upgrade.dismiss()
		get_viewport().set_input_as_handled()
		return
	if key in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
		get_viewport().set_input_as_handled()
		if screen == "title":
			show_library()
		else:
			_play_track(selected_track)
	elif screen == "songs":
		match key:
			KEY_UP, KEY_DOWN:
				dial.move_selection(1 if key == KEY_DOWN else -1)
			KEY_LEFT, KEY_RIGHT:
				dial.step_chart(1 if key == KEY_RIGHT else -1)
			KEY_ESCAPE:
				go_back()
			_:
				return
		get_viewport().set_input_as_handled()
