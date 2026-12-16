extends RefCounted

const IDS := ["easy", "normal", "hard", "ex-hard"]
const EASY := 0
const LABELS := ["Easy", "Normal", "Hard", "Ex-hard"]
const COLORS := [GameGrid.TEAL, GameGrid.VIOLET, GuiLayout.TWO_BEAT_LIGHT, AppStyle.RED]
# The chart JSON reader stores numbers as binary64.
const MAX_EXACT_LEVEL := 9007199254740991
const MAX_BADGE_LEVEL := 999


static func index_of(chart: Dictionary) -> int:
	return IDS.find(chart.get("difficulty", ""))


static func level_of(chart: Dictionary) -> int:
	var value: Variant = chart.get("difficulty_level")
	if (value is int or value is float) and is_finite(value) and value > 0 and floor(value) == value:
		return int(value)
	return 0
