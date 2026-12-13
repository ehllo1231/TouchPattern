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
	&"rank": "랭크", &"achievement": "달성 문구 · 장식선", &"score_heading": "SCORE", &"score": "점수",
	&"accuracy_heading": "ACCURACY", &"accuracy": "정확도 (%)",
	&"combo_heading": "MAX COMBO", &"combo": "최대 콤보",
	&"PERFECT": "PERFECT", &"PERFECT_count": "PERFECT 횟수",
	&"GOOD": "GOOD", &"GOOD_count": "GOOD 횟수", &"OK": "OK", &"OK_count": "OK 횟수",
	&"MISS": "MISS", &"MISS_count": "MISS 횟수",
	&"stats_rule": "세로 구분선", &"judgments_rule": "가로 구분선",
	&"restart_icon": "RESTART 아이콘", &"restart_text": "RESTART 글씨",
	&"select_icon": "SELECT 아이콘", &"select_text": "SELECT 글씨",
}
const BRAND_SIZE := 13
const HEADING_SIZE := 22
const SCORE_SIZE := 54
const STAT_SIZE := 29
const ACHIEVEMENT_SIZE := 25

var restart_button := Action.new()
var select_button := Action.new()
var rank_art := Art.new()
var achievement_label := Label.new()
var song_label: Label
var difficulty_label: Label
var score_label: Label
var accuracy_label: Label
var combo_label: Label
var count_labels: Dictionary[String, Label] = {}

var _cover := Art.new()
var _board := Control.new()
var _achievement := ColorRect.new()
var _achievement_light := ShaderMaterial.new()
var _reveal: Tween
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
var _default_sizes: Dictionary[StringName, float] = {
	&"achievement": ACHIEVEMENT_SIZE,
	&"rank": 222.0, &"stats_rule": 43.0, &"judgments_rule": 460.0,
	&"restart_icon": 29.0, &"select_icon": 34.0, &"restart_text": 16.0, &"select_text": 16.0,
}
var _action_buttons: Dictionary[StringName, Action] = {
	&"restart_icon": restart_button, &"restart_text": restart_button,
	&"select_icon": select_button, &"select_text": select_button,
}
var _action_targets: Dictionary[StringName, Rect2] = {}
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
	_achievement.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_achievement.size = Vector2(368, 36)
	_achievement_light.shader = preload("res://scripts/ui/result_achievement.gdshader")
	_achievement.material = _achievement_light
	_achievement.hide()
	_board.add_child(_achievement)
	achievement_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	achievement_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	achievement_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_achievement.add_child(achievement_label)
	# Leave room for the font's ascenders and glow on either side of the rays.
	achievement_label.size = _achievement.size + Vector2(0, 20)
	achievement_label.position = Vector2(0, -10)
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


func present(song_title: String, difficulty_index: int, cover_path: String, session: RhythmSession, layout: GuiLayout, automatic := false, interactive := true) -> void:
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
	_show_achievement(session.achievement(), interactive)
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
	if interactive:
		# Enter can restart immediately. Show the focus marks once the player navigates.
		restart_button.grab_focus(true)


func _show_achievement(result: RhythmSession.Achievement, animate: bool) -> void:
	if _reveal != null:
		_reveal.kill()
	_achievement.visible = result != RhythmSession.Achievement.NONE
	if not _achievement.visible:
		achievement_label.text = ""
		_part_bounds.erase(&"achievement")
		return
	var perfect := result == RhythmSession.Achievement.ALL_PERFECT
	achievement_label.text = "ALL PERFECT" if perfect else "FULL COMBO"
	var light := Color("ffba3a") if perfect else Color("00e8ff")
	_achievement.color = light
	achievement_label.label_settings = AppStyle.neon_label_settings(
		AppStyle.display_font(465, 7), ACHIEVEMENT_SIZE, Color("fff6d5") if perfect else Color("b8ffff"), Color(light, 0.55))
	_achievement_light.set_shader_parameter("reveal", 0.0 if animate else 1.0)
	if animate:
		_reveal = create_tween()
		_reveal.tween_property(_achievement_light, "shader_parameter/reveal", 1.0, 0.46)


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
	# A whole-layout move needs the award's limits even in the ordinary preview.
	var factor := part_size(&"achievement") / ACHIEVEMENT_SIZE
	var extent := _achievement.size * factor
	var center := Vector2(song_x, 463.0 if wide else 425.0)
	var bounds := Rect2(center - extent * 0.5, extent)
	if _achievement.visible:
		rank_art.position.y -= 7.0
		_achievement.scale = Vector2.ONE * factor
		_achievement.position = bounds.position + _position_part(&"achievement", bounds)
	else:
		_base_bounds[&"achievement"] = bounds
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
	_place_divider(_stats_rule, &"stats_rule", Vector2(score_x, stats_y + 22.5))
	var rule_y := 310.0 if wide else 671.0
	_place_divider(_judgments_rule, &"judgments_rule", Vector2(score_x, rule_y))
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


