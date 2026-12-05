#include "res://scripts/ui/title_radiance.gdshaderinc"

uniform sampler2DArray nebula_columns : repeat_disable, filter_linear_mipmap;
uniform sampler2D lens_glare : repeat_disable, filter_linear;
uniform float sky_reveal : hint_range(0.0, 1.0) = 1.0;
uniform float nebula_brightness : hint_range(0.0, 2.0) = 1.0;
uniform float star_brightness : hint_range(0.0, 2.0) = 1.0;
uniform float star_core_scale : hint_range(0.5, 1.5) = 1.0;
uniform float star_halo_scale : hint_range(0.5, 2.0) = 1.0;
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

vec3 stellar_psf(vec2 d, float pixel, float sigma, float halo_radius, float flux, float side, float temperature, int population, bool diffraction, float lens) {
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
	// Core size, scattering radius and spectral type are independent.
	vec3 tint = mix(vec3(0.41, 0.19, 1.0), vec3(0.16, 0.58, 1.0), smoothstep(0.30, 0.70, side));
	tint = mix(tint, vec3(0.62, 0.81, 1.0), smoothstep(0.18, 0.91, temperature));
	vec3 white = mix(tint, vec3(1.0), 0.27 + 0.72 * smoothstep(0.25, 2.0, flux));
	vec3 light = core * white * (population == 2 ? 1.55 : 1.0);
	float inner_width = population == 2 ? 0.00155 : 1.7 * sigma;
	float inner_var = inner_width * inner_width;
	float alpha2 = inner_var + pixel * pixel / 12.0;
	float inner = pow(1.0 + d2 / alpha2, -2.35) * inner_var / alpha2;
	light += (population == 0 ? 0.032 : (population == 1 ? 0.12 : 0.26)) * inner * tint;
	if (population == 2 && sky_quality > 0) {
		float halo = pow(1.0 + d2 / (halo_radius * halo_radius), -1.98);
		light += tint * 0.011 * halo * lens;
		if (sky_quality >= 2 && diffraction) {
			// A common aperture orientation, tapered with distance. Only
			// the brightest fraction of the two-percent catalog resolves it.
			vec2 axes = abs(mat2(vec2(0.93, 0.37), vec2(-0.37, 0.93)) * d);
			float cross_width = 0.29 * sigma + 0.21 * pixel;
			float spikes = exp(-min(axes.x, axes.y) / cross_width - max(axes.x, axes.y) / (4.7 * sigma));
			light += tint * 0.078 * spikes * lens;
		}
	}
	return flux * light;
}

// Compact stars within the brightest emission knots share the coordinates
// of the local radiation sources. Their optical profiles are screen-space
// even when the gas banks spread apart on a wide viewport.
vec3 embedded_star(vec2 p, vec2 source, vec2 pixel_scale, float pixel, float flux, float sigma, float lens) {
	vec2 d = (p - source) * pixel_scale;
	float d2 = dot(d, d);
	if (d2 >= 0.001296) { return vec3(0.0); }
	float halo_radius = (0.0042 + 0.0016 * source.x) * star_halo_scale;
	return (1.0 - smoothstep(0.000625, 0.001296, d2))
			* stellar_psf(d, pixel, sigma * star_core_scale, halo_radius, flux, source.x, 0.15, 2, false, lens);
}

vec3 optical_stars(vec2 p, float width, float pixel, float time, int population, float lens) {
	// Squared grid frequencies set the relative population sizes.
	float freq = population == 0 ? 71.5 : (population == 1 ? 28.0 : 11.0);
	vec2 grid = p * freq;
	ivec2 cell = ivec2(floor(grid));
	uint seed = 41381u + uint(population) * 81799u;
	vec4 source = catalog_sample(cell, seed);
	vec2 center = 0.16 + 0.68 * source.xy;
	vec2 pos = (vec2(cell) + center) / freq;
	// Thin the original seeded catalog in place, preserving its rare brightest sources.
	float keep = population == 2 && source.w > 0.84 ? 1.0 : 0.60;
	if (source.z >= keep * star_occupancy(pos, width)) { return vec3(0.0); }
	vec4 optics = catalog_sample(cell, seed + 51767u);
	vec2 d = (fract(grid) - center) / freq;
	float sigma = mix(0.00028, 0.00080, optics.x);
	float flux = population == 0 ? mix(0.007, 0.115, source.w * source.w) :
			(population == 1 ? mix(0.075, 1.1, source.w * source.w) : mix(0.75, 12.0, pow(source.w, 2.6)));
	if (population == 2 && optics.w > 0.65) { flux *= 1.0 + 0.018 * sin(time + TAU * optics.z); }
	float halo_radius = mix(0.0032, 0.0064, optics.z) * star_halo_scale;
	vec3 star = stellar_psf(d, pixel, sigma * star_core_scale, halo_radius, flux,
			pos.x / width, optics.y, population, source.w > 0.92, lens);
	// Taper the optically faint tail before the nearest edge of each cell.
	vec2 room = min(center, 1.0 - center) / freq;
	float aperture = min(room.x, room.y);
	return star * (1.0 - smoothstep(0.56 * aperture * aperture, aperture * aperture, dot(d, d)));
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
		vec3 radii = vec3(0.20, sky_quality >= 2 ? 0.085 : 0.0, sky_quality == 3 ? 0.038 : 0.0);
		gas += dot(b, radii) * bloom_strength * mix(vec3(0.97, 0.23, 0.95), vec3(0.10, 0.88, 1.0), side);
	}
	gas *= nebula_brightness * smoothstep(0.0, 0.72, sky_reveal);
	vec3 stars = transmission * optical_stars(p, extent.x, pixel, orbit * 10.0, 0, bloom_strength);
	stars += mix(transmission, 1.0, 0.45) * optical_stars(p, extent.x, pixel, orbit * 12.0, 1, bloom_strength);
	stars += optical_stars(p, extent.x, pixel, orbit * 15.0, 2, bloom_strength);
	vec2 field = uv * vec2(1.0, 16.0 / 9.0);
	vec2 pixel_scale = vec2(pixel) / max(fwidth(field), vec2(0.000001));
	stars += embedded_star(field, VIOLET_CORE, pixel_scale, pixel, 13.0, 0.00086, bloom_strength);
	stars += embedded_star(field, VIOLET_COMPANION, pixel_scale, pixel, 7.8, 0.00068, bloom_strength);
	stars += embedded_star(field, CYAN_CORE, pixel_scale, pixel, 13.6, 0.00084, bloom_strength);
	stars += embedded_star(field, CYAN_COMPANION, pixel_scale, pixel, 9.8, 0.00077, bloom_strength);
	stars *= star_brightness * smoothstep(0.52, 1.0, sky_reveal);
	if (sky_pass != 0) { return display_sky(sky_pass == 1 ? gas : (sky_pass == 2 ? stars : gas + stars)); }
	float background = 1.0 - smoothstep(0.070, 0.17, peak_flux(art));
	vec3 night = mix(art, art * vec3(0.43, 0.60, 1.02), smoothstep(0.0, 0.72, sky_reveal));
	vec3 light = gas + stars;
	// The illustration has a blue-black floor. Keep the foreground ink
	// intact while allowing compact HDR peaks to reach white over that floor.
	float clear_sky = 1.0 - smoothstep(0.065, 0.105, max(art.r, art.g));
	clear_sky *= 1.0 - smoothstep(0.116, 0.16, art.b);
	float sky_coverage = mix(background, 1.0, clear_sky * smoothstep(0.65, 3.1, peak_flux(light)));
	return mix(art, night, background) + sky_coverage * (1.0 - night) * display_sky(light);
}
