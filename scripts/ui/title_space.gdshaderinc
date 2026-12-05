#include "res://scripts/ui/title_radiance.gdshaderinc"

uniform sampler2DArray nebula_columns : repeat_disable, filter_linear_mipmap;
uniform sampler2D lens_glare : repeat_disable, filter_linear;
uniform float sky_reveal : hint_range(0.0, 1.0) = 1.0;
uniform float nebula_brightness : hint_range(0.0, 2.0) = 1.0;
uniform float star_brightness : hint_range(0.0, 2.0) = 1.0;
uniform float breath_depth : hint_range(0.0, 0.4) = 0.04;
uniform float bloom_strength : hint_range(0.0, 2.0) = 1.0;
uniform int sky_quality : hint_range(0, 3) = 3;
// Linear background passes used by the capture tool: 1 gas, 2 stars, 3 full sky.
uniform int sky_pass = 0;

vec4 catalog_sample(ivec2 cell, uint seed) {
	// Integer hashing keeps the catalogs identical across GPU precisions.
	uvec4 h = uint(cell.x) * 1664525u + uint(cell.y) * 1013904223u + seed
			+ uvec4(0u, 374761393u, 668265263u, 2246822519u);
	h ^= h >> 16u;
	h *= 2246822519u;
	h ^= h >> 13u;
	h *= 3266489917u;
	h ^= h >> 16u;
	return vec4(h >> 8u) / 16777216.0;
}

float star_occupancy(vec2 center, float width) {
	float edge = 1.0 - smoothstep(0.045, 0.40, min(center.x, width - center.x));
	// Broad patches change counts only. Flux and PSF width are independent
	// catalog draws; no per-frame noise enters position, color, or exposure.
	float clustering = 0.63 + 0.20 * sin(12.7 * center.x + 15.1 * center.y) + 0.17 * cos(24.6 * center.x - 8.5 * center.y);
	return (0.025 + 0.41 * edge) * clustering;
}

// Approximate erf component-wise for the pixel-integrated Gaussian.
vec4 erf4(vec4 x) {
	vec4 u = x * x;
	return sign(x) * sqrt(1.0 - exp(-u * (1.27323954 + 0.147 * u) / (1.0 + 0.147 * u)));
}

vec3 stellar_psf(vec2 d, float pixel, float sigma, float flux, float side, float temperature, int population, bool diffraction, float lens) {
	float d2 = dot(d, d);
	// Convolve the core with the pixel footprint (box variance w²/12).
	// The solid-angle factor retains the integrated energy of faint stars.
	float variance = sigma * sigma;
	float area = variance + pixel * pixel / 12.0;
	float core = exp(-0.5 * d2 / area) * variance / area;
	if (sky_quality == 3 && sigma < pixel && d2 < 32.0 * area) {
		vec4 bounds = erf4(vec4(d + 0.5 * pixel, d - 0.5 * pixel) / (1.41421356 * sigma));
		vec2 integral = bounds.xy - bounds.zw;
		core = 0.5 * PI * variance * integral.x * integral.y / (pixel * pixel);
	}
	vec3 tint = mix(vec3(0.46, 0.29, 0.95), vec3(0.32, 0.70, 1.0), smoothstep(0.40, 0.62, side));
	tint = mix(tint, vec3(0.82, 0.87, 1.0), 0.63 * temperature);
	vec3 white = mix(tint, vec3(0.98, 0.99, 1.0), 0.28 + 0.71 * smoothstep(0.25, 2.0, flux));
	vec3 light = core * white;
	float alpha2 = 5.5 * variance + pixel * pixel / 12.0;
	light += (population == 0 ? 0.045 : 0.17) * pow(1.0 + d2 / alpha2, -2.55) * tint * 5.5 * variance / alpha2;
	if (population == 2 && sky_quality > 0) {
		float halo = 0.009 * pow(1.0 + d2 / (42.0 * variance), -1.7);
		light += tint * halo * lens;
		if (sky_quality >= 2 && diffraction) {
			// A common aperture orientation, tapered with distance. Only
			// the brightest fraction of the two-percent catalog resolves it.
			vec2 axes = abs(mat2(vec2(0.93, 0.37), vec2(-0.37, 0.93)) * d);
			float cross_width = 0.5 * sigma + 0.23 * pixel;
			float spikes = exp(-min(axes.x, axes.y) / cross_width - max(axes.x, axes.y) / (4.7 * sigma));
			light += tint * 0.060 * spikes * lens;
		}
	}
	return flux * light;
}

// Compact stars within the brightest emission knots share the coordinates
// of the local radiation sources. Their optical profiles are screen-space
// even when the gas banks spread apart on a wide viewport.
vec3 embedded_star(vec2 p, vec2 source, vec2 pixel_scale, float pixel, float flux, float sigma, float lens) {
	vec2 d = (p - source) * pixel_scale;
	if (dot(d, d) > 0.00030) { return vec3(0.0); }
	return stellar_psf(d, pixel, sigma, flux, source.x, 0.15, 2, false, lens);
}

