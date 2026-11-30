class_name TimingReadout
extends Control

const BASE_SIZE := Vector2(260, 60)
const FAST_COLOR := Color("80b9ff")
const SLOW_COLOR := Color("ff7886")

var value_label := AppStyle.label("", 25)
var visuals_paused := false:
	set(value):
		visuals_paused = value
		if _fade != null and _fade.is_valid():
			if value:
				_fade.pause()
			else:
				_fade.play()
var _fade: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(value_label)
	value_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()


func show_judgment(kind: String, offset: float, fade_out: bool = true) -> void:
	if kind not in ["PERFECT", "GOOD", "OK"]:
		clear()
		return
	var milliseconds := roundi(offset)
	var color := AppStyle.TEXT
	if milliseconds < 0:
		value_label.text = "FAST %dms" % milliseconds
		color = FAST_COLOR
	elif milliseconds > 0:
		value_label.text = "SLOW +%dms" % milliseconds
		color = SLOW_COLOR
	else:
		value_label.text = "ON TIME 0ms"
	value_label.add_theme_color_override("font_color", color)
	if _fade != null:
		_fade.kill()
		_fade = null
	modulate.a = 1.0
	show()
	if not fade_out:
		return
	_fade = create_tween()
	_fade.tween_interval(0.45)
	_fade.tween_property(self, "modulate:a", 0.0, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade.tween_callback(hide)
	if visuals_paused:
		_fade.pause()


func clear() -> void:
	if _fade != null:
		_fade.kill()
		_fade = null
	value_label.text = ""
	hide()
