extends Control

signal restart_requested
signal select_requested

const Art = preload("res://scripts/ui/result_art.gd")
const Action = preload("res://scripts/ui/pause_action.gd")
const Difficulty = preload("res://scripts/ui/chart_difficulty.gd")
const Records = preload("res://scripts/core/best_records.gd")
const INK := Color("f6f5ff")
const JUDGMENTS := ["PERFECT", "GOOD", "OK", "MISS"]
const PORTRAIT := Vector2(540, 960)
const LANDSCAPE := Vector2(940, 540)
const PART_NAMES := {
	&"brand": "RINNER · 장식선", &"heading": "RESULT", &"song": "곡명", &"difficulty": "난이도",
	&"rank": "랭크", &"score_heading": "SCORE", &"score": "점수",
	&"accuracy_heading": "ACCURACY", &"accuracy": "정확도 (%)",
	&"combo_heading": "MAX COMBO", &"combo": "최대 콤보",
	&"PERFECT": "PERFECT", &"PERFECT_count": "PERFECT 횟수",
	&"GOOD": "GOOD", &"GOOD_count": "GOOD 횟수", &"OK": "OK", &"OK_count": "OK 횟수",
	&"MISS": "MISS", &"MISS_count": "MISS 횟수", &"restart_text": "RESTART", &"select_text": "SELECT",
}
const BRAND_SIZE := 13
const HEADING_SIZE := 22
const SCORE_SIZE := 54
const STAT_SIZE := 29

var restart_button := Action.new()
var select_button := Action.new()
var rank_art := Art.new()
var song_label: Label
var difficulty_label: Label
var score_label: Label
var accuracy_label: Label
var combo_label: Label
var count_labels: Dictionary[String, Label] = {}

var _cover := Art.new()
var _board := Control.new()
var _brand: Label
var heading_label: Label
var _score_heading: Label
var _accuracy_heading: Label
var _combo_heading: Label
var _judgment_names: Dictionary[String, Label] = {}
var _left_rule: TextureRect
var _right_rule: TextureRect
var _stats_rule: TextureRect
var _judgments_rule: TextureRect
var _contacts: Dictionary[int, bool] = {}
var _labels: Dictionary[StringName, Label] = {}
var _default_sizes: Dictionary[StringName, float] = {&"rank": 222.0, &"restart_text": 16.0, &"select_text": 16.0}
var _base_bounds: Dictionary[StringName, Rect2] = {}
var _part_bounds: Dictionary[StringName, Rect2] = {}
var _layout_settings := GuiLayout.new()
var _rank := ""


func _init() -> void:
	name = "ResultScreen"
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_cover)
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_board)
	_brand = _label("RINNER", BRAND_SIZE, 380, 8)
	_brand.add_theme_font_override("font", AppStyle.game_font(390, 8))
	heading_label = _label("RESULT", HEADING_SIZE, 325, 16)
	song_label = _label("", 37, 300, 4)
	song_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	song_label.max_lines_visible = 2
	song_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	difficulty_label = _label("", 17, 570, 8)
	rank_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.add_child(rank_art)
	_score_heading = _label("SCORE", 21, 470, 6)
	score_label = _label("", SCORE_SIZE, 230, 10)
	_accuracy_heading = _label("ACCURACY", 16, 375, 3)
	_combo_heading = _label("MAX COMBO", 16, 375, 3)
	accuracy_label = _label("", STAT_SIZE, 290, 4)
	combo_label = _label("", STAT_SIZE, 290, 4)
	_labels = {&"brand": _brand, &"heading": heading_label, &"song": song_label, &"difficulty": difficulty_label,
		&"score_heading": _score_heading, &"score": score_label, &"accuracy_heading": _accuracy_heading,
		&"accuracy": accuracy_label, &"combo_heading": _combo_heading, &"combo": combo_label}
	for kind: String in JUDGMENTS:
		var tint: Color = AppStyle.RED if kind == "MISS" else TileFeedback.COLORS[kind]
		_judgment_names[kind] = _label(kind, 16, 495, 1, tint)
		count_labels[kind] = _label("", STAT_SIZE, 325, 2, tint)
		_labels[kind] = _judgment_names[kind]
		_labels[kind + "_count"] = count_labels[kind]
	for part in _labels:
		_default_sizes[part] = _labels[part].get_theme_font_size("font_size")
	_left_rule = _rule(0.0, 0.68)
	_right_rule = _rule(0.68, 0.0)
	_stats_rule = _rule(0.63, 0.63)
	_judgments_rule = _rule(0.0, 0.0)
	_board.add_child(restart_button)
	_board.add_child(select_button)
	restart_button.configure("restart", true)
	select_button.configure("select", true)
	restart_button.pressed.connect(func(): restart_requested.emit())
	select_button.pressed.connect(func(): select_requested.emit())
	resized.connect(_layout)
	visibility_changed.connect(_cancel_hidden_actions)