vec3 optical_stars(vec2 p, float width, float pixel, float time, int population, float lens) {
	// Equal occupancy and squared frequencies yield 85:13:2 source counts.
	float freq = population == 0 ? 71.5 : (population == 1 ? 28.0 : 11.0);
	vec2 grid = p * freq;
	ivec2 cell = ivec2(floor(grid));
	uint seed = 41381u + uint(population) * 81799u;
	vec4 source = catalog_sample(cell, seed);
	vec2 center = 0.16 + 0.68 * source.xy;
	vec2 pos = (vec2(cell) + center) / freq;
	if (source.z >= star_occupancy(pos, width)) { return vec3(0.0); }
	vec4 optics = catalog_sample(cell, seed + 51767u);
	vec2 d = (fract(grid) - center) / freq;
	float sigma = mix(0.00028, 0.00080, optics.x);
	float flux = population == 0 ? mix(0.007, 0.115, source.w * source.w) :
			(population == 1 ? mix(0.075, 1.1, source.w * source.w) : mix(0.75, 12.0, pow(source.w, 2.6)));
	if (population == 2 && optics.w > 0.65) { flux *= 1.0 + 0.018 * sin(time + TAU * optics.z); }
	return stellar_psf(d, pixel, sigma, flux, pos.x / width, optics.y, population, source.w > 0.78, lens);
}

vec3 display_sky(vec3 radiance) {
	// Apply the shoulder in linear light, then the sRGB display transfer.
	vec3 mapped = radiance / (1.0 + peak_flux(radiance));
	return mix(12.92 * mapped, 1.055 * pow(mapped, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), mapped));
}

vec3 space_background(vec2 uv, vec2 extent, vec3 art) {
	vec2 p = uv * extent * vec2(1.0, 16.0 / 9.0);
	float pixel = fwidth(p.x);
	float offset = uv.x - 0.5;
	uv.x = 0.5 + offset / (1.0 + (extent.x - 1.0) * (1.0 - 2.0 * abs(offset)));
	float side = spectral_side(uv);
	float orbit = TIME * TAU / 180.0;
	float transmission = 1.0;
	vec3 gas = vec3(0.0);
	float lod_bias = float(3 - sky_quality) * 0.70;
	for (int i = 0; i < 3; i++) {
		float depth = float(i);
		vec2 drift = (1.0 - 0.37 * depth) * vec2(0.0024 * sin(orbit + depth), 0.0012 * cos(orbit + 0.8 * depth));
		vec3 m = decode_column(texture(nebula_columns, vec3(uv + drift, depth), lod_bias).rgb);
		float breath = 1.0 - breath_depth * (1.0 - cos(TIME * TAU / 24.0 + depth * 0.65));
		gas += transmission * emitted_light(m, side) * breath;
		transmission *= exp(-m.z);
	}
	if (sky_quality > 0 && bloom_strength > 0.0) {
		vec3 b = texture(lens_glare, uv + 0.0011 * vec2(sin(orbit + 1.0), cos(orbit + 0.8))).rgb;
		b *= b;
		b *= b * 12.0;
		vec3 radii = vec3(0.20, sky_quality >= 2 ? 0.14 : 0.0, sky_quality == 3 ? 0.095 : 0.0);
		gas += dot(b, radii) * bloom_strength * mix(vec3(0.97, 0.23, 0.95), vec3(0.10, 0.88, 1.0), side);
	}
	gas *= nebula_brightness * smoothstep(0.0, 0.72, sky_reveal);
	vec3 stars = transmission * optical_stars(p, extent.x, pixel, orbit * 10.0, 0, bloom_strength);
	stars += mix(transmission, 1.0, 0.45) * optical_stars(p, extent.x, pixel, orbit * 12.0, 1, bloom_strength);
	stars += optical_stars(p, extent.x, pixel, orbit * 15.0, 2, bloom_strength);
	vec2 field = uv * vec2(1.0, 16.0 / 9.0);
	vec2 pixel_scale = vec2(pixel) / max(fwidth(field), vec2(0.000001));
	stars += embedded_star(field, VIOLET_CORE, pixel_scale, pixel, 7.0, 0.00082, bloom_strength);
	stars += embedded_star(field, VIOLET_COMPANION, pixel_scale, pixel, 3.9, 0.00063, bloom_strength);
	stars += embedded_star(field, CYAN_CORE, pixel_scale, pixel, 6.8, 0.00078, bloom_strength);
	stars += embedded_star(field, CYAN_COMPANION, pixel_scale, pixel, 4.3, 0.00073, bloom_strength);
	stars *= star_brightness * smoothstep(0.52, 1.0, sky_reveal);
	if (sky_pass != 0) { return display_sky(sky_pass == 1 ? gas : (sky_pass == 2 ? stars : gas + stars)); }
	float background = 1.0 - smoothstep(0.070, 0.17, peak_flux(art));
	vec3 night = mix(art, art * vec3(0.43, 0.60, 1.02), smoothstep(0.0, 0.72, sky_reveal));
	return mix(art, night + (1.0 - night) * display_sky(gas + stars), background);
}
