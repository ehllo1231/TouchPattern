class_name PatternStrip
extends ScrollContainer

signal phrase_selected(index: int, response: bool)

const RULER_HEIGHT := 20.0
const SongTime = preload("res://scripts/ui/editor_song_time.gd")

var song_time: SongTime
var selected := 0
var response_selected := false
var thumbnails: Array[PatternThumbnail] = []
var response_thumbnails: Array[PatternThumbnail] = []
var _track := Control.new()
var _reveal_pending := false
var _layout_revision := 0


func _ready() -> void:
	custom_minimum_size.y = RULER_HEIGHT + PatternThumbnail.PREVIEW_HEIGHT + 16.0
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll_horizontal_by_default = true
	follow_focus = true
	_track.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_track.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_track)
	_track.draw.connect(_draw_ruler)
	get_h_scroll_bar().value_changed.connect(func(_value: float): _track.queue_redraw())
	resized.connect(_track.queue_redraw)


func set_phrases(phrases: Array, audio_end_beat: float = INF) -> void:
	while thumbnails.size() > phrases.size():
		for thumbnail: PatternThumbnail in [thumbnails.pop_back(), response_thumbnails.pop_back()]:
			_track.remove_child(thumbnail)
			thumbnail.queue_free()
	var end_beat := 0.0
	for index in phrases.size():
		if index == thumbnails.size():
			thumbnails.append(_make_thumbnail(index, false))
			response_thumbnails.append(_make_thumbnail(index, true))
		var phrase: Dictionary = phrases[index]
		var response_end := float(phrase.response_beat) + float(phrase.length_beats)
		var ends_audio := is_finite(audio_end_beat) and is_equal_approx(audio_end_beat, response_end)
		thumbnails[index].set_phrase(phrase, index, false, ends_audio)
		response_thumbnails[index].set_phrase(phrase, index, true, ends_audio)
		thumbnails[index].position = Vector2(float(phrase.show_beat) * PatternThumbnail.PIXELS_PER_BEAT, RULER_HEIGHT)
		response_thumbnails[index].position = Vector2(float(phrase.response_beat) * PatternThumbnail.PIXELS_PER_BEAT, RULER_HEIGHT)
		end_beat = maxf(end_beat, response_end)
	_track.custom_minimum_size = Vector2(end_beat * PatternThumbnail.PIXELS_PER_BEAT, RULER_HEIGHT + PatternThumbnail.PREVIEW_HEIGHT)
	_layout_revision += 1
	_track.queue_redraw()


func _make_thumbnail(index: int, response: bool) -> PatternThumbnail:
	var thumbnail := PatternThumbnail.new()
	thumbnail.pressed.connect(_on_thumbnail_pressed.bind(index, response))
	_track.add_child(thumbnail)
	return thumbnail


func _draw_ruler() -> void:
	var scale_x := PatternThumbnail.PIXELS_PER_BEAT
	var first := maxi(0, floori(scroll_horizontal / scale_x))
	var last := floori(minf(scroll_horizontal + size.x, _track.custom_minimum_size.x) / scale_x)
	var font := get_theme_default_font()
	for beat in range(first, last + 1):
		var x := beat * scale_x
		var major := beat % 4 == 0
		_track.draw_line(Vector2(x, 15 if major else RULER_HEIGHT - 2), Vector2(x, _track.size.y), AppStyle.LINE if major else Color("192532"))
		if major:
			var label := "%d박" % beat
			if song_time != null and not song_time.chart.is_empty():
				label += "  ·  " + song_time.ruler_time(beat)
			var label_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
			var label_x := minf(x + 3, _track.size.x - label_width)
			if label_x >= scroll_horizontal and label_x + label_width <= scroll_horizontal + size.x:
				_track.draw_string(font, Vector2(label_x, 14), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, AppStyle.MUTED)


func refresh_ruler() -> void:
	_track.queue_redraw()


func select(index: int, response: bool = false) -> void:
	if index < 0 or index >= thumbnails.size():
		return
	if selected >= 0 and selected < thumbnails.size():
		thumbnails[selected].set_pressed_no_signal(false)
		response_thumbnails[selected].set_pressed_no_signal(false)
	selected = index
	response_selected = response
	thumbnails[selected].set_pressed_no_signal(true)
	response_thumbnails[selected].set_pressed_no_signal(true)
	if not _reveal_pending:
		_reveal_pending = true
		_reveal_selection.call_deferred()


func _reveal_selection() -> void:
	if not is_inside_tree():
		_reveal_pending = false
		return
	# Wait until the scroll range includes newly appended phrases.
	var revision := _layout_revision
	await get_tree().process_frame
	while is_inside_tree() and revision != _layout_revision:
		revision = _layout_revision
		await get_tree().process_frame
	_reveal_pending = false
	if is_inside_tree() and selected >= 0 and selected < thumbnails.size():
		var thumbnail := response_thumbnails[selected] if response_selected else thumbnails[selected]
		if thumbnail.size.x > size.x:
			scroll_horizontal = int(thumbnail.position.x)
		else:
			ensure_control_visible(thumbnail)


func _on_thumbnail_pressed(index: int, response: bool) -> void:
	select(index, response)
	phrase_selected.emit(index, response)
