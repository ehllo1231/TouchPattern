class_name GuiLayout
extends Resource

const PATH := "res://assets/ui/gui_layout.tres"
const DEFAULT_GRID_SIZE := 260.0
const MIN_GRID_SIZE := 180.0
const MAX_GRID_SIZE := 320.0
const MAX_ORBIT_OFFSET_Y := 160.0
const MIN_DEMO_GLOW_MS := 20.0
const MAX_DEMO_GLOW_MS := 600.0
const MIN_REPEAT_TRAVEL_MS := 20.0
const MAX_REPEAT_TRAVEL_MS := 240.0
const MIN_TIMING_SCALE := 50.0
const MAX_TIMING_SCALE := 160.0
const MAX_TIMING_OFFSET_X := 270.0
const MIN_TIMING_OFFSET_Y := -240.0
const MAX_TIMING_OFFSET_Y := 800.0
const WARNING_LEAD_BEATS := 2.0
const TWO_BEAT_LIGHT := Color("ff9165")
const MAX_DIAMOND_DISTANCE := 200.0
const BEAT_COLORS := {4: &"four_beat_color", 2: &"two_beat_color", 1: &"one_beat_color"}
const PIXELS_PER_POINT := 96.0 / 72.0
const MIN_SONG_TITLE_PT := 12.0
const MAX_SONG_TITLE_PT := 27.0
const MIN_DIAL_TITLE_PT := 10.5
const MAX_DIAL_TITLE_PT := 20.0
const DEFAULT_DIAL_TITLE_ZOOM_PERCENT := 8
const MAX_DIAL_TITLE_ZOOM_PERCENT := 30
const MIN_DIAL_LEVEL_SCALE := 50
const MAX_DIAL_LEVEL_SCALE := 150
const MIN_SONG_RANK_SCALE := 50
const MAX_SONG_RANK_SCALE := 150
const MIN_RECORD_HOLD := 0.1
const MAX_RECORD_HOLD := 10.0
const MAX_RECORD_FADE := 3.0
const DEFAULT_SWEEP_SECONDS := 1.92
const PAUSE_PARTS: Array[StringName] = [&"restart_icon", &"restart_text", &"select_icon", &"select_text"]
const MIN_PAUSE_SCALE := 50.0
const MAX_PAUSE_SCALE := 200.0

# Offsets use the result board's design pixels in either orientation.
@export_storage var result_offsets: Dictionary[StringName, Vector2] = {}
@export_storage var result_sizes: Dictionary[StringName, float] = {}
@export var result_rank_reflection := true

# Displacements are relative to each element's responsive anchor in the pause panel.
@export var pause_restart_icon_offset := Vector2.ZERO
@export var pause_restart_text_offset := Vector2.ZERO
@export var pause_select_icon_offset := Vector2.ZERO
@export var pause_select_text_offset := Vector2.ZERO
@export_range(MIN_PAUSE_SCALE, MAX_PAUSE_SCALE, 1) var pause_restart_icon_scale := 100.0
@export_range(MIN_PAUSE_SCALE, MAX_PAUSE_SCALE, 1) var pause_restart_text_scale := 100.0
@export_range(MIN_PAUSE_SCALE, MAX_PAUSE_SCALE, 1) var pause_select_icon_scale := 100.0
@export_range(MIN_PAUSE_SCALE, MAX_PAUSE_SCALE, 1) var pause_select_text_scale := 100.0

@export_range(0, 200, 1) var title_glow_percent := 100.0
@export_range(40, 200, 1) var title_frame_percent := 100.0
@export_range(40, 200, 1) var title_marker_percent := 100.0
@export_range(40, 200, 1) var title_tile_outline_percent := 100.0
@export_range(0, 200, 1) var title_nebula_percent := 100.0
@export_range(0, 200, 1) var title_stars_percent := 100.0
@export_range(50, 150, 1) var title_star_core_percent := 100.0
@export_range(50, 200, 1) var title_star_halo_percent := 100.0
@export_range(0, 40, 1) var title_breath_percent := 4.0
@export_enum("Low", "Medium", "High", "Ultra") var title_sky_quality := 3
@export_range(0, 200, 1) var title_bloom_percent := 100.0
@export_range(0, 30, 0.5) var title_reveal_seconds := 9.0

@export_range(0, 100, 1) var song_shade_percent := 30:
	set(value):
		song_shade_percent = clampi(value, 0, 100)
@export_range(100, 900, 10) var song_title_weight := 280:
	set(value):
		song_title_weight = clampi(value, 100, 900)