func _label(words: String, font_size: int, weight: int, tracking: int, tint := INK) -> Label:
	var label := AppStyle.label(words, font_size, tint)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", AppStyle.display_font(weight, tracking))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.clip_text = true
	_board.add_child(label)
	return label


func _rule(start_alpha: float, end_alpha: float) -> TextureRect:
	var color := Color("9687f1")
	var ramp := GradientTexture1D.new()
	ramp.gradient = Gradient.new()
	ramp.gradient.offsets = PackedFloat32Array([0.0, 0.30, 0.70, 1.0])
	ramp.gradient.colors = PackedColorArray([Color(color, start_alpha),
		Color(color, lerpf(start_alpha, 0.65, 0.70)), Color(color, lerpf(end_alpha, 0.65, 0.70)), Color(color, end_alpha)])
	var rule := TextureRect.new()
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.texture = ramp
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.add_child(rule)
	return rule


func present(song_title: String, difficulty_index: int, cover_path: String, session: RhythmSession, layout: GuiLayout, automatic := false, focus_actions := true) -> void:
	_layout_settings = layout
	heading_label.text = "RESULT · AUTO" if automatic else "RESULT"
	var heading_face := AppStyle.game_font(340, 6 if automatic else 17)
	heading_face.variation_transform = Transform2D.IDENTITY.scaled(Vector2(1.085, 1.0))
	heading_label.add_theme_font_override("font", heading_face)
	song_label.text = song_title
	difficulty_label.visible = difficulty_index >= 0 and difficulty_index < Difficulty.LABELS.size()
	if difficulty_label.visible:
		difficulty_label.text = Difficulty.LABELS[difficulty_index].to_upper()
		difficulty_label.add_theme_color_override("font_color", Difficulty.COLORS[difficulty_index])
	var accuracy := session.accuracy()
	_rank = Records.rank_for(accuracy)
	_cover.set_cover(cover_path)
	rank_art.set_grade(_rank, layout.rank_color(_rank), layout.result_rank_reflection, true)
	score_label.text = AppStyle.score_text(session.score)
	accuracy_label.text = "%.1f%%" % accuracy
	combo_label.text = str(session.max_combo)
	for kind: String in JUDGMENTS:
		count_labels[kind].text = str(session.counts[kind])
	show()
	_layout()
	# The result is created while hidden. Sample the text at the visible board's
	# final transform, including the extra scale used for the landscape layout.
	_board.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_ENABLED
	var other := select_button if select_button.visible else restart_button
	for action in [restart_button, other]:
		var neighbor: Button = other if action == restart_button else restart_button
		for side in [SIDE_LEFT, SIDE_RIGHT]:
			action.set_focus_neighbor(side, action.get_path_to(neighbor))
		action.focus_next = action.get_path_to(neighbor)
		action.focus_previous = action.focus_next
	if focus_actions:
		# Enter can restart immediately. Show the focus marks once the player navigates.
		restart_button.grab_focus(true)


func apply_gui_layout(layout: GuiLayout) -> void:
	_layout_settings = layout
	if not _rank.is_empty():
		rank_art.set_grade(_rank, layout.rank_color(_rank), layout.result_rank_reflection, true)
	_layout()


func _cancel_hidden_actions() -> void:
	_contacts.clear()
	var blocked := not is_visible_in_tree()
	if blocked:
		_board.oversampling_with_scale = CanvasItem.OVERSAMPLING_WITH_SCALE_DISABLED
	restart_button.disabled = blocked
	select_button.disabled = blocked


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventScreenTouch:
		return
	if event.pressed and not event.canceled:
		_contacts[event.index] = true
	else:
		_contacts.erase(event.index)
	# Cancel the pressed action when fingers overlap. Keep the controls enabled
	# for releases so BaseButton also clears its captured touch index.
	if _contacts.size() > 1 or event.canceled:
		restart_button.disabled = true
		select_button.disabled = true
		restart_button.disabled = false
		select_button.disabled = false
		if event.pressed:
			get_viewport().set_input_as_handled()


