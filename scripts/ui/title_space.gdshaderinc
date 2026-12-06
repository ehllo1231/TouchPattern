#include "res://scripts/ui/title_radiance.gdshaderinc"

// Orbit geometry in the title illustration's own pixel coordinates.
const vec2 TITLE_ART_SIZE = vec2(1080.0, 1920.0);
const vec2 ORBIT_CENTER = vec2(540.0, 750.0);
const float ORBIT_RADIUS = 294.0;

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

vec3 stellar_psf(vec2 d, float pixel, float sigma, float halo_radius, float flux, float side, float temperature, vec4 gas_color, int population, bool diffraction, float lens) {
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
	float right = smoothstep(0.30, 0.70, side);
	vec3 tint = mix(mix(vec3(0.69, 0.095, 0.77), vec3(0.32, 0.24, 1.0), temperature),
			mix(vec3(0.06, 0.82, 0.79), vec3(0.21, 0.45, 1.0), temperature), right);
	tint = mix(tint, gas_color.rgb, gas_color.a);
	vec3 white = mix(tint, vec3(1.0), 0.25 + 0.74 * smoothstep(0.20, 2.3, flux));
	vec3 light = core * white * (population == 2 ? 1.55 : 1.0);
	float inner_width = population == 2 ? mix(0.00148, 0.00235, smoothstep(6.0, 16.0, flux)) : 1.7 * sigma;
	float inner_var = inner_width * inner_width;
	float alpha2 = inner_var + pixel * pixel / 12.0;
	float inner = pow(1.0 + d2 / alpha2, -2.35) * inner_var / alpha2;
	light += (population == 0 ? 0.032 : (population == 1 ? 0.15 : 0.25)) * inner * tint;
	if (population == 2 && sky_quality > 0) {
		float halo = pow(1.0 + d2 / (halo_radius * halo_radius), -1.98);
		light += tint * mix(0.012, 0.026, smoothstep(5.5, 16.0, flux)) * halo * lens;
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

// Cull whole sources, including their PSF support, in title-art space.
bool intersects_orbit(vec2 pos, vec2 orbit_center, float support, float pixel) {
	return abs(length(pos - orbit_center) - ORBIT_RADIUS / TITLE_ART_SIZE.x)
			< support + 2.5 / TITLE_ART_SIZE.x + pixel;
}

// Position in the gas field, flux and angular core width of the named stars.
const vec4 PLACED_STARS[8] = {
	vec4(VIOLET_CORE, 16.0, 0.00124), vec4(VIOLET_COMPANION, 7.8, 0.00068),
	vec4(CYAN_CORE, 17.5, 0.00125), vec4(CYAN_COMPANION, 9.8, 0.00077),
	vec4(0.138, 1.064, 10.2, 0.00112), vec4(0.878, 0.162, 11.5, 0.00102),
	vec4(0.064, 1.413, 7.8, 0.00106), vec4(0.764, 0.109, 9.4, 0.00116)
};

vec3 placed_stars(vec2 p, vec2 extent, vec2 orbit_center, vec4 gas_color, float pixel) {
	const float support = 0.036;
	vec3 light = vec3(0.0);
	for (int i = 0; i < PLACED_STARS.length(); i++) {
		vec4 source = PLACED_STARS[i];
		float y = source.y * extent.y;
		if (abs(p.y - y) >= support) { continue; }
		// Inverse of the gas bank's horizontal projection on wide viewports.
		float offset = source.x - 0.5;
		float u = 0.5 + offset * extent.x / (1.0 + 2.0 * abs(offset) * (extent.x - 1.0));
		vec2 pos = vec2(u * extent.x, y);
		vec2 d = p - pos;
		float d2 = dot(d, d);
		if (d2 >= support * support || intersects_orbit(pos, orbit_center, support, pixel)) { continue; }
		float halo_radius = (0.0042 + 0.0016 * source.x) * star_halo_scale;
		light += (1.0 - smoothstep(0.000625, support * support, d2))
				* stellar_psf(d, pixel, source.w * star_core_scale, halo_radius, source.z, source.x,
						fract(source.y * 3.7), gas_color, 2, false, bloom_strength);
	}
	return light;
}

vec3 optical_stars(vec2 p, float width, vec2 orbit_center, vec4 gas_color, float pixel, float time, int population) {
	// Squared grid frequencies set the relative population sizes.
	float freq = population == 0 ? 71.5 : (population == 1 ? 28.0 : 11.0);
	vec2 grid = p * freq;
	ivec2 cell = ivec2(floor(grid));
	uint seed = 41381u + uint(population) * 81799u;
	vec4 source = catalog_sample(cell, seed);
	vec2 center = 0.16 + 0.68 * source.xy;
	vec2 pos = (vec2(cell) + center) / freq;
	// Thin the original seeded catalog in place, preserving its rare brightest sources.
	float keep = population == 0 ? 0.40 : (population == 2 && source.w > 0.84 ? 1.0 : 0.60);
	if (source.z >= keep * star_occupancy(pos, width)) { return vec3(0.0); }
	vec4 optics = catalog_sample(cell, seed + 51767u);
	vec2 d = (fract(grid) - center) / freq;
	float sigma = mix(0.00028, 0.00080, optics.x);
	float flux = population == 0 ? mix(0.007, 0.115, source.w * source.w) :
			(population == 1 ? mix(0.075, 1.1, source.w * source.w) : mix(0.75, 12.0, pow(source.w, 2.6)));
	if (population == 2 && optics.w > 0.65) { flux *= 1.0 + 0.018 * sin(time + TAU * optics.z); }
	float halo_radius = mix(0.0032, 0.0064, optics.z) * star_halo_scale;
	vec2 room = min(center, 1.0 - center) / freq;
	float aperture = min(room.x, room.y);
	if (population < 2) { aperture = min(aperture, 1.5 * pixel + 6.0 * sigma * star_core_scale); }
	if (intersects_orbit(pos, orbit_center, aperture, pixel)) { return vec3(0.0); }
	vec3 star = stellar_psf(d, pixel, sigma * star_core_scale, halo_radius, flux,
			pos.x / width, optics.y, gas_color, population, source.w > 0.92, bloom_strength);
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
		vec4 m = decode_column(texture(nebula_columns, vec3(uv + drift, depth), lod_bias));
		float breath = 1.0 - breath_depth * (1.0 - cos(TIME * TAU / 24.0 + depth * 0.65));
		gas += transmission * emitted_light(m, side) * breath;
		transmission *= exp(-m.z);
	}
	float local_flux = peak_flux(gas);
	vec4 gas_color = vec4(gas / max(local_flux, 0.0001), 0.64 * smoothstep(0.008, 0.34, local_flux));
	if (bloom_strength > 0.0) {
		vec2 pitch = 1.0 / vec2(textureSize(lens_glare, 0));
		vec2 drift = 0.0011 * vec2(sin(orbit + 1.0), cos(orbit + 0.8));
		vec2 glare_uv = clamp(uv + drift, 0.5 * pitch * vec2(3.0, 1.0), 1.0 - 0.5 * pitch * vec2(3.0, 1.0));
		const vec3 weights = vec3(0.21, 0.084, 0.042);
		for (int i = 0; i < sky_quality; i++) {
			vec3 b = texture(lens_glare, vec2((glare_uv.x + float(i)) / 3.0, glare_uv.y)).rgb;
			b *= b;
			gas += (b * b) * (12.0 * weights[i] * bloom_strength);
		}
	}
	gas *= nebula_brightness * smoothstep(0.0, 0.72, sky_reveal);
	vec2 orbit_center = (ORBIT_CENTER + 0.5 * (extent - 1.0) * TITLE_ART_SIZE) / TITLE_ART_SIZE.x;
	vec3 stars = transmission * optical_stars(p, extent.x, orbit_center, gas_color, pixel, orbit * 10.0, 0);
	stars += mix(transmission, 1.0, 0.45) * optical_stars(p, extent.x, orbit_center, gas_color, pixel, orbit * 12.0, 1);
	stars += optical_stars(p, extent.x, orbit_center, gas_color, pixel, orbit * 15.0, 2);
	stars += placed_stars(p, extent, orbit_center, gas_color, pixel);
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