@export_range(MIN_SONG_TITLE_PT, MAX_SONG_TITLE_PT, 0.1) var song_title_size_pt := 20.3:
	set(value):
		song_title_size_pt = _tenths(value, MIN_SONG_TITLE_PT, MAX_SONG_TITLE_PT, 20.3)
# Layouts saved before point-size editing store the title size in whole design pixels.
var song_title_size: int:
	get:
		return roundi(song_title_size_pt * PIXELS_PER_POINT)
	set(value):
		song_title_size_pt = value / PIXELS_PER_POINT
@export_range(-1, 6, 0.1) var song_title_spacing := 1.0:
	set(value):
		song_title_spacing = _tenths(value, -1.0, 6.0, 1.0)
@export_range(25, 400, 5) var song_rule_thickness_percent := 100:
	set(value):
		song_rule_thickness_percent = clampi(value, 25, 400)
@export_range(MIN_SONG_RANK_SCALE, MAX_SONG_RANK_SCALE, 1) var song_rank_scale_percent := 100:
	set(value):
		song_rank_scale_percent = clampi(value, MIN_SONG_RANK_SCALE, MAX_SONG_RANK_SCALE)
@export_range(MIN_RECORD_HOLD, MAX_RECORD_HOLD, 0.1) var song_achievement_seconds := 3.0:
	set(value):
		song_achievement_seconds = _tenths(value, MIN_RECORD_HOLD, MAX_RECORD_HOLD, 3.0)
@export_range(MIN_RECORD_HOLD, MAX_RECORD_HOLD, 0.1) var song_best_record_seconds := 2.0:
	set(value):
		song_best_record_seconds = _tenths(value, MIN_RECORD_HOLD, MAX_RECORD_HOLD, 2.0)
@export_range(0, MAX_RECORD_FADE, 0.1) var song_record_fade_seconds := 0.5:
	set(value):
		song_record_fade_seconds = _tenths(value, 0.0, MAX_RECORD_FADE, 0.5)
@export_range(MIN_RECORD_HOLD, MAX_RECORD_HOLD, 0.01) var song_sweep_seconds := DEFAULT_SWEEP_SECONDS:
	set(value):
		song_sweep_seconds = roundf(clampf(value, MIN_RECORD_HOLD, MAX_RECORD_HOLD) * 100.0) / 100.0 if is_finite(value) else DEFAULT_SWEEP_SECONDS

@export_range(100, 900, 5) var dial_title_weight := 325:
	set(value):
		dial_title_weight = clampi(value, 100, 900)
@export_range(MIN_DIAL_TITLE_PT, MAX_DIAL_TITLE_PT, 0.1) var dial_title_size_pt := 13.5:
	set(value):
		dial_title_size_pt = _tenths(value, MIN_DIAL_TITLE_PT, MAX_DIAL_TITLE_PT, 13.5)
@export_range(-1, 6, 0.1) var dial_title_spacing := 1.0:
	set(value):
		dial_title_spacing = _tenths(value, -1.0, 6.0, 1.0)
@export_range(0, MAX_DIAL_TITLE_ZOOM_PERCENT, 1) var dial_title_zoom_percent := DEFAULT_DIAL_TITLE_ZOOM_PERCENT:
	set(value):
		dial_title_zoom_percent = clampi(value, 0, MAX_DIAL_TITLE_ZOOM_PERCENT)
@export_range(MIN_DIAL_LEVEL_SCALE, MAX_DIAL_LEVEL_SCALE, 1) var dial_level_scale_percent := 100:
	set(value):
		dial_level_scale_percent = clampi(value, MIN_DIAL_LEVEL_SCALE, MAX_DIAL_LEVEL_SCALE)

@export_color_no_alpha var four_beat_color := GameGrid.VIOLET
@export_color_no_alpha var two_beat_color := GameGrid.CORAL
@export_color_no_alpha var one_beat_color := Color("#d9698b")

@export_enum("Horizontal", "Vertical") var repeat_orientation: int = HORIZONTAL
@export var repeat_absorb_enabled := true
@export var repeat_include_current := true
@export_range(MIN_REPEAT_TRAVEL_MS, MAX_REPEAT_TRAVEL_MS, 1) var repeat_travel_ms := 100.0:
	set(value):
		repeat_travel_ms = clampf(value, MIN_REPEAT_TRAVEL_MS, MAX_REPEAT_TRAVEL_MS) if is_finite(value) else 100.0
@export_range(0, 200, 1) var repeat_trail_percent := 100.0:
	set(value):
		repeat_trail_percent = clampf(value, 0, 200) if is_finite(value) else 100.0
@export_range(0, 200, 1) var repeat_rim_percent := 100.0:
	set(value):
		repeat_rim_percent = clampf(value, 0, 200) if is_finite(value) else 100.0