func _layout() -> void:
	if not is_inside_tree() or size.x < 1.0 or size.y < 1.0:
		return
	var wide := size.x > size.y * 1.16
	var design := LANDSCAPE if wide else PORTRAIT
	var unit := minf(size.x / design.x, size.y / design.y)
	_board.size = design
	_board.scale = Vector2.ONE * unit
	_board.position = (size - design * unit) * 0.5
	var song_x := 233.0 if wide else 270.0
	var score_x := 681.0 if wide else 270.0
	var brand_y := 50.0 if wide else 38.0
	_center(_brand, song_x - 1, brand_y - 1, 120, 30)
	_center(heading_label, song_x - 5.5, 84.0 if wide else 72.0, 290, 43)
	var rule_y_top := brand_y - 0.5
	_place_rule(_left_rule, Vector2(song_x - 156, rule_y_top), Vector2(song_x - 56, rule_y_top))
	_place_rule(_right_rule, Vector2(song_x + 61, rule_y_top), Vector2(song_x + 156, rule_y_top))
	_left_rule.size.y = 1.15
	_right_rule.size.y = 1.15
	var song_width := 398.0 if wide else 487.0
	_fit_song(song_width)
	_center(song_label, song_x, 155.0 if wide else 151.0, song_width, 78)
	_center(difficulty_label, song_x, 210.0 if wide else 195.0, 270, 34)
	var rank_height := 211.0 if wide else 222.0
	rank_art.size = Vector2(rank_height * 320.0 / 384.0, rank_height)
	rank_art.position = Vector2(song_x - rank_art.size.x * 0.5, 254.0 if wide else 229.0)
	_center(_score_heading, score_x, 97.0 if wide else 471.0, 220, 38)
	_fit_value(score_label, SCORE_SIZE, 435)
	_center(score_label, score_x, 153.0 if wide else 522.0, 464, 84)
	var left_x := score_x - 109.0
	var right_x := score_x + 109.0
	var stats_y := 236.0 if wide else 595.0
	_center(_accuracy_heading, left_x, stats_y, 194, 30)
	_center(_combo_heading, right_x, stats_y, 194, 30)
	_fit_value(combo_label, STAT_SIZE, 184)
	_center(accuracy_label, left_x, stats_y + 34, 193, 47)
	_center(combo_label, right_x, stats_y + 34, 193, 47)
	_place_rule(_stats_rule, Vector2(score_x, stats_y + 1), Vector2(score_x, stats_y + 44))
	var rule_y := 310.0 if wide else 671.0
	_place_rule(_judgments_rule, Vector2(score_x - 230, rule_y), Vector2(score_x + 230, rule_y))
	for i in JUDGMENTS.size():
		var kind: String = JUDGMENTS[i]
		var x := score_x + 6.0 + (float(i) - 1.5) * 113.0
		_center(_judgment_names[kind], x, rule_y + 33, 110, 32)
		_fit_value(count_labels[kind], STAT_SIZE, 103)
		_center(count_labels[kind], x, rule_y + 68, 108, 46)
	var split := 116.0 if select_button.visible else 0.0
	var icon_y := 440.0 if wide else 836.0
	var actions_x := score_x + 5.0 if select_button.visible else score_x
	_place_action(restart_button, Vector2(actions_x - split, icon_y))
	_place_action(select_button, Vector2(actions_x + split, icon_y))
	_layout_parts()


func _center(node: Control, x: float, y: float, width: float, height: float) -> void:
	var label := node as Label
	if label != null:
		var face := label.get_theme_font("font") as FontVariation
		x += face.spacing_glyph * 0.5
	node.size = Vector2(width, height)
	node.position = Vector2(x - width * 0.5, y - height * 0.5)


func _place_rule(rule: TextureRect, start: Vector2, end: Vector2) -> void:
	rule.position = start
	rule.size = Vector2(start.distance_to(end), 1.30)
	rule.rotation = (end - start).angle()
	if is_equal_approx(start.x, end.x):
		rule.position.x += 1.0


func _fit_song(width: float) -> void:
	var face := song_label.get_theme_font("font")
	var points := 37
	if face.get_string_size(song_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x > width:
		points = 26
		while points > 18 and face.get_multiline_string_size(song_label.text, HORIZONTAL_ALIGNMENT_CENTER, width, points).y > 75.0:
			points -= 1
	song_label.add_theme_font_size_override("font_size", points)


func _fit_value(label: Label, preferred: int, available: float) -> void:
	var face := label.get_theme_font("font")
	var points := preferred
	while points > 10 and face.get_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, points).x > available:
		points -= 1
	label.add_theme_font_size_override("font_size", points)


