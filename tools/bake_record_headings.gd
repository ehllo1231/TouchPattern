extends SceneTree
## Run with a rendering driver and --script res://tools/bake_record_headings.gd.
## Two 8x coverage masks for the song-select shader. Keep mipmaps enabled on import.

const TARGET := "res://assets/ui/record_headings.png"
const CELL := Vector2i(1536, 512)


func _initialize() -> void:
	_bake.call_deferred()


func _bake() -> void:
	var viewport := SubViewport.new()
	viewport.size = CELL
	viewport.transparent_bg = true
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var label := Label.new()
	label.size = CELL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 103)
	viewport.add_child(label)
	var atlas := Image.create_empty(CELL.x, CELL.y * 2, false, Image.FORMAT_L8)
	for i in 2:
		label.text = ["FULL COMBO", "ALL PERFECT"][i]
		label.add_theme_font_override("font", AppStyle.display_font(348, [13, 11][i]))
		await process_frame
		await RenderingServer.frame_post_draw
		var rendered := viewport.get_texture().get_image()
		var bounds := rendered.get_used_rect()
		assert(bounds.has_area())
		var start := (CELL - bounds.size) / 2 + Vector2i(0, CELL.y * i)
		for y in bounds.size.y:
			for x in bounds.size.x:
				var offset := Vector2i(x, y)
				var alpha := rendered.get_pixelv(bounds.position + offset).a
				atlas.set_pixelv(start + offset, Color(alpha, alpha, alpha))
	quit(atlas.save_png(TARGET))
