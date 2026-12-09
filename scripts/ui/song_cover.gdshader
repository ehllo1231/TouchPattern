shader_type canvas_item;
render_mode unshaded;

uniform vec2 view_size = vec2(540.0, 960.0);
// Origin and height of the song-selection stage in viewport UVs.
uniform vec2 stage_y = vec2(0.0, 1.0);
uniform bool is_default = false;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

// Low, soft reflections under the dial. Positions follow the portrait stage on wide displays.
float floor_reflection(vec2 offset, float width, float height) {
	vec2 p = vec2(offset.x / width, (offset.y + offset.x * 0.085) / height);
	float d = dot(p, p);
	return 0.65 * exp2(-d) + 0.35 * exp2(-0.18 * d);
}

void fragment() {
	vec2 image_size = 1.0 / TEXTURE_PIXEL_SIZE;
	vec2 scale = view_size / image_size;
	// Keep the default mark in the portrait composition even in a wide window.
	float fit = is_default ? scale.y : max(scale.x, scale.y);
	vec2 visible = scale / fit;
	vec2 anchor = vec2(0.5, 0.32);
	vec2 sample_uv = clamp(anchor * (1.0 - visible) + UV * visible, vec2(0.0), vec2(1.0));
	float stage_v = (UV.y - stage_y.x) / max(stage_y.y, 0.001);
	// By the first line of type, carry the cover's light into the UI without its hard edges.
	float fade = smoothstep(0.36, 0.475, stage_v);
	float diffusion = smoothstep(0.37, 0.48, stage_v);
	vec4 photo = texture(TEXTURE, sample_uv, 6.5 * diffusion);
	vec3 ink = vec3(0.050, 0.066, 0.094);
	vec3 base = mix(ink, photo.rgb, photo.a);
	if (is_default) {
		// Lift the original monochrome mark out of its charcoal field.
		vec2 offset = (sample_uv - vec2(0.5, 0.26)) * vec2(1.0, 1.78);
		float light = 1.0 - smoothstep(0.0, 0.48, length(offset));
		float mark = max(photo.r - 0.098, 0.0);
		base = mix(ink, vec3(0.105, 0.118, 0.165), light) + mark * vec3(0.92, 0.91, 1.0);
	}
	float side = abs(UV.x * 2.0 - 1.0);
	float vignette = 1.0 - 0.12 * side * side;
	base *= vignette * vec3(1.0, 0.98, 1.0);
	float reflected_light = 0.11 + 0.08 * smoothstep(0.79, 1.0, stage_v);
	vec3 backdrop = ink + base * reflected_light;
	float stage_width = view_size.y * stage_y.y * (9.0 / 16.0);
	vec2 stage_uv = vec2(0.5 + (UV.x - 0.5) * view_size.x / stage_width, stage_v);
	backdrop += vec3(0.134, 0.035, 0.162) * floor_reflection(stage_uv - vec2(0.27, 0.947), 0.116, 0.006);
	backdrop += vec3(0.030, 0.100, 0.112) * floor_reflection(stage_uv - vec2(0.64, 0.916), 0.110, 0.007);
	COLOR = vec4(mix(base, backdrop, fade), 1.0) * tint;
}
