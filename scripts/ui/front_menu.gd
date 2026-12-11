class_name FrontMenu
extends Control

signal play_requested(chart_path: String)

const DESIGN_SIZE := Vector2(540, 960)
const SONG_TITLE_SIZE := 30
const WRAPPED_TITLE_SIZE := 26
const BACKDROP_SHADER = preload("res://scripts/ui/game_backdrop.gdshader")
const COVER_SHADER = preload("res://scripts/ui/song_cover.gdshader")

const BestRecords = preload("res://scripts/core/best_records.gd")

var records_directory := BestRecords.DIRECTORY
var record_score: Label
var record_rank: Label
var record_accuracy: Label
var initial_chart := ""
var songs_root := SongLibrary.ROOT
var screen := "title"
var tracks: Array[Dictionary] = []
var dial := preload("res://scripts/ui/song_dial.gd").new()
var song_info := VBoxContainer.new()
var song_title_label: Label
var song_metadata := HBoxContainer.new()
var bpm_value: Label
var song_meta_label: Label
var best_record := VBoxContainer.new()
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
var _sky_intro: Tween
var _sky_intro_seconds := 9.0
var start_in_library := false
var return_chart_path := ""
var selected_track := -1
var selected_chart := -1
var _settled_song := -1
var _preview_dwell := Timer.new()
var _switching := false
var _transition: Tween
var _cover_fade: Tween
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
	apply_title_layout(GuiLayout.read(gui_layout_path))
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


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready() and title_music_enabled:
		apply_title_layout(GuiLayout.read(gui_layout_path))


func _build_library() -> void:
	library_view.theme = _info_theme
	_build_back(library_view, back_button)
	back_button.tooltip_text = "타이틀로"
	back_button.accessibility_name = "타이틀로 돌아가기"
	_build_library_header()
	_build_song_info()
	_build_best_record()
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
	dial.set_titles(titles, tracks)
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
	var accents := ShaderMaterial.new()
	accents.shader = preload("res://scripts/ui/song_select_header.gdshader")
	accents.set_shader_parameter("rect_size", library_header.size)
	library_header.material = accents
	library_view.add_child(library_header)
	var brand := _label(library_header, "RINNER", &"SelectBrand", Color("fbf9ff"))
	brand.position.y = 19
	brand.size = Vector2(library_header.size.x, 30)
	_shadow_caption(brand)
	var caption := _label(library_header, "SONG SELECT", &"SelectCaption", Color("f3f1fa"))
	caption.position.y = 47
	caption.size = Vector2(library_header.size.x, 22)
	_shadow_caption(caption)


func _build_best_record() -> void:
	best_record.mouse_filter = Control.MOUSE_FILTER_IGNORE
	best_record.alignment = BoxContainer.ALIGNMENT_CENTER
	best_record.add_theme_constant_override("separation", 5)
	library_view.add_child(best_record)
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 9)
	best_record.add_child(header)
	var heading := _label(header, "BEST RECORD", &"RecordHeading", Color("f3f3fa"))
	heading.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_shadow_caption(heading)
	var rule := Panel.new()
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.custom_minimum_size.y = 2.4
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var light := StyleBoxFlat.new()
	light.bg_color = Color("a6c9d2bd")
	light.shadow_color = Color("65eee077")
	light.shadow_size = 4
	rule.add_theme_stylebox_override("panel", light)
	header.add_child(rule)
	var rows := GridContainer.new()
	rows.columns = 2
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("h_separation", 6)
	rows.add_theme_constant_override("v_separation", best_record.get_theme_constant("separation"))
	best_record.add_child(rows)
	record_rank = _add_record_value(rows, "RANK")
	record_score = _add_record_value(rows, "SCORE")
	record_accuracy = _add_record_value(rows, "ACCURACY")


func _add_record_value(rows: GridContainer, caption: String) -> Label:
	var label := _label(rows, caption, &"RecordCaption", Color("d6d9e6"))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_shadow_caption(label)
	var value := _label(rows, "—", &"RecordValue", Color("f4f6fd"))
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_shadow_caption(value)
	return value


