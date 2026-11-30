extends Node2D

# Nearly stationary flakes dissolve instead of accumulating indefinitely.
const MAX_LIFETIME := 30.0
const SHADER := preload("res://scripts/ui/chart_snow.gdshader")
var sections: Array[Dictionary] = []
var meshes := {}


func configure(chart: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	sections.clear()
	meshes.clear()
	for effect in chart.get("effects", []):
		var layer := MultiMeshInstance2D.new()
		var material := ShaderMaterial.new()
		material.shader = SHADER
		var start := TouchChart.beat_to_seconds(chart, effect.start_beat)
		var end := TouchChart.beat_to_seconds(chart, effect.end_beat)
		material.set_shader_parameter("duration", end - start)
		material.set_shader_parameter("rate", float(effect.rate))
		material.set_shader_parameter("seed_value", int(round(effect.start_beat * 1024)) + sections.size() * 7919 + 38104)
		var wind := Vector2(TouchChart.snow_value(effect, "wind_x"), TouchChart.snow_value(effect, "wind_y"))
		var radii := Vector2(TouchChart.snow_value(effect, "size_min"), TouchChart.snow_value(effect, "size_max"))
		var brightness := Vector2(TouchChart.snow_value(effect, "brightness_min"), TouchChart.snow_value(effect, "brightness_max")) / 100.0
		var margin := maxf(5.0, radii.y * 1.4)
		var lifetime := MAX_LIFETIME
		if wind.y != 0:
			lifetime = minf(lifetime, (960 + 2 * margin) / (absf(wind.y) * 124.0 / 142.0))
		if absf(wind.x) > 4:
			lifetime = minf(lifetime, (540 + 2 * margin + 34) / (absf(wind.x) - 4))
		material.set_shader_parameter("wind", wind)
		material.set_shader_parameter("radii", radii)
		material.set_shader_parameter("brightness", brightness)
		material.set_shader_parameter("max_age", MAX_LIFETIME)
		layer.material = material
		layer.hide()
		add_child(layer)
		sections.append({"start": start, "end": end, "rate": float(effect.rate), "lifetime": lifetime, "layer": layer})


func show_at(seconds: float) -> void:
	for section in sections:
		var layer: MultiMeshInstance2D = section.layer
		layer.visible = seconds >= section.start and seconds < section.end + section.lifetime
		if not layer.visible:
			continue
		var count := ceili(float(section.lifetime) * float(section.rate)) + 2
		if layer.multimesh == null:
			if not meshes.has(count):
				var mesh := MultiMesh.new()
				mesh.transform_format = MultiMesh.TRANSFORM_2D
				mesh.mesh = QuadMesh.new()
				mesh.instance_count = count
				mesh.custom_aabb = AABB(Vector3(-16, -16, -1), Vector3(572, 992, 2))
				for i in count:
					mesh.set_instance_transform_2d(i, Transform2D.IDENTITY)
				meshes[count] = mesh
			layer.multimesh = meshes[count]
		var age := seconds - float(section.start)
		# Keep birth times relative to the current slot even far into a song.
		var slot := floori(age * float(section.rate))
		layer.material.set_shader_parameter("last_slot", slot)
		layer.material.set_shader_parameter("slot_age", age - slot / float(section.rate))
