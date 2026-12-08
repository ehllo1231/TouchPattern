class_name GuiLayout
extends Resource

const PATH := "res://assets/ui/gui_layout.tres"
const DEFAULT_GRID_SIZE := 260.0
const MIN_GRID_SIZE := 180.0
const MAX_GRID_SIZE := 320.0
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