func _build_cover_layer() -> void:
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
	if index != selected_track:
		_stop_song_preview()
	selected_track = index
	selected_chart = dial.chart_index(index)
	best_record.visible = selected_chart >= 0
	bpm_value.visible = selected_chart >= 0
	if index < 0 or tracks.is_empty():
		_set_title_text(song_title_label, "등록된 곡이 없어요")
		song_meta_label.text = ""
		return
	var song := tracks[index]
	_set_title_text(song_title_label, str(song.title))
	if selected_chart < 0:
		song_meta_label.text = str(song.error)
		return
	var chart: Dictionary = song.charts[selected_chart]
	if changed_chart >= 0 and _settled_song == index and _preview_dwell.is_stopped() and song_preview.audio_path != chart.audio_path:
		_play_settled_preview()
	var record := BestRecords.read_record(chart.path, records_directory)
	record_score.text = str(record.score) if not record.is_empty() else "—"
	record_rank.text = BestRecords.rank_for(record.accuracy) if not record.is_empty() else "—"
	record_accuracy.text = "%.1f%%" % record.accuracy if not record.is_empty() else "—"
	var seconds := ceili(chart.duration)
	bpm_value.text = str(roundi(chart.bpm))
	song_meta_label.text = "BPM    /    %d:%02d" % [seconds / 60, seconds % 60]


func _on_dial_settled(index: int) -> void:
	if screen == "songs" and not _switching:
		_request_cover(index)
		_wait_for_preview(index)


func _wait_for_preview(index: int) -> void:
	if _settled_song == index:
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
	song_info.position = Vector2(70, 408)
	song_info.size = Vector2(242, 132)
	song_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	song_info.alignment = BoxContainer.ALIGNMENT_CENTER
	song_info.add_theme_constant_override("separation", 7)
	library_view.add_child(song_info)
	song_title_label = _label(song_info, "", &"Label", Color("f8f8fd"))
	var title_font := AppStyle.game_font(335, 2)
	song_title_label.add_theme_font_override("font", title_font)
	# A smaller one-line title keeps the same line box as a full-size title.
	song_title_label.custom_minimum_size.y = title_font.get_height(SONG_TITLE_SIZE)
	song_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	song_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	song_title_label.max_lines_visible = 2
	song_title_label.add_theme_constant_override("line_spacing", 0)
	_shadow_caption(song_title_label)
	song_metadata.mouse_filter = Control.MOUSE_FILTER_IGNORE
	song_info.add_child(song_metadata)
	bpm_value = _label(song_metadata, "", &"SongMetadata", Color("d8dce6"))
	bpm_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bpm_value.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_shadow_caption(bpm_value)
	song_meta_label = _label(song_metadata, "", &"SongMetadata", Color("d8dce6"))
	song_meta_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	song_meta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_shadow_caption(song_meta_label)
	song_info.draw.connect(_draw_song_slash)
	song_title_label.item_rect_changed.connect(song_info.queue_redraw)


func _draw_song_slash() -> void:
	var middle := song_title_label.position.y + song_title_label.size.y * 0.5
	var points := PackedVector2Array([Vector2(-32, middle + 20), Vector2(-15, middle - 22)])
	for width in [8.0, 4.0, 1.7]:
		var alpha := 0.07 if width > 2.0 else 1.0
		var colors := PackedColorArray([Color(GameGrid.TEAL, alpha), Color(GameGrid.VIOLET, alpha)])
		song_info.draw_polyline_colors(points, colors, width, true)


