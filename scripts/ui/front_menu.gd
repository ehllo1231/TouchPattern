class_name FrontMenu
extends Control

signal play_requested(chart_path: String)

const DESIGN_SIZE := Vector2(540, 960)
const BACKDROP_SHADER = preload("res://scripts/ui/game_backdrop.gdshader")

var initial_chart := ""
var songs_root := SongLibrary.ROOT
var screen := "title"
var tracks: Array[Dictionary] = []
var track_buttons: Array[Button] = []
var chart_buttons: Array[Button] = []
var stage := Control.new()
var title_view := Control.new()
var library_view := Control.new()
var chart_view := Control.new()
var track_scroller := ScrollContainer.new()
var chart_scroller := ScrollContainer.new()
var track_list := VBoxContainer.new()
var chart_list := VBoxContainer.new()
var title_touch := Button.new()
var back_button := Button.new()
var chart_back_button := Button.new()
var gui_layout_path := GuiLayout.PATH
var title_material := ShaderMaterial.new()
var title_art := TextureRect.new()
var title_music := AudioStreamPlayer.new()
var title_music_enabled := true
var _sky_intro: Tween
var _sky_intro_seconds := 9.0
var start_in_library := false
var chart_song_title: Label
var chart_count: Label
var track_titles: Array[Label] = []
var selected_track := 0
var selected_chart := 0
var active_track := -1
var _switching := false
var _transition: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var background := ColorRect.new()
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader_material := ShaderMaterial.new()
	shader_material.shader = BACKDROP_SHADER
	background.material = shader_material
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage.name = "FrontStage"
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	for view in [title_view, library_view, chart_view]:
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
	_build_library()
	_build_chart_picker()
	library_view.hide()
	chart_view.hide()
	# The title's entire viewport is a touch target, including tall/wide margins.
	_flat_button(title_touch)
	add_child(title_touch)
	title_touch.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title_touch.accessibility_name = "RINNER · 곡 선택으로"
	title_touch.pressed.connect(show_library)
	resized.connect(_layout_ui)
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
	_build_header(library_view, back_button, "곡 선택", go_back)
	back_button.tooltip_text = "타이틀로"
	_label(library_view, "SELECT A TRACK", Rect2(44, 213, 350, 28), 11, Color("8a7d9a"), 3).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_label(library_view, "%02d TRACKS" % tracks.size(), Rect2(378, 213, 118, 28), 11, Color("9a8aa9"), 1).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_setup_list(library_view, track_scroller, track_list)
	for index in range(tracks.size()):
		_build_track_card(index)
	if tracks.is_empty():
		_label(library_view, "아직 등록된 곡이 없어요.", Rect2(44, 400, 452, 40), 18, Color("a69bb7"))
	_footer(library_view)


func _build_header(view: Control, back: Button, heading: String, action: Callable) -> void:
	_flat_button(back)
	back.position = Vector2(20, 25)
	back.size = Vector2(80, 80)
	back.text = "‹"
	back.add_theme_font_size_override("font_size", 36)
	back.add_theme_color_override("font_color", Color("c0b3d2"))
	back.pressed.connect(action)
	view.add_child(back)
	_label(view, "RINNER", Rect2(150, 45, 240, 40), 20, Color("d7c8e9"), 5, 350)
	_label(view, heading, Rect2(44, 154, 452, 54), 34, Color("eee7f8"), 0, 400).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT


func _setup_list(view: Control, scroller: ScrollContainer, content: VBoxContainer) -> void:
	scroller.position = Vector2(44, 270)
	scroller.size = Vector2(452, 594)
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.follow_focus = true
	scroller.scroll_deadzone = 16
	var scrollbar := scroller.get_v_scroll_bar()
	var rail := StyleBoxFlat.new()
	rail.bg_color = Color("211a2a")
	rail.set_corner_radius_all(3)
	rail.content_margin_left = 2
	rail.content_margin_right = 2
	scrollbar.add_theme_stylebox_override("scroll", rail)
	for state in ["grabber", "grabber_highlight", "grabber_pressed"]:
		var grip := rail.duplicate() as StyleBoxFlat
		grip.bg_color = Color("79618e") if state != "grabber" else Color("51405f")
		scrollbar.add_theme_stylebox_override(state, grip)
	view.add_child(scroller)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.mouse_filter = Control.MOUSE_FILTER_PASS
	content.add_theme_constant_override("separation", 20)
	scroller.add_child(content)


func _card_button(height: float, accent: Color) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(0, height)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL
	# Let the parent ScrollContainer receive touch drags over a song card.
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for button_state in ["normal", "hover", "pressed", "disabled"]:
		var border := Color("51405f")
		var fill := Color("191622")
		if button_state == "hover":
			border = accent
			fill = Color("211b30")
		elif button_state == "pressed":
			border = GameGrid.TEAL
		button.add_theme_stylebox_override(button_state, AppStyle.box(fill, 22, border))
	button.add_theme_stylebox_override("focus", AppStyle.box(Color(0, 0, 0, 0), 22, accent))
	return button


