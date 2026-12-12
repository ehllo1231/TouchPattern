shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform vec2 view_size = vec2(320.0, 384.0);
uniform vec2 atlas_cell = vec2(0.0);
uniform sampler2D glyph_atlas : filter_linear_mipmap, repeat_disable;
uniform vec4 upper_light : source_color;
uniform vec4 lower_light : source_color;
uniform bool show_reflection = true;
uniform bool reserve_reflection_space = false;
uniform bool select_glow = false;
varying float opacity;

void vertex() {
	opacity = COLOR.a;
	if (select_glow) {
		// Make space for the bloom without widening the record column.
		VERTEX += (UV - 0.5) * view_size;
		UV = (UV - 0.5) * 2.0 + 0.5;
	}
}

// The atlas is authored in 320-unit cells at twice the design resolution.
float mask_at(vec2 p, float lod) {
	vec2 uv = (atlas_cell + clamp(p, vec2(0.0), vec2(320.0)) / 320.0) / vec2(3.0, 2.0);
	return textureLod(glyph_atlas, uv, lod).a;
}

float soft_mask(vec2 p, float radius) {
	float level = log2(radius * 2.0);
	vec2 d = vec2(radius * 0.58);
	return mask_at(p, level) * 0.36
		+ (mask_at(p + d, level) + mask_at(p - d, level)
		 + mask_at(p + vec2(d.x, -d.y), level)
		 + mask_at(p + vec2(-d.x, d.y), level)) * 0.16;
}

void fragment() {
	vec2 frame = vec2(320.0, (show_reflection || reserve_reflection_space) ? 384.0 : 320.0);
	float scale = min(view_size.x / frame.x, view_size.y / frame.y);
	vec2 p = (UV - 0.5) * view_size / scale + frame * 0.5;
	vec3 radiance = mix(upper_light.rgb, lower_light.rgb, smoothstep(50.0, 232.0, p.y));
	float lod = max(log2(max(fwidth(p.x), fwidth(p.y)) * 2.0), 0.0);
	// Keep very small previews from sampling the neighboring letter's mipmap.
	if (select_glow) {
		lod = min(lod, 6.0);
	}
	float glyph = mask_at(p, lod);
	if (select_glow) {
		vec2 edge = abs(p - vec2(160.0));
		glyph *= 1.0 - smoothstep(148.0, 160.0, max(edge.x, edge.y));
	}
	float near_glow = soft_mask(p, 4.0);
	float wide_glow = soft_mask(p, 12.5);
	float halo = (near_glow * 0.66 + wide_glow * 0.78) * (1.0 - glyph);
	if (select_glow) {
		vec2 offset = (p - vec2(160.0)) / 144.0;
		float bloom = exp(-dot(offset, offset));
		halo += (0.32 * bloom + 0.75 * soft_mask(p, 28.0) * bloom) * (1.0 - glyph);
	}
	if (show_reflection && p.y > 292.0) {
		float depth = p.y - 292.0;
		// Flatten and defocus the lower curve as if reflected on the floor.
		vec2 mirror = vec2(160.0 + (p.x - 160.0) / 1.05, 289.0 - depth * 1.35);
		float reflected = soft_mask(mirror, 5.5 + depth * 0.25);
		float fade = exp(-depth / 22.0) * smoothstep(0.0, 5.0, depth);
		halo += reflected * fade * 0.98;
	}
	// A diagonal strip of grazing light crosses the swelled stroke.
	float stripe = 0.5 + 0.5 * cos(0.036 * p.y + 0.022 * p.x);
	float thin_edge = max(glyph - mask_at(p - vec2(1.4, 1.8), lod), 0.0);
	vec3 face = mix(radiance, vec3(1.0), min(1.0, 0.56 + 0.40 * stripe + 0.14 * thin_edge));
	COLOR = vec4(glyph * face + halo * radiance, min(1.0, glyph + halo)) * opacity;
}