func _set_title_text(label: Label, title: String) -> void:
	# Keep the gutter between the song and its record, including on a two-line title.
	var font := label.get_theme_font("font") as FontVariation
	font.spacing_glyph = 2
	var width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, SONG_TITLE_SIZE).x
	var spare_per_glyph := floori((song_info.size.x - width) / maxi(1, title.length()))
	font.spacing_glyph += clampi(spare_per_glyph, 0, 5)
	label.text = title
	for candidate in range(SONG_TITLE_SIZE, WRAPPED_TITLE_SIZE - 1, -1):
		if font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, candidate).x <= song_info.size.x:
			label.add_theme_font_size_override("font_size", candidate)
			return
	var wrap_size := WRAPPED_TITLE_SIZE
	label.add_theme_font_size_override("font_size", wrap_size)
	var best_width := song_info.size.x + 1.0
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
	# At phone resolution, widen the column so the larger glyphs and full values fit.
	best_record.position = Vector2(344 if compact else 369, 419)
	best_record.size = Vector2(174 if compact else 137, 112)
	_set_label_style(&"RecordHeading", 18 if compact else 14, 535 if compact else 480, 1)
	_set_label_style(&"RecordCaption", 18 if compact else 13, 465 if compact else 345, 1)
	_set_label_style(&"RecordValue", 19 if compact else 15, 560 if compact else 510, 0)
	_set_label_style(&"SongMetadata", 18 if compact else 15, 455 if compact else 335, 1 if compact else 2)
	var font := _info_theme.get_font("font", &"SongMetadata")
	var font_size := _info_theme.get_font_size("font_size", &"SongMetadata")
	var number_width := 0.0
	for digit in "0123456789":
		number_width = maxf(number_width, font.get_string_size(digit.repeat(3), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	bpm_value.custom_minimum_size.x = ceilf(number_width)
	song_metadata.add_theme_constant_override("separation", roundi(font.get_string_size(" ", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x))
	_set_label_style(&"SelectBrand", 20 if compact else 17, 350 if compact else 320, 10 if compact else 11)
	_set_label_style(&"SelectCaption", 15 if compact else 9, 430 if compact else 365, 3 if compact else 5)


func _set_label_style(style: StringName, font_size: int, weight: int, spacing: int) -> void:
	_info_theme.set_type_variation(style, &"Label")
	_info_theme.set_font("font", style, AppStyle.game_font(weight, spacing))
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
	var pixel_scale := factor * get_viewport().get_stretch_transform().get_scale().y
	if (pixel_scale < 0.8) != _compact_info_type:
		_set_info_type(pixel_scale < 0.8)
	back_button.position = -stage.position / factor + Vector2(0, 6)
	library_header.position = Vector2((DESIGN_SIZE.x - library_header.size.x) * 0.5, -stage.position.y / factor)
	# Fill the letterbox with the sky while keeping the illustration at design scale.
	title_art.position = -stage.position / factor
	title_art.size = size / factor
	title_material.set_shader_parameter("title_extent", title_art.size / DESIGN_SIZE)
	var view_size := size.max(Vector2.ONE)
	for image: TextureRect in [cover, previous_cover]:
		image.material.set_shader_parameter("view_size", view_size)
		image.material.set_shader_parameter("stage_size", DESIGN_SIZE * factor)


func show_library(animated: bool = true) -> void:
	if _switching or screen == "songs":
		return
	_request_cover(dial.selected, animated)
	_switch_screen("songs", animated)


func show_title(animated: bool = true) -> void:
	_switch_screen("title", animated)


func go_back() -> void:
	if screen == "songs":
		show_title()


func _switch_screen(target: String, animated: bool) -> void:
	if _switching or screen == target:
		return
	_switching = true
	if screen == "title":
		title_music.stop()
	else:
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
		if screen == "title":
			replay_sky_intro()
			if title_music_enabled:
				title_music.play()
	var complete := func() -> void:
		_switching = false
		title_touch.visible = screen == "title"
		title_touch.disabled = false
		if screen == "songs":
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
	if _switching or screen != "songs" or index < 0 or index >= tracks.size():
		return
	var chart := dial.chart_index(index)
	if chart < 0:
		return
	_switching = true
	_stop_song_preview()
	play_requested.emit(str(tracks[index].charts[chart].path))


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or _switching:
		return
	var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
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