func _build_track_card(index: int) -> void:
	var entry: Dictionary = tracks[index]
	var artwork_variant := 1 if entry.get("id", "") == "electric_dreams" else 0
	var accent := GameGrid.TEAL if artwork_variant == 1 else GameGrid.VIOLET
	var button := _card_button(236, accent)
	button.name = str(entry.title).replace(" ", "")
	button.tooltip_text = str(entry.title)
	button.pressed.connect(_play_track.bind(index))
	button.focus_entered.connect(func() -> void: selected_track = index)
	track_list.add_child(button)
	track_buttons.append(button)
	var cover := Panel.new()
	cover.position = Vector2(12, 12)
	cover.size = Vector2(140, 212)
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cover_style := AppStyle.box(Color("14121f"), 14)
	cover_style.set_border_width_all(0)
	cover.add_theme_stylebox_override("panel", cover_style)
	button.add_child(cover)
	var art := FrontArtwork.new()
	art.cover = true
	art.variant = artwork_variant
	art.size = cover.size
	cover.add_child(art)
	_label(cover, "%02d" % (index + 1), Rect2(13, 12, 80, 24), 11, Color("8d7d9f"), 2).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var title := _label(button, str(entry.title), Rect2(174, 28, 250, 80), 24, Color("eee7fa"), 0, 450)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	track_titles.append(title)
	if str(entry.error).is_empty():
		var duration := int(ceil(float(entry.duration)))
		_label(button, "%s BPM" % str(entry.bpm), Rect2(174, 116, 250, 28), 14, Color("a69bb7")).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var count: int = entry.charts.size()
		var detail := "%d개 채보" % count if count > 1 else "%d 패턴" % int(entry.phrases)
		_label(button, "%02d:%02d    ·    %s" % [duration / 60, duration % 60, detail], Rect2(174, 146, 250, 28), 13, Color("8d819f")).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_label(button, "채보 선택" if count > 1 else "터치해서 플레이", Rect2(174, 189, 200, 28), 12, accent).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_label(button, "↗", Rect2(380, 180, 44, 40), 25, accent)
	else:
		var error := _label(button, str(entry.error), Rect2(174, 116, 250, 90), 12, AppStyle.RED)
		error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.disabled = true


func _build_chart_picker() -> void:
	_build_header(chart_view, chart_back_button, "채보 선택", go_back)
	chart_back_button.tooltip_text = "곡 선택으로"
	chart_song_title = _label(chart_view, "", Rect2(44, 213, 330, 28), 16, Color("a69bb7"))
	chart_song_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	chart_count = _label(chart_view, "", Rect2(378, 213, 118, 28), 11, Color("9a8aa9"), 1)
	chart_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_setup_list(chart_view, chart_scroller, chart_list)
	_footer(chart_view)


func show_charts(index: int, animated: bool = true) -> void:
	if _switching or index < 0 or index >= tracks.size():
		return
	active_track = index
	selected_chart = 0
	chart_song_title.text = str(tracks[index].title)
	var charts: Array = tracks[index].charts
	chart_count.text = "%02d CHARTS" % charts.size()
	for child in chart_list.get_children():
		chart_list.remove_child(child)
		child.queue_free()
	chart_buttons.clear()
	for chart_index in range(charts.size()):
		var entry: Dictionary = charts[chart_index]
		var accent := GameGrid.VIOLET if chart_index == 0 else GameGrid.TEAL
		var button := _card_button(168, accent)
		button.tooltip_text = str(entry.name)
		button.pressed.connect(_play_chart.bind(chart_index))
		button.focus_entered.connect(func() -> void: selected_chart = chart_index)
		chart_list.add_child(button)
		chart_buttons.append(button)
		_label(button, "CHART %02d" % (chart_index + 1), Rect2(24, 15, 350, 22), 10, accent, 2).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var name_label := _label(button, str(entry.name), Rect2(24, 43, 356, 62), 24, Color("eee7fa"), 0, 450)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if str(entry.error).is_empty():
			_label(button, "%s BPM  ·  %d 패턴  ·  %d 노트" % [str(entry.bpm), int(entry.phrases), int(entry.notes)], Rect2(24, 118, 370, 28), 12, Color("a69bb7")).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			_label(button, "↗", Rect2(388, 108, 40, 40), 25, accent)
		else:
			_label(button, str(entry.error), Rect2(24, 110, 390, 44), 11, AppStyle.RED).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.disabled = true
	chart_scroller.scroll_vertical = 0
	_switch_screen("charts", animated)


func _label(parent: Control, text: String, rect: Rect2, font_size: int, color: Color, spacing: int = 0, weight: int = 400) -> Label:
	var label := AppStyle.label(text, font_size, color)
	var font := FontVariation.new()
	font.base_font = load("res://assets/fonts/NotoSansKR.ttf")
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): float(weight)}
	font.spacing_glyph = spacing
	label.add_theme_font_override("font", font)
	label.position = rect.position
	label.size = rect.size
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _flat_button(button: Button) -> void:
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for button_state in ["normal", "hover", "pressed", "focus", "disabled"]:
		button.add_theme_stylebox_override(button_state, StyleBoxEmpty.new())


