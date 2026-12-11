extends VBoxContainer

signal changed

const Difficulty := preload("res://scripts/ui/chart_difficulty.gd")
const COLOR_NAMES := ["청록", "보라", "주황 · 2박", "빨강 · 1박"]

var chart: Dictionary
var choices: Array[Button] = []
var level := LineEdit.new()
var level_error := AppStyle.label("레벨은 1 이상의 정수로 입력해 주세요.", 12, AppStyle.RED)


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	add_child(AppStyle.label("곡 선택 난이도", 20))
	var card := AppStyle.card()
	add_child(card)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 8)
	card.add_child(fields)
	fields.add_child(AppStyle.label("등급", 13, AppStyle.MUTED))
	var row := HBoxContainer.new()
	fields.add_child(row)
	var group := ButtonGroup.new()
	for index in Difficulty.IDS.size():
		var button := Button.new()
		var accent: Color = Difficulty.COLORS[index]
		button.text = "%s\n%s" % [Difficulty.LABELS[index], COLOR_NAMES[index]]
		button.accessibility_name = "%s · %s" % [Difficulty.LABELS[index], COLOR_NAMES[index]]
		button.toggle_mode = true
		button.button_group = group
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 68
		button.add_theme_font_size_override("font_size", 16)
		button.add_theme_color_override("font_color", accent)
		button.add_theme_color_override("font_hover_color", accent.lightened(0.2))
		button.add_theme_color_override("font_pressed_color", AppStyle.BG)
		button.add_theme_color_override("font_hover_pressed_color", AppStyle.BG)
		button.add_theme_stylebox_override("normal", AppStyle.box(AppStyle.BG, 9, AppStyle.LINE))
		button.add_theme_stylebox_override("hover", AppStyle.box(AppStyle.PANEL.lerp(accent, 0.12), 9, accent))
		button.add_theme_stylebox_override("pressed", AppStyle.box(accent, 9, accent))
		button.add_theme_stylebox_override("hover_pressed", AppStyle.box(accent.lightened(0.1), 9, accent))
		button.pressed.connect(_choose.bind(index))
		choices.append(button)
		row.add_child(button)
	var level_field := VBoxContainer.new()
	level_field.add_theme_constant_override("separation", 4)
	fields.add_child(level_field)
	level_field.add_child(AppStyle.label("레벨", 13, AppStyle.MUTED))
	level.placeholder_text = "미지정"
	level.accessibility_name = "난이도 레벨"
	level.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	level.custom_minimum_size.x = 144
	level.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	level.text_changed.connect(_change_level)
	level_field.add_child(level)
	level_field.add_child(level_error)
	level_error.hide()


func bind_chart(data: Dictionary) -> void:
	chart = data
	var selected := Difficulty.index_of(data)
	for index in choices.size():
		choices[index].set_pressed_no_signal(index == selected)
	_refresh_level_text()
	level_error.hide()


func _refresh_level_text() -> void:
	var number := Difficulty.level_of(chart)
	level.text = str(number) if number > 0 else ""


func _choose(index: int) -> void:
	if chart.get("difficulty") != Difficulty.IDS[index]:
		chart.difficulty = Difficulty.IDS[index]
		changed.emit()


func _change_level(value: String) -> void:
	if value.is_empty():
		level_error.hide()
		if chart.erase("difficulty_level"):
			changed.emit()
		return
	var number := value.to_int()
	if not value.is_valid_int() or number < 1 or value.lstrip("0") != str(number) or number > Difficulty.MAX_EXACT_LEVEL:
		_refresh_level_text()
		level.caret_column = level.text.length()
		level_error.text = "이 숫자는 채보에 정확히 저장할 수 있는 범위를 넘었어요." if number > Difficulty.MAX_EXACT_LEVEL else "레벨은 1 이상의 정수로 입력해 주세요."
		level_error.show()
		return
	level_error.hide()
	if chart.get("difficulty_level") != number:
		chart.difficulty_level = number
		changed.emit()
