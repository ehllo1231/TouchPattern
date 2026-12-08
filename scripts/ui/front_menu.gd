class_name FrontMenu
extends Control

signal play_requested(chart_path: String)

const DESIGN_SIZE := Vector2(540, 960)
const BACKDROP_SHADER = preload("res://scripts/ui/game_backdrop.gdshader")
const COVER_SHADER = preload("res://scripts/ui/song_cover.gdshader")

var initial_chart := ""
var songs_root := SongLibrary.ROOT
var screen := "title"
var tracks: Array[Dictionary] = []
var chart_buttons: Array[Button] = []
var dial := preload("res://scripts/ui/song_dial.gd").new()
var song_title_label: Label
var song_meta_label: Label
var cover_layer := Control.new()
var cover := TextureRect.new()
var previous_cover := TextureRect.new()
var stage := Control.new()
var title_view := Control.new()
var library_view := Control.new()
var chart_view := Control.new()
var chart_scroller := ScrollContainer.new()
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
var return_song_directory := ""
var chart_song_title: Label
var chart_count: Label
var selected_track := -1
var selected_chart := 0
var active_track := -1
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
	_build_back(library_view, back_button)
	back_button.tooltip_text = "타이틀로"
	back_button.accessibility_name = "타이틀로 돌아가기"
	song_title_label = _build_song_title(library_view)
	song_meta_label = _build_song_caption(library_view)
	library_view.add_child(dial)
	dial.position = Vector2(26, 548)
	dial.size = Vector2(488, 350)
	var titles := PackedStringArray()
	var restore_index := 0
	for index in tracks.size():
		titles.append(str(tracks[index].title))
		if not return_song_directory.is_empty() and tracks[index].get("directory") == return_song_directory:
			restore_index = index
	dial.set_titles(titles)
	if not titles.is_empty():
		dial.select_index(restore_index, false)
	dial.selection_changed.connect(_show_song_details)
	dial.settled.connect(_on_dial_settled)
	dial.activated.connect(_play_track)
	_show_song_details(dial.selected)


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


func _show_song_details(index: int) -> void:
	selected_track = index
	if index < 0 or tracks.is_empty():
		song_title_label.text = "등록된 곡이 없어요"
		song_meta_label.text = ""
		return
	var song := tracks[index]
	_set_title_text(song_title_label, str(song.title))
	if not str(song.error).is_empty():
		song_meta_label.text = str(song.error)
		return
	var seconds := ceili(song.duration)
	song_meta_label.text = "%d BPM  ·  %d:%02d" % [roundi(song.bpm), seconds / 60, seconds % 60]


func _on_dial_settled(index: int) -> void:
	if screen == "songs" and not _switching:
		_request_cover(index)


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
		back.draw_circle(center, 21, Color("1313188a"), true, -1.0, true)
		back.draw_polyline(PackedVector2Array([center + Vector2(3, -8), center + Vector2(-5, 0), center + Vector2(3, 8)]), Color("eeeaf3"), 2.5, true)
	)
	back.pressed.connect(go_back)
	view.add_child(back)


func _build_song_title(view: Control) -> Label:
	var label := _label(view, "", Rect2(42, 360, 382, 107), 36, Color("faf8fb"), 0, 560)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.max_lines_visible = 2
	_shadow_caption(label)
	return label


func _set_title_text(label: Label, title: String) -> void:
	# Keep a slightly long title on one line; longer names still get two readable lines.
	var width := label.get_theme_font("font").get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 36).x
	var font_size := clampi(floori(36.0 * label.size.x / maxf(1.0, width)), 28, 36)
	label.add_theme_font_size_override("font_size", font_size)
	label.text = title


func _build_song_caption(view: Control) -> Label:
	var label := _label(view, "", Rect2(44, 474, 350, 34), 18, Color("e7e3e9"), 0, 450)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_shadow_caption(label)
	return label


func _shadow_caption(label: Label) -> void:
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.9))
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.add_theme_constant_override("shadow_outline_size", 3)


func _setup_list(view: Control, scroller: ScrollContainer, content: VBoxContainer) -> void:
	scroller.position = Vector2(44, 546)
	scroller.size = Vector2(452, 346)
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
	content.add_theme_constant_override("separation", 10)
	scroller.add_child(content)


func _chart_button() -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(0, 84)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL
	# Let the parent ScrollContainer receive touch drags over a chart choice.
	button.mouse_filter = Control.MOUSE_FILTER_PASS
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for button_state in ["normal", "hover", "pressed", "disabled"]:
		var border := Color("655f6c")
		var fill := Color("16151cdd")
		if button_state == "hover":
			border = Color("d9d4df")
			fill = Color("211b30")
		elif button_state == "pressed":
			border = Color.WHITE
		button.add_theme_stylebox_override(button_state, AppStyle.box(fill, 5, border))
	button.add_theme_stylebox_override("focus", AppStyle.box(Color.TRANSPARENT, 5, Color("e3daeb")))
	return button


