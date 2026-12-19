shader_type canvas_item;
render_mode unshaded, blend_premul_alpha;

uniform sampler2D lettering : filter_linear_mipmap, repeat_disable;
uniform bool perfect = false;
uniform float age = 0.0;
uniform float sweep_rate = 1.0;
varying float opacity;

void vertex() {
	// Respect the menu's fade to and from the title screen.
	opacity = COLOR.a;
}

// The masks are stored at 8x in two 192 x 64 design-unit cells.
float glyph_at(vec2 p, float lod) {
	vec2 uv = p / vec2(192.0, 128.0) + vec2(0.5, perfect ? 0.75 : 0.25);
	return textureLod(lettering, uv, lod).r;
}

float veil(vec2 p, float radius) {
	float level = log2(8.0 * radius);
	vec2 a = vec2(radius * 0.97, 0.0);
	vec2 d = a.xx;
	return 0.25 * glyph_at(p, level)
		+ 0.125 * (glyph_at(p + a, level) + glyph_at(p - a, level)
			+ glyph_at(p + a.yx, level) + glyph_at(p - a.yx, level))
		+ 0.0625 * (glyph_at(p + d, level) + glyph_at(p - d, level)
			+ glyph_at(p + vec2(-d.x, d.y), level) + glyph_at(p + vec2(d.x, -d.y), level));
}

float gaussian(float x) {
	return exp(-0.5 * x * x);
}

void fragment() {
	vec2 p = (UV - 0.5) * vec2(160.0, 40.0) + vec2(0.50, -0.25);
	// Reference time runs from -0.5 (fade in) through 0..3 (hold) to 3.5 (fade out).
	float surface = smoothstep(-0.264, -0.008, age) * (1.0 - smoothstep(3.005, 3.264, age));
	float energy = smoothstep(-0.39, -0.005, age) * (1.0 - smoothstep(3.01, 3.425, age));
	float near_light = smoothstep(-0.279, -0.025, age) * (1.0 - smoothstep(3.0, 3.279, age));
	float phase = clamp((age * sweep_rate + 0.17) / 1.92, 0.0, 1.0);
	float swept = p.x - mix(-96.0, 96.0, phase) + 0.44 * p.y;
	float glint = gaussian(swept / 5.4);
	float reflection = gaussian(swept / 19.0);
	float breath = 0.85 + 0.27 * gaussian((age - 0.04) / 0.39) + 0.12 * gaussian((age - 2.44) / 0.63);
	float pixel = fwidth(p.x);
	float lod = max(0.0, log2(8.0 * pixel));
	// Supersample the thin strokes on small screens without widening the halo.
	float glyph = glyph_at(p, lod);
	if (pixel > 0.6) {
		vec2 d = vec2(0.25 * pixel);
		glyph = 0.25 * (glyph_at(p + d, lod - 1.0) + glyph_at(p - d, lod - 1.0)
			+ glyph_at(p + vec2(d.x, -d.y), lod - 1.0) + glyph_at(p + vec2(-d.x, d.y), lod - 1.0));
	}
	float rim = max(glyph - glyph_at(p - vec2(0.12, 0.29), lod), 0.0);
	vec3 edge = perfect ? vec3(1.0, 0.69, 0.19) : vec3(0.015, 0.975, 1.0);
	vec3 haze = perfect ? vec3(1.0, 0.45, 0.055) : vec3(0.01, 0.52, 1.0);
	vec3 pale = perfect ? vec3(1.0, 0.946, 0.74) : vec3(0.72, 1.0, 1.0);
	float stripe = gaussian((p.y + 0.036 * p.x + 1.6) / 2.4);
	vec3 face = mix(pale, edge, 0.68 * smoothstep(-5.5, 5.5, p.y));
	face = mix(face, vec3(1.0), min(1.0, 0.70 * stripe + 0.32 * rim + 0.22 * reflection + 0.55 * glint));

	// A tight colored edge and a softer afterglow die away at different rates.
	float falloff = 1.0 - smoothstep(11.5, 18.0, abs(p.y));
	float shell = falloff * (0.58 * veil(p, 0.62) + 0.42 * veil(p, 1.63)) * near_light;
	float wide = veil(p, 4.45);
	float air = 0.37 * wide * (0.32 + 0.68 * near_light) + 0.31 * veil(p, 9.1);
	air *= falloff * energy * breath * (1.0 + 0.51 * reflection);
	vec3 glow = edge * shell * (0.83 + 0.17 * reflection + 0.42 * glint) + mix(edge, haze, 0.60) * air;
	glow += 0.10 * pale * glint * gaussian((p.y + 1.7) / 0.62) * energy * (0.16 + 4.0 * wide);
	float haze_alpha = min(1.0, 0.72 * shell + 0.38 * air);
	float ink = glyph * surface;
	COLOR = vec4(face * ink + (1.0 - ink) * glow, ink + (1.0 - ink) * haze_alpha) * opacity;
}
