extends Node2D

# Only flakes born in the last eight seconds can still be on the 960px stage.
const LIFETIME := 8.0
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
		layer.material = material
		layer.hide()
		add_child(layer)
		sections.append({"start": start, "end": end, "rate": float(effect.rate), "layer": layer})


func show_at(seconds: float) -> void:
	for section in sections:
		var layer: MultiMeshInstance2D = section.layer
		layer.visible = seconds >= section.start and seconds < section.end + LIFETIME
		if not layer.visible:
			continue
		var count := ceili(LIFETIME * float(section.rate)) + 2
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
