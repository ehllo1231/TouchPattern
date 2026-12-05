extends SceneTree

# Run Godot with a graphics driver and --script res://tools/title_volume/bake.gd.
const CELL := Vector2i(864, 1536)
const OUTPUT := "res://assets/ui/title_volume.png"


func _initialize() -> void:
	call_deferred("_bake")


func _bake() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("The title volume bake needs a graphics driver.")
		quit(1)
		return
	var viewport := SubViewport.new()
	viewport.size = Vector2i(3 * CELL.x, CELL.y)
	viewport.disable_3d = true
	root.add_child(viewport)
	var plane := ColorRect.new()
	var material := ShaderMaterial.new()
	material.shader = preload("res://tools/title_volume/bake.gdshader")
	plane.material = material
	plane.size = Vector2(viewport.size)
	viewport.add_child(plane)
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var data := viewport.get_texture().get_image()
	if data == null or data.is_empty():
		push_error("The title volume bake needs a graphics driver.")
		quit(1)
		return
	data.convert(Image.FORMAT_RGB8)
	var error := data.save_png(OUTPUT)
	if error != OK:
		push_error(error_string(error))
	quit(0 if error == OK else 1)
