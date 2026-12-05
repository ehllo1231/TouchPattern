extends SceneTree

# Run with a graphics driver and --script res://tools/title_volume/bake.gd.
const CELL := Vector2i(1080, 1920)
const TILE_HEIGHT := 120
const OUTPUT := "res://assets/ui/title_volume.png"
const BLOOM := "res://assets/ui/title_glare.png"


func _initialize() -> void:
	_bake.call_deferred()


func _lattice() -> ImageTexture3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 414721
	var slices: Array[Image] = []
	for z in 64:
		var bytes := PackedByteArray()
		bytes.resize(64 * 64)
		for i in bytes.size():
			bytes[i] = rng.randi() & 255
		slices.append(Image.create_from_data(64, 64, false, Image.FORMAT_R8, bytes))
	var texture := ImageTexture3D.new()
	if texture.create(Image.FORMAT_R8, 64, 64, 64, false, slices) != OK:
		return null
	return texture


func _surface(dimensions: Vector2i, material: ShaderMaterial, hdr: bool) -> SubViewport:
	var vp := SubViewport.new()
	vp.disable_3d = true
	vp.size = dimensions
	vp.use_hdr_2d = hdr
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(vp)
	var quad := ColorRect.new()
	quad.material = material
	quad.size = Vector2(dimensions)
	vp.add_child(quad)
	return vp


func _bake() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use a graphics driver to bake the title volume.")
		quit(1)
		return
	var size_px := CELL / 2 if OS.get_cmdline_user_args().has("--draft") else CELL
	var noise := _lattice()
	if noise == null:
		quit(1)
		return
	var atlas := Image.create_empty(size_px.x * 3, size_px.y, false, Image.FORMAT_RGB8)
	var ray := ShaderMaterial.new()
	ray.shader = preload("res://tools/title_volume/bake.gdshader")
	ray.set_shader_parameter("lattice_texture", noise)
	var tile_size := Vector2i(size_px.x, TILE_HEIGHT)
	ray.set_shader_parameter("tile_extent", Vector2(tile_size) / Vector2(size_px))
	var vp := _surface(tile_size, ray, false)
	for depth in 3:
		ray.set_shader_parameter("depth_slice", depth)
		for y in range(0, size_px.y, TILE_HEIGHT):
			ray.set_shader_parameter("tile_origin", Vector2(0, float(y) / size_px.y))
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var tile := vp.get_texture().get_image()
			tile.convert(Image.FORMAT_RGB8)
			atlas.blit_rect(tile, Rect2i(Vector2i.ZERO, tile_size), Vector2i(depth * size_px.x, y))
	vp.queue_free()
	var glare := ShaderMaterial.new()
	glare.shader = preload("res://tools/title_volume/glare.gdshader")
	# A fixed angular sampling pitch keeps the lens radii constant across bakes.
	var glare_size := Vector2i(540, 960)
	glare.set_shader_parameter("texel", Vector2.ONE / Vector2(glare_size))
	var source := ImageTexture.create_from_image(atlas)
	var result: Image
	for stage in 3:
		glare.set_shader_parameter("stage", stage)
		glare.set_shader_parameter("source", source)
		var pass_view := _surface(glare_size, glare, stage < 2)
		pass_view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		result = pass_view.get_texture().get_image()
		if stage < 2:
			if result.get_format() not in [Image.FORMAT_RGBAH, Image.FORMAT_RGBAF, Image.FORMAT_RGBH, Image.FORMAT_RGBF]:
				push_error("Bloom extraction requires a floating-point HDR viewport.")
				quit(1)
				return
			source = ImageTexture.create_from_image(result)
		pass_view.queue_free()
	result.convert(Image.FORMAT_RGB8)
	if atlas.save_png(OUTPUT) != OK or result.save_png(BLOOM) != OK:
		push_error("Could not write the title volume or lens bloom.")
		quit(1)
		return
	print("Baked three %s depth intervals and the HDR bright-pass convolution." % size_px)
	quit()