# One flag per tile in reading order. Defaults extinguish stars from the outside in.
@export_flags("1", "2", "3", "4") var repeat_right_first_tiles := 0b1010
@export_flags("1", "2", "3", "4") var repeat_bottom_first_tiles := 0b1100

@export_range(MIN_DEMO_GLOW_MS, MAX_DEMO_GLOW_MS, 1) var demo_glow_quarter_ms := 286.0:
	set(value):
		demo_glow_quarter_ms = _safe_glow_ms(value, 286.0)
@export_range(MIN_DEMO_GLOW_MS, MAX_DEMO_GLOW_MS, 1) var demo_glow_eighth_ms := 200.0:
	set(value):
		demo_glow_eighth_ms = _safe_glow_ms(value, 200.0)
@export_range(MIN_DEMO_GLOW_MS, MAX_DEMO_GLOW_MS, 1) var demo_glow_sixteenth_ms := 120.0:
	set(value):
		demo_glow_sixteenth_ms = _safe_glow_ms(value, 120.0)
# Older layouts stored the long-gap duration as a maximum.
var demo_glow_max_ms: float:
	set(value):
		demo_glow_quarter_ms = value

@export_range(180, 320, 1) var demo_grid_size := DEFAULT_GRID_SIZE:
	set(value):
		demo_grid_size = _safe_size(value)
@export_range(180, 320, 1) var play_grid_size := DEFAULT_GRID_SIZE:
	set(value):
		play_grid_size = _safe_size(value)
@export_range(0, 100, 1) var orbit_range_percent := 50.0:
	set(value):
		orbit_range_percent = clampf(value, 0.0, 100.0) if is_finite(value) else 50.0
@export_range(-MAX_ORBIT_OFFSET_Y, MAX_ORBIT_OFFSET_Y, 1) var orbit_offset_y := 0.0:
	set(value):
		orbit_offset_y = clampf(value, -MAX_ORBIT_OFFSET_Y, MAX_ORBIT_OFFSET_Y) if is_finite(value) else 0.0
@export_range(MIN_TIMING_SCALE, MAX_TIMING_SCALE, 1) var timing_scale_percent := 100.0:
	set(value):
		timing_scale_percent = clampf(value, MIN_TIMING_SCALE, MAX_TIMING_SCALE) if is_finite(value) else 100.0
@export_range(-MAX_TIMING_OFFSET_X, MAX_TIMING_OFFSET_X, 1) var timing_offset_x := 0.0:
	set(value):
		timing_offset_x = clampf(value, -MAX_TIMING_OFFSET_X, MAX_TIMING_OFFSET_X) if is_finite(value) else 0.0
@export_range(MIN_TIMING_OFFSET_Y, MAX_TIMING_OFFSET_Y, 1) var timing_offset_y := 0.0:
	set(value):
		timing_offset_y = clampf(value, MIN_TIMING_OFFSET_Y, MAX_TIMING_OFFSET_Y) if is_finite(value) else 0.0
# Read legacy timing fields only to migrate layouts predating the fade graph.
var diamond_period_beats := 2.0
var diamond_fade_beats := 2.0
@export_storage var diamond_fade_points := PackedVector2Array()
@export_range(0, MAX_DIAMOND_DISTANCE, 1) var diamond_distance := 72.0:
	set(value):
		diamond_distance = clampf(value, 0, MAX_DIAMOND_DISTANCE) if is_finite(value) else 72.0
@export_range(24, 64, 1) var warning_size := 48.0:
	set(value):
		warning_size = clampf(value, 24.0, 64.0) if is_finite(value) else 48.0
@export_range(0, 1, 0.05) var warning_flicker_beats := 0.4:
	set(value):
		warning_flicker_beats = clampf(value, 0.0, 1.0) if is_finite(value) else 0.4
@export_range(0, 100, 1) var warning_flicker_percent := 65.0:
	set(value):
		warning_flicker_percent = clampf(value, 0.0, 100.0) if is_finite(value) else 65.0
@export_range(0, WARNING_LEAD_BEATS, 0.05) var warning_gap_beats := 1.0:
	set(value):
		warning_gap_beats = clampf(value, 0.0, WARNING_LEAD_BEATS) if is_finite(value) else 1.0


func rank_color(rank: String) -> Color:
	match rank:
		"S": return one_beat_color
		"A": return two_beat_color
		"B": return GameGrid.VIOLET
		"C": return GameGrid.TEAL
		_: return Color("b5bdcd")


func pause_offset(part: StringName) -> Vector2:
	var offset: Vector2 = get("pause_%s_offset" % part)
	return offset if offset.is_finite() else Vector2.ZERO


