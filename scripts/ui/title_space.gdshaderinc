// Linear material data: ionized skin, gas column and foreground dust.
// Each cell is a separate depth interval, ordered from the observer outward.
uniform sampler2DArray nebula_columns : repeat_disable, filter_linear_mipmap;
uniform float sky_reveal : hint_range(0.0, 1.0) = 1.0;
uniform float nebula_brightness : hint_range(0.0, 2.0) = 1.0;
uniform float star_brightness : hint_range(0.0, 2.0) = 1.0;
uniform float breath_depth : hint_range(0.0, 0.4) = 0.04;

// Stable star positions are sampled in screen-width units. Each population
// has its own spatial scale, magnitude distribution and foreground depth.
vec4 star_random(vec2 id) {
	vec4 h = fract(id.xyxy * vec4(0.1031, 0.1030, 0.0973, 0.1099));
	h += dot(h, h.wzxy + 33.33);
	return fract((h.xxyz + h.yzzw) * h.zywx);
}

float cluster_density(vec2 p) {
	vec2 grid = p * vec2(4.8, 5.8);
	vec2 id = floor(grid);
	vec2 t = smoothstep(vec2(0.0), vec2(1.0), fract(grid));
	float a = mix(star_random(id).x, star_random(id + vec2(1, 0)).x, t.x);
	float b = mix(star_random(id + vec2(0, 1)).x, star_random(id + vec2(1, 1)).x, t.x);
	return mix(a, b, t.y);
}

vec3 star_layer(vec2 p, float frequency, vec2 seed, float pixel, float phase, float width, float clusters) {
	vec2 grid = p * frequency;
	vec2 id = floor(grid);
	vec4 sample_a = star_random(id + seed);
	vec4 sample_b = star_random(id + seed + vec2(72.8, 31.2));
	vec2 location = 0.13 + 0.74 * sample_a.xy;
	float x = (id.x + location.x) / frequency;
	float edge = 1.0 - smoothstep(0.045, 0.42, min(x, width - x));
	float occupancy = (0.023 + 0.49 * edge) * (0.27 + 1.05 * clusters);
	float visibility = smoothstep(-0.025, 0.025, occupancy - sample_a.z);
	if (visibility == 0.0) {
		return vec3(0.0);
	}
	vec2 d = (fract(grid) - location) / frequency;
	float d2 = dot(d, d);
	float power = pow(sample_b.x, 9.0);
	float radius = (0.00052 + 0.00090 * power) * (0.65 + 0.8 * sample_b.y);
	// Integrate a subpixel core over the screen pixel to conserve its flux.
	float area = radius * radius + 0.18 * pixel * pixel;
	float core = exp(-0.70 * d2 / area) * radius * radius / area;
	float halo = 1.0 / (1.0 + d2 / (3.8 * area));
	vec3 color = x < 0.5 * width ? vec3(0.68, 0.44, 1.0) : vec3(0.32, 0.84, 1.0);
	color = mix(color, vec3(0.94, 0.95, 1.0), sample_a.w * 0.87);
	float scintillation = sample_b.w > 0.82 ? 1.0 + 0.06 * sin(phase + TAU * sample_b.z) : 1.0;
	return (core * color + 0.12 * power * halo * halo * color) * (0.10 + 2.35 * power) * scintillation * visibility;
}

vec3 space_background(vec2 uv, vec2 extent, vec3 art) {
	// All periods divide Godot's default TIME rollover. Each stratum translates
	// rigidly by less than three design pixels, with a different slow phase.
	float orbit = TIME * TAU / 180.0;
	vec2 p = uv * extent * vec2(1.0, 16.0 / 9.0);
	// On wide screens the banks stay at the edges and the open sightline
	// expands. Stars retain circular cores in physical screen coordinates.
	float from_center = uv.x - 0.5;
	uv.x = 0.5 + from_center / (1.0 + (extent.x - 1.0) * (1.0 - 2.0 * abs(from_center)));
	float pixel = fwidth(p.x);
	float divide = 0.51 + 0.15 * (1.0 - smoothstep(0.015, 0.18, uv.y)) - 0.055 * smoothstep(0.56, 0.76, uv.y);
	float side = smoothstep(divide - 0.10, divide + 0.10, uv.x);
	vec3 haze_color = mix(vec3(0.35, 0.085, 0.61), vec3(0.023, 0.37, 0.51), side);
	vec3 edge_color = mix(vec3(0.93, 0.26, 1.0), vec3(0.065, 0.96, 0.98), side);
	float transmission = 1.0;
	vec3 light = vec3(0.0);
	for (int i = 0; i < 3; i++) {
		float depth = float(i);
		vec2 drift = (1.0 - 0.37 * depth) * vec2(0.0031 * sin(orbit + depth), 0.0015 * cos(orbit + 0.8 * depth));
		vec3 encoded = texture(nebula_columns, vec3(uv + drift, depth)).rgb;
		vec3 column = encoded * encoded * vec3(8.0, 5.0, 2.8);
		float optical_depth = column.z * 1.9;
		float through = exp(-optical_depth);
		float breath = 1.0 - breath_depth * (1.0 - cos(TIME * TAU / 24.0 + depth * 0.65));
		vec3 emission = column.x * edge_color * 1.15 + column.y * haze_color * 0.33;
		// The near dust cap emits on its illuminated surface; the other
		// sheets emit throughout their own optical thickness.
		float escape = i == 0 ? 1.0 : exp(-0.5 * optical_depth);
		light += transmission * emission * breath * escape;
		transmission *= through;
	}
	// Compress only the highlights. Faint gas retains its blue-violet hue.
	light *= nebula_brightness;
	float peak = max(light.r, max(light.g, light.b));
	vec3 hue = light / max(peak, 0.00001);
	hue = mix(hue, vec3(0.97, 0.94, 1.0), 0.80 * smoothstep(1.0, 4.3, peak));
	light = hue * mix(peak / (0.64 + peak), 1.0 - exp(-1.55 * peak), 0.35);
	float gas_reveal = smoothstep(0.0, 0.72, sky_reveal);
	float clusters = cluster_density(p + vec2(3.7, 1.55));
	vec3 stars = transmission * 0.26 * star_layer(p, 80.3, vec2(52.0, 8.7), pixel, 12.0 * orbit, extent.x, clusters);
	stars += mix(transmission, 1.0, 0.25) * 0.72 * star_layer(p, 33.7, vec2(11.0, 83.3), pixel, 16.0 * orbit, extent.x, clusters);
	stars += 1.5 * star_layer(p, 12.9, vec2(19.0, 4.0), pixel, 15.0 * orbit, extent.x, clusters);
	light = light * gas_reveal + stars * star_brightness * smoothstep(0.52, 1.0, sky_reveal);

	// The supplied title is a flattened illustration. Use its own ink level
	// to transfer only the dark background, including the space between letters.
	float background = 1.0 - smoothstep(0.070, 0.17, max(art.r, max(art.g, art.b)));
	vec3 night = mix(art, art * vec3(0.43, 0.60, 1.02), gas_reveal);
	return mix(art, night + (1.0 - night) * min(light, vec3(1.0)), background);
}