func _build_chart_picker() -> void:
	_build_back(chart_view, chart_back_button)
	chart_back_button.tooltip_text = "곡 선택으로"
	chart_back_button.accessibility_name = "곡 선택으로 돌아가기"
	chart_song_title = _build_song_title(chart_view)
	chart_count = _build_song_caption(chart_view)
	_setup_list(chart_view, chart_scroller, chart_list)


func show_charts(index: int, animated: bool = true) -> void:
	if _switching or index < 0 or index >= tracks.size():
		return
	dial.select_index(index, false)
	_request_cover(index, animated)
	active_track = index
	selected_chart = 0
	_set_title_text(chart_song_title, str(tracks[index].title))
	var charts: Array = tracks[index].charts
	chart_count.text = "채보 선택  ·  %d개" % charts.size()
	for child in chart_list.get_children():
		chart_list.remove_child(child)
		child.queue_free()
	chart_buttons.clear()
	for chart_index in range(charts.size()):
		var entry: Dictionary = charts[chart_index]
		var button := _chart_button()
		button.tooltip_text = str(entry.name)
		button.accessibility_name = str(entry.name)
		button.pressed.connect(_play_chart.bind(chart_index))
		button.focus_entered.connect(func() -> void: selected_chart = chart_index)
		chart_list.add_child(button)
		chart_buttons.append(button)
		var name_label := _label(button, str(entry.name), Rect2(20, 6, 390, 43), 22, Color("f5f1fb"))
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		var detail := str(entry.error)
		if detail.is_empty():
			detail = "%d BPM  ·  %d 패턴  ·  %d 노트" % [roundi(entry.bpm), int(entry.phrases), int(entry.notes)]
		else:
			button.disabled = true
		_label(button, detail, Rect2(21, 49, 394, 28), 14, Color("d2cdda")).horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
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


func _layout_ui() -> void:
	var factor := maxf(0.01, minf(size.x / DESIGN_SIZE.x, size.y / DESIGN_SIZE.y))
	stage.size = DESIGN_SIZE
	stage.scale = Vector2.ONE * factor
	stage.position = (size - DESIGN_SIZE * factor) * 0.5
	for back: Button in [back_button, chart_back_button]:
		back.position = -stage.position / factor + Vector2(12, 16)
	# Fill the letterbox with the sky while keeping the illustration at design scale.
	title_art.position = -stage.position / factor
	title_art.size = size / factor
	title_material.set_shader_parameter("title_extent", title_art.size / DESIGN_SIZE)
	for image: TextureRect in [cover, previous_cover]:
		image.material.set_shader_parameter("view_size", size.max(Vector2.ONE))


func show_library(animated: bool = true) -> void:
	if _switching or screen == "songs":
		return
	_request_cover(dial.selected, animated)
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
	dial.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dial.focus_mode = Control.FOCUS_NONE
	for button in chart_buttons:
		button.disabled = true
	var previous := _view_for(screen)
	var next := _view_for(target)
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
	if target == "title":
		_transition.parallel().tween_property(cover_layer, "modulate:a", 0.0, 0.14)
	_transition.tween_callback(swap)
	_transition.tween_property(next, "modulate:a", 0.0, 0.0)
	_transition.tween_property(next, "modulate:a", 1.0, 0.2)
	if leaving_title:
		_transition.parallel().tween_property(cover_layer, "modulate:a", 1.0, 0.2)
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
	for button in chart_buttons:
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
		elif screen == "charts":
			var focused := chart_buttons.find(viewport.gui_get_focus_owner())
			_play_chart(focused if focused >= 0 else selected_chart)
		else:
			_play_track(selected_track)
	elif key in [KEY_UP, KEY_DOWN] and screen in ["songs", "charts"]:
		viewport.set_input_as_handled()
		var direction := 1 if key == KEY_DOWN else -1
		if screen == "songs":
			dial.move_selection(direction)
		else:
			var selected := selected_chart
			for attempt in range(chart_buttons.size()):
				selected = posmod(selected + direction, chart_buttons.size())
				if not chart_buttons[selected].disabled:
					chart_buttons[selected].grab_focus()
					break
	elif key == KEY_ESCAPE and screen in ["songs", "charts"]:
		viewport.set_input_as_handled()
		go_back()
	else:
		return