func _place_divider(rule: TextureRect, part: StringName, center: Vector2) -> void:
	var axis := Vector2.DOWN if part == &"stats_rule" else Vector2.RIGHT
	var half := axis * part_size(part) * 0.5
	_place_rule(rule, center - half, center + half)
	# Use the visible vertical or horizontal stroke, not the unrotated texture.
	var bounds := rule.get_transform() * Rect2(Vector2.ZERO, rule.size)
	rule.position += _position_part(part, bounds)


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


func maximum_part_size(part: StringName) -> float:
	var limit := default_part_size(part) * 2.0
	if part == &"achievement":
		return floorf(ACHIEVEMENT_SIZE * PORTRAIT.x / _achievement.size.x)
	return minf(limit, _board.size.x) if part == &"judgments_rule" else limit


func part_size(part: StringName) -> float:
	var base := default_part_size(part)
	var value: float = _layout_settings.result_sizes.get(part, base)
	return clampf(value, ceilf(base * 0.5), maximum_part_size(part)) if is_finite(value) else base


func part_rect(part: StringName) -> Rect2:
	return _part_bounds.get(part, Rect2())


func board_transform() -> Transform2D:
	return _board.get_global_transform_with_canvas()


func clamp_part_offset(part: StringName, requested: Vector2) -> Vector2:
	var bounds: Rect2 = _base_bounds[part]
	var room := _board.size - bounds.size
	var minimum := room.min(Vector2.ZERO) * 0.5
	if part.ends_with("_text"):
		# Leave the caption and its keyboard focus underline inside the game.
		minimum = Vector2(6, 4)
		room -= Vector2(6, 16)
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
	# Don't let the unused reflection padding intercept marquee selections below the rank.
	var rank_bounds := rank_art.get_rect()
	rank_bounds.size.y *= 320.0 / 384.0
	rank_art.position += _position_part(&"rank", rank_bounds)
	_cover.set_grade_frame(_board.get_transform() * rank_art.get_rect())
	for part in _action_buttons:
		var button := _action_buttons[part]
		var is_text := part.ends_with("_text")
		var factor := part_size(part) / default_part_size(part)
		var bounds := button.base_part_rect(is_text, factor)
		var stock_offset := Vector2(2, -11) if is_text else Vector2.ZERO
		bounds.position += button.position + stock_offset
		var offset := _position_part(part, bounds)
		button.set_part_layout(is_text, factor, stock_offset + offset)
		# Each half of the original touch target follows its own artwork.
		var target := button.get_rect()
		var split := target.size.y * 0.6
		if is_text:
			target.position.y += split
			target.size.y -= split
		else:
			target.size.y = split
		target.position += offset
		_action_targets[part] = target.merge(part_rect(part).grow(5))
		button.hit_owner = _action_at
	_update_action_focus()


func _update_action_focus() -> void:
	# The buttons' native rects stay in their stock row even when their art moves.
	var delta := part_rect(&"select_icon").get_center() - part_rect(&"restart_icon").get_center()
	for action: Button in [restart_button, select_button]:
		var other := select_button if action == restart_button else restart_button
		var here := action.get_path_to(action)
		var there := action.get_path_to(other) if other.visible else here
		action.focus_neighbor_left = there
		action.focus_neighbor_right = there
		action.focus_next = there
		action.focus_previous = there
		var dy := delta.y if action == restart_button else -delta.y
		var row_tolerance := maxf(2.0, absf(delta.x) * 0.12)
		action.focus_neighbor_top = there if dy < -row_tolerance else here
		action.focus_neighbor_bottom = there if dy > row_tolerance else here


func _action_at(point: Vector2) -> Action:
	var nearest: Action
	var distance := INF
	for part in _action_targets:
		var button := _action_buttons[part]
		if not button.visible or not _action_targets[part].has_point(point):
			continue
		var rect := part_rect(part)
		var gap := point.distance_squared_to(point.clamp(rect.position, rect.end))
		if gap <= distance:
			nearest = button
			distance = gap
	return nearest