func set_pause_offset(part: StringName, offset: Vector2) -> void:
	set("pause_%s_offset" % part, offset if offset.is_finite() else Vector2.ZERO)


func pause_scale(part: StringName) -> float:
	var value: float = get("pause_%s_scale" % part)
	return clampf(value, MIN_PAUSE_SCALE, MAX_PAUSE_SCALE) if is_finite(value) else 100.0


func set_pause_scale(part: StringName, value: float) -> void:
	set("pause_%s_scale" % part, clampf(value, MIN_PAUSE_SCALE, MAX_PAUSE_SCALE) if is_finite(value) else 100.0)


static func _tenths(value: float, minimum: float, maximum: float, fallback: float) -> float:
	return roundf(clampf(value, minimum, maximum) * 10.0) / 10.0 if is_finite(value) else fallback


static func font_layout_units(size_pt: float, spacing_px: float) -> int:
	# Godot takes integer font sizes and tracking. Use the smallest scale that
	# represents both settings exactly, including 0.1 pt (2/15 of a design pixel).
	var pixels := size_pt * PIXELS_PER_POINT
	for units: int in [1, 2, 3, 5, 6, 10, 15]:
		if is_equal_approx(pixels * units, roundf(pixels * units)) and is_equal_approx(spacing_px * units, roundf(spacing_px * units)):
			return units
	return 30


static func read(path: String = PATH) -> GuiLayout:
	var saved := read_existing(path)
	return saved if saved != null else GuiLayout.new()


static func read_existing(path: String) -> GuiLayout:
	if ResourceLoader.exists(path):
		var resource := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as GuiLayout
		if resource != null:
			resource.diamond_fade_points = resource.fade_points()
			return resource
	return null


func demo_glow_seconds(gap_beats: float) -> float:
	# Subtracting two fractional chart beats can round an exact boundary down.
	if gap_beats >= 1.0 - 1e-9:
		return demo_glow_quarter_ms / 1000.0
	if gap_beats >= 0.5 - 1e-9:
		return demo_glow_eighth_ms / 1000.0
	return demo_glow_sixteenth_ms / 1000.0


static func _safe_glow_ms(value: float, fallback: float) -> float:
	return clampf(value, MIN_DEMO_GLOW_MS, MAX_DEMO_GLOW_MS) if is_finite(value) else fallback


static func _safe_size(value: float) -> float:
	return clampf(value, MIN_GRID_SIZE, MAX_GRID_SIZE) if is_finite(value) else DEFAULT_GRID_SIZE


static func palette_beats(length: float) -> int:
	var beats := roundi(length)
	return beats if BEAT_COLORS.has(beats) and is_equal_approx(length, beats) else 0


func demo_color(length: float) -> Color:
	return get(BEAT_COLORS.get(palette_beats(length), &"four_beat_color"))


func demo_light_color(length: float) -> Color:
	var accent := demo_color(length)
	return TWO_BEAT_LIGHT if palette_beats(length) == 2 and accent.is_equal_approx(GameGrid.CORAL) else accent


func repeat_counts_include_current() -> bool:
	return repeat_absorb_enabled or repeat_include_current


func repeat_from_end(cell: int) -> bool:
	var tiles := repeat_bottom_first_tiles if repeat_orientation == VERTICAL else repeat_right_first_tiles
	return (tiles & (1 << cell)) != 0


func set_repeat_from_end(cell: int, from_end: bool) -> void:
	var flag := 1 << cell
	if repeat_orientation == VERTICAL:
		repeat_bottom_first_tiles = repeat_bottom_first_tiles | flag if from_end else repeat_bottom_first_tiles & ~flag
	else:
		repeat_right_first_tiles = repeat_right_first_tiles | flag if from_end else repeat_right_first_tiles & ~flag


# X is the fraction of the approach completed.
func fade_points() -> PackedVector2Array:
	if diamond_fade_points.size() == 3:
		var previous := -1.0
		var valid := true
		for point in diamond_fade_points:
			if not point.is_finite() or point.x <= previous or point.x < 0 or point.x > 1 or point.y < 0 or point.y > 1:
				valid = false
				break
			previous = point.x
		if valid:
			return diamond_fade_points
	var duration := clampf(diamond_fade_beats / clampf(diamond_period_beats, 1, 4), 0, 1) if is_finite(diamond_fade_beats) else 1.0
	if duration <= 0:
		return PackedVector2Array([Vector2(0, 1), Vector2(0.5, 1), Vector2.ONE])
	return PackedVector2Array([Vector2.ZERO, Vector2(duration * 0.5, 0.5), Vector2(duration, 1)])
