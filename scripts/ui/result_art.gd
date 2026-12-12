extends TextureRect

const COVER_SHADER := preload("res://scripts/ui/result_cover.gdshader")
const GRADE_SHADER := preload("res://scripts/ui/result_grade.gdshader")
const GRADE_ATLAS := preload("res://assets/ui/result_grades.svg")
const GRADES := ["S", "A", "B", "C", "D"]

var _surface := ShaderMaterial.new()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	material = _surface
	resized.connect(_update_size)


func set_cover(cover_path: String) -> void:
	texture = SongLibrary.load_cover(cover_path if not cover_path.is_empty() else SongLibrary.DEFAULT_COVER)
	# Imported covers already include mipmaps. Supply them for external artwork
	# so the blur has the same radius on charts opened directly from disk.
	if texture is ImageTexture:
		var image := texture.get_image()
		if image != null and not image.has_mipmaps():
			image.generate_mipmaps()
			texture = ImageTexture.create_from_image(image)
	_surface.shader = COVER_SHADER
	_surface.set_shader_parameter("default_cover", texture.resource_path == SongLibrary.DEFAULT_COVER)
	_update_size()


func set_grade_frame(rect: Rect2) -> void:
	_surface.set_shader_parameter("grade_frame", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))


func set_grade(rank: String, ink: Color, show_reflection := true, reserve_reflection_space := false) -> void:
	accessibility_name = "랭크 " + rank
	texture = GRADE_ATLAS
	_surface.shader = GRADE_SHADER
	_surface.set_shader_parameter("glyph_atlas", GRADE_ATLAS)
	_surface.set_shader_parameter("show_reflection", show_reflection)
	_surface.set_shader_parameter("reserve_reflection_space", reserve_reflection_space)
	_surface.set_shader_parameter("select_glow", false)
	var index := GRADES.find(rank)
	if index < 0:
		index = GRADES.find("D")
	_surface.set_shader_parameter("atlas_cell", Vector2(index % 3, floori(index / 3.0)))
	# The upper stroke gets a cooler light while the lower curve carries the
	# rank's song-select color. Neutral ranks retain a silver highlight.
	var hue_shift := 0.18 if rank == "S" else 0.045
	var top := Color.from_hsv(fposmod(ink.h - hue_shift, 1.0), minf(0.83, ink.s * 1.49), 1.0)
	var base := Color.from_hsv(fposmod(ink.h - hue_shift * 0.53, 1.0), minf(0.81, ink.s * 1.45), 1.0)
	_surface.set_shader_parameter("upper_light", top)
	_surface.set_shader_parameter("lower_light", base)
	_update_size()


func set_select_grade(rank: String, ink: Color) -> void:
	set_grade(rank, ink, false)
	_surface.set_shader_parameter("select_glow", true)


func _update_size() -> void:
	if _surface.shader != null:
		_surface.set_shader_parameter("view_size", size.max(Vector2.ONE))