func _footer(parent: Control) -> void:
	var line := HSeparator.new()
	line.position = Vector2(208, 891)
	line.size = Vector2(124, 1)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxLine.new()
	style.color = Color("493653")
	style.thickness = 1
	line.add_theme_stylebox_override("separator", style)
	parent.add_child(line)
	_label(parent, "R I N N E R", Rect2(140, 907, 260, 24), 9, Color("645670"), 2)


func _layout_ui() -> void:
	var factor := maxf(0.01, minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y))
	stage.size = DESIGN_SIZE
	stage.scale = Vector2.ONE * factor
	stage.position = (size - DESIGN_SIZE * factor) * 0.5
	# Fill the letterbox with the sky while keeping the illustration at design scale.
	title_art.position = -stage.position / factor
	title_art.size = size / factor
	title_material.set_shader_parameter("title_extent", title_art.size / DESIGN_SIZE)


func show_library(animated: bool = true) -> void:
	_switch_screen("songs", animated)


func show_title(animated: bool = true) -> void:
	_switch_screen("title", animated)


func go_back() -> void:
	if screen == "charts":
		show_library()
	elif screen == "songs":
		show_title()


func _view_for(target: String) -> Control:
	match target:
		"songs": return library_view
		"charts": return chart_view
	return title_view


func _switch_screen(target: String, animated: bool) -> void:
	if _switching or screen == target:
		return
	_switching = true
	if screen == "title":
		title_music.stop()
	title_touch.disabled = true
	for button in track_buttons:
		button.disabled = true
	for button in chart_buttons:
		button.disabled = true
	var previous := _view_for(screen)
	var next := _view_for(target)
	var swap := func() -> void:
		previous.hide()
		next.show()
		screen = target
		if screen == "title":
			replay_sky_intro()
			if title_music_enabled:
				title_music.play()
	var complete := func() -> void:
		_switching = false
		title_touch.visible = screen == "title"
		title_touch.disabled = false
		for index in range(track_buttons.size()):
			track_buttons[index].disabled = not str(tracks[index].error).is_empty()
		for index in range(chart_buttons.size()):
			chart_buttons[index].disabled = not str(tracks[active_track].charts[index].error).is_empty()
	if not animated:
		swap.call()
		previous.modulate.a = 1.0
		next.modulate.a = 1.0
		complete.call()
		return
	_transition = create_tween()
	_transition.tween_property(previous, "modulate:a", 0.0, 0.14)
	_transition.tween_callback(swap)
	_transition.tween_property(next, "modulate:a", 0.0, 0.0)
	_transition.tween_property(next, "modulate:a", 1.0, 0.2)
	_transition.tween_callback(complete)


func _play_track(index: int) -> void:
	if _switching or screen != "songs" or index < 0 or index >= tracks.size() or not str(tracks[index].error).is_empty():
		return
	if tracks[index].charts.size() > 1:
		show_charts(index)
	else:
		_launch_chart(str(tracks[index].charts[0].path))


func _play_chart(index: int) -> void:
	if _switching or screen != "charts" or active_track < 0:
		return
	var charts: Array = tracks[active_track].charts
	if index < 0 or index >= charts.size() or not str(charts[index].error).is_empty():
		return
	_launch_chart(str(charts[index].path))


func _launch_chart(path: String) -> void:
	_switching = true
	for button in track_buttons + chart_buttons:
		button.disabled = true
	play_requested.emit(path)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or _switching:
		return
	var viewport := get_viewport()
	var key: int = event.physical_keycode if event.physical_keycode != 0 else event.keycode
	if key in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
		viewport.set_input_as_handled()
		if screen == "title":
			show_library()
		else:
			var buttons := chart_buttons if screen == "charts" else track_buttons
			var selected := selected_chart if screen == "charts" else selected_track
			var focused := buttons.find(viewport.gui_get_focus_owner())
			if screen == "charts":
				_play_chart(focused if focused >= 0 else selected)
			else:
				_play_track(focused if focused >= 0 else selected)
	elif key in [KEY_UP, KEY_DOWN] and screen in ["songs", "charts"]:
		viewport.set_input_as_handled()
		var direction := 1 if key == KEY_DOWN else -1
		var buttons := chart_buttons if screen == "charts" else track_buttons
		var selected := selected_chart if screen == "charts" else selected_track
		for attempt in range(buttons.size()):
			selected = posmod(selected + direction, buttons.size())
			if not buttons[selected].disabled:
				buttons[selected].grab_focus()
				break
	elif key == KEY_ESCAPE and screen in ["songs", "charts"]:
		viewport.set_input_as_handled()
		go_back()
	else:
		return
