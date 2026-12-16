shader_type canvas_item;
render_mode unshaded;

uniform vec2 view_size = vec2(540.0, 960.0);
uniform vec2 stage_size = vec2(540.0, 960.0);
uniform vec2 art_size = vec2(540.0, 960.0);
uniform bool is_default = false;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 p = (UV - 0.5) * view_size;
	vec2 art_uv = p / art_size + 0.5;
	// Extend only the margin outside the fitted artwork into a soft, dark field.
	float outside = length(max(abs(p) - art_size * 0.5, vec2(0.0)));
	float margin = smoothstep(0.0, 0.10 * min(art_size.x, art_size.y), outside);
	// Grow the sampling footprint with distance so edge pixels don't streak into the margin.
	float mip_bias = log2(1.0 + outside);
	vec4 photo = texture(TEXTURE, clamp(art_uv, vec2(0.0), vec2(1.0)), mip_bias);
	vec3 ink = vec3(0.050, 0.066, 0.094);
	vec3 base = mix(ink, photo.rgb, photo.a);
	if (is_default) {
		// Lift the original monochrome mark out of its charcoal field.
		vec2 offset = (art_uv - vec2(0.5, 0.26)) * vec2(1.0, 1.78);
		float light = 1.0 - smoothstep(0.0, 0.48, length(offset));
		float mark = max(photo.r - 0.098, 0.0);
		base = mix(ink, vec3(0.105, 0.118, 0.165), light) + mark * vec3(0.92, 0.91, 1.0);
	} else {
		// Shade the song details and rows locally; the floor stays in focus.
		vec2 stage_uv = p / stage_size + 0.5;
		float details = smoothstep(0.36, 0.46, stage_uv.y) * (1.0 - smoothstep(0.55, 0.64, stage_uv.y));
		float rows = smoothstep(0.51, 0.62, stage_uv.y) * (1.0 - smoothstep(0.90, 0.99, stage_uv.y));
		float across = 1.0 - smoothstep(0.44, 0.63, abs(stage_uv.x - 0.5));
		base *= 1.0 - across * 0.56 * max(details, rows);
	}
	COLOR = vec4(mix(base, ink, margin), 1.0) * tint;
}
