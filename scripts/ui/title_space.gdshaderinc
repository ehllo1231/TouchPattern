// Linear material data: ionized skin, gas column and foreground dust.
// Each cell is a separate depth interval, ordered from the observer outward.
uniform sampler2D nebula_columns : repeat_disable, filter_linear_mipmap;
uniform float sky_reveal : hint_range(0.0, 1.0) = 1.0;
uniform float nebula_brightness : hint_range(0.0, 2.0) = 1.0;
uniform float star_brightness : hint_range(0.0, 2.0) = 1.0;
uniform float breath_depth : hint_range(0.0, 0.4) = 0.04;

float star_seed(vec2 cell) {
	vec3 q = fract(cell.xyx * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yxz + 33.33);
	return fract((q.x + q.y) * q.z);
}

vec3 star_layer(vec2 p, float frequency, float seed, float pixel, float phase, float width) {
	vec2 grid = p * frequency;
	vec2 cell = floor(grid) + seed;
	vec2 center = 0.17 + 0.66 * vec2(star_seed(cell + 4.8), star_seed(cell + 20.3));
	float x = (floor(grid.x) + center.x) / frequency;
	float inland = min(x, width - x);
	if (star_seed(cell - 13.3) < smoothstep(0.055, 0.31, inland)) {
		return vec3(0.0);
	}
	vec2 d = (fract(grid) - center) / frequency;
	float d2 = dot(d, d);
	float luminosity = pow(star_seed(cell + 0.71), 8.0);
	float radius = (0.00060 + 0.00105 * luminosity) * (0.70 + 0.65 * star_seed(cell + 38.5));
	float area = radius * radius + pixel * pixel * 0.24;
	float profile = 1.0 / (1.0 + d2 / area);
	float wings = 1.0 / (1.0 + d2 / (area * 12.0));
	vec3 tint = x < 0.5 * width ? vec3(0.66, 0.30, 1.0) : vec3(0.25, 0.86, 1.0);
	float twinkle = 0.82 + 0.18 * sin(phase + TAU * star_seed(cell + 1.6));
	vec3 core = mix(tint, vec3(1.0), 0.48 * luminosity) * profile * profile * radius * radius / area;
	return (core + tint * wings * wings * luminosity * 0.14) * (0.035 + luminosity * 1.75) * twinkle;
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
	vec3 haze_color = mix(vec3(0.32, 0.075, 0.73), vec3(0.012, 0.30, 0.62), side);
	vec3 edge_color = mix(vec3(0.86, 0.23, 1.0), vec3(0.034, 0.86, 1.0), side);
	float transmission = 1.0;
	vec3 light = vec3(0.0);
	for (int i = 0; i < 3; i++) {
		float depth = float(i);
		vec2 drift = (1.0 - 0.37 * depth) * vec2(0.0031 * sin(orbit + depth), 0.0015 * cos(orbit + 0.8 * depth));
		vec2 sample_uv = clamp(uv + drift, vec2(0.002), vec2(0.998));
		vec3 encoded = texture(nebula_columns, vec2((sample_uv.x + depth) / 3.0, sample_uv.y)).rgb;
		vec3 column = encoded * encoded * vec3(4.0, 4.0, 1.4);
		float optical_depth = column.z * 2.0;
		float through = exp(-optical_depth);
		float breath = 1.0 - breath_depth * (1.0 - cos(TIME * TAU / 24.0 + depth * 0.65));
		vec3 emission = column.x * edge_color * 0.85 + column.y * haze_color * 0.28;
		light += transmission * emission * breath * (0.5 + 0.5 * through);
		transmission *= through;
	}
	// Compress only the highlights. Faint gas retains its blue-violet hue.
	light *= nebula_brightness;
	float peak = max(light.r, max(light.g, light.b));
	vec3 hue = light / max(peak, 0.00001);
	hue = mix(hue, vec3(0.97, 0.94, 1.0), 0.72 * smoothstep(0.95, 3.2, peak));
	light = hue * (1.0 - exp(-1.48 * peak));
	float gas_reveal = smoothstep(0.0, 0.72, sky_reveal);
	vec3 stars = transmission * 0.13 * star_layer(p, 68.3, 52.0, pixel, 12.0 * orbit, extent.x);
	stars += transmission * 0.56 * star_layer(p, 32.7, 11.0, pixel, 20.0 * orbit, extent.x);
	stars += star_layer(p, 12.4, 4.0, pixel, 15.0 * orbit, extent.x);
	light = light * gas_reveal + stars * star_brightness * smoothstep(0.52, 1.0, sky_reveal);

	// The supplied title is a flattened illustration. Use its own ink level
	// to transfer only the dark background, including the space between letters.
	float background = 1.0 - smoothstep(0.070, 0.17, max(art.r, max(art.g, art.b)));
	vec3 night = mix(art, art * vec3(0.43, 0.60, 1.02), gas_reveal);
	return mix(art, night + (1.0 - night) * min(light, vec3(1.0)), background);
}