func _place_action(button: Action, icon_center: Vector2) -> void:
	button.size = Vector2(162, 118)
	button.position = icon_center - button.icon_center_in_target()


func default_part_size(part: StringName) -> float:
	return _default_sizes[part]


func part_size(part: StringName) -> float:
	var base := default_part_size(part)
	var value: float = _layout_settings.result_sizes.get(part, base)
	return clampf(value, ceilf(base * 0.5), base * 2.0) if is_finite(value) else base


func part_rect(part: StringName) -> Rect2:
	return _part_bounds.get(part, Rect2())


func board_transform() -> Transform2D:
	return _board.get_global_transform_with_canvas()


func clamp_part_offset(part: StringName, requested: Vector2) -> Vector2:
	var bounds: Rect2 = _base_bounds[part]
	var room := _board.size - bounds.size
	var minimum := room.min(Vector2.ZERO) * 0.5
	return (bounds.position + requested).clamp(minimum, room.max(minimum)) - bounds.position


func _position_part(part: StringName, bounds: Rect2) -> Vector2:
	_base_bounds[part] = bounds
	var offset: Vector2 = _layout_settings.result_offsets.get(part, Vector2.ZERO)
	offset = clamp_part_offset(part, offset if offset.is_finite() else Vector2.ZERO)
	_part_bounds[part] = Rect2(bounds.position + offset, bounds.size)
	return offset


func _layout_parts() -> void:
	for part in _labels:
		var label := _labels[part]
		var factor := part_size(part) / default_part_size(part)
		var font := label.get_theme_font("font")
		var px := label.get_theme_font_size("font_size")
		var ink := font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, -1, px)
		if label == song_label:
			ink = font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_CENTER, label.size.x, px)
		ink = ink.min(label.size)
		factor = minf(factor, _board.size.x / maxf(1.0, ink.x))
		var center := label.position + label.size * 0.5
		var bounds := Rect2(center - ink * factor * 0.5, ink * factor)
		if part == &"brand":
			# Both hairlines belong to the wordmark and move about its center.
			for rule in [_left_rule, _right_rule]:
				rule.position = center + (rule.position - center) * factor
				rule.scale = Vector2.ONE * factor
				bounds = bounds.merge(Rect2(rule.position, rule.size * factor))
		var offset := _position_part(part, bounds)
		label.pivot_offset = label.size * 0.5
		label.scale = Vector2.ONE * factor
		label.position += offset
		if part == &"brand":
			_left_rule.position += offset
			_right_rule.position += offset
	var rank_center := rank_art.get_rect().get_center()
	rank_art.size *= part_size(&"rank") / default_part_size(&"rank")
	rank_art.position = rank_center - rank_art.size * 0.5
	rank_art.position += _position_part(&"rank", rank_art.get_rect())
	_cover.set_grade_frame(_board.get_transform() * rank_art.get_rect())
	for part: StringName in [&"restart_text", &"select_text"]:
		var button := restart_button if part == &"restart_text" else select_button
		var factor := part_size(part) / default_part_size(part)
		var bounds := button.base_part_rect(true, factor)
		var stock_offset := Vector2(2, -11)
		bounds.position += button.position + stock_offset
		button.set_part_layout(true, factor, stock_offset + _position_part(part, bounds))
	var custom_actions := false
	for part: StringName in [&"restart_text", &"select_text"]:
		custom_actions = custom_actions or _layout_settings.result_offsets.has(part) or _layout_settings.result_sizes.has(part)
	for button in [restart_button, select_button]:
		button.hit_owner = _action_at if custom_actions else Callable()


func _action_at(point: Vector2) -> Action:
	var nearest: Action
	var distance := INF
	for part: StringName in [&"restart_text", &"select_text"]:
		var button := restart_button if part == &"restart_text" else select_button
		if not button.visible:
			continue
		var icon := button.base_part_rect(false, 1.0)
		icon.position += button.position
		var caption := part_rect(part)
		var split := button.size.y * 0.6
		var icon_target := Rect2(button.position, Vector2(button.size.x, split))
		var text_target := Rect2(button.position + Vector2(0, split), button.size - Vector2(0, split))
		text_target.position += caption.position - _base_bounds[part].position
		for rect: Rect2 in [icon, caption]:
			var padded := icon_target if rect == icon else text_target
			if not padded.merge(rect.grow(5)).has_point(point):
				continue
			var gap := point.distance_squared_to(point.clamp(rect.position, rect.end))
			if gap <= distance:
				nearest = button
				distance = gap
	return nearest
