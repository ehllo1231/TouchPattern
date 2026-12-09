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

void fragment() {
	vec2 image_size = 1.0 / TEXTURE_PIXEL_SIZE;
	vec2 scale = view_size / image_size;
	// Keep the default mark in the portrait composition even in a wide window.
	float fit = is_default ? scale.y : max(scale.x, scale.y);
	vec2 visible = scale / fit;
	vec2 anchor = vec2(0.5, 0.32);
	vec2 sample_uv = clamp(anchor * (1.0 - visible) + UV * visible, vec2(0.0), vec2(1.0));
	float stage_v = (UV.y - stage_y.x) / max(stage_y.y, 0.001);
	float fade = smoothstep(0.38, 0.50, stage_v);
	// Higher mip levels turn the cover into broad patches of colour behind the text.
	vec4 photo = texture(TEXTURE, sample_uv, 5.0 * fade);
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
	float reflected_light = 0.10 + 0.14 * smoothstep(0.84, 1.0, stage_v);
	vec3 backdrop = ink + base * reflected_light;
	COLOR = vec4(mix(base, backdrop, fade), 1.0) * tint;
}
