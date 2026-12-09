shader_type canvas_item;
render_mode unshaded;

uniform vec2 view_size = vec2(540.0, 960.0);
uniform vec4 record_bounds;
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
	vec4 photo = texture(TEXTURE, sample_uv);
	vec3 base = mix(vec3(0.098), photo.rgb, photo.a);
	// Darken the caption area and dial locally while keeping the upper artwork clear.
	float caption = smoothstep(0.26, 0.44, UV.y) * (1.0 - smoothstep(0.52, 0.71, UV.y));
	caption *= 1.0 - smoothstep(0.46, 0.90, UV.x);
	float shade = max(caption * 0.55, smoothstep(0.44, 0.75, UV.y) * 0.29);
	vec2 outside_record = max(max(record_bounds.xy - UV, UV - record_bounds.zw), vec2(0.0));
	float feather = 0.09 * min(view_size.x, view_size.y);
	float record_shade = 1.0 - smoothstep(0.0, feather, length(outside_record * view_size));
	shade = max(shade, record_shade * 0.65);
	COLOR = vec4(base * (is_default ? 1.0 : 1.0 - shade), 1.0) * tint;
}
