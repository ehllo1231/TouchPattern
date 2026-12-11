extends RefCounted

var chart := {}
var _ruler_times: Dictionary[float, String] = {}


func bind_chart(data: Dictionary) -> void:
	chart = data
	_ruler_times.clear()


func ruler_time(beat: float) -> String:
	if not _ruler_times.has(beat):
		_ruler_times[beat] = at_beat(beat)
	return _ruler_times[beat]


func at_beat(beat: float) -> String:
	return format_seconds(TouchChart.beat_to_seconds(chart, beat))


static func format_seconds(seconds: float) -> String:
	var whole := maxi(0, floori(seconds + 0.000000001))
	return "%d:%02d" % [whole / 60, whole % 60]
