// The starless artwork supplies gas structure only. The star catalog is
// generated separately, so its colors, timing and placement remain editable.
uniform sampler2D gas_art : source_color, repeat_disable, filter_linear_mipmap;
uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap;

const vec2 violet_knot = vec2(0.145, 0.135);
const vec2 teal_knot = vec2(0.874, 0.643);

vec4 nebula_light(vec2 uv) {
	float east = smoothstep(0.40, 0.62, uv.x);
	vec2 flow = 0.004 * vec2(sin(sky_time * 0.065), sin(sky_time * 0.046));
	vec2 turbulence = vec2(texture(cloud_noise, uv * 1.24 + flow).r,
			texture(cloud_noise, uv * 1.19 + 0.37 - flow).r) - 0.5;
	// Frame the near violet wall above the orbit and the more distant
	// southwest shelf below it. No sampling depends on glyph or logo geometry.
	float north = exp(-70.0 * (uv.y - 0.23) * (uv.y - 0.23));
	float south = exp(-57.0 * (uv.y - 0.60) * (uv.y - 0.60));
	vec2 plate = uv;
	plate.y += (1.0 - east) * (0.055 * north - 0.057 * south);
	plate.x += south * mix(-0.28 * uv.x, 0.14 * (1.0 - uv.x), east);
	// The upper western wall turns away into the left edge at mid-height.
	plate.x += (1.0 - east) * 0.62 * uv.x * exp(-90.0 * (uv.y - 0.36) * (uv.y - 0.36));
	plate.x += east * north * 0.28 * (1.0 - uv.x);
	plate.y -= east * north * 0.021;
	vec2 front_uv = plate + flow * turbulence;
	vec2 rear_uv = plate - flow * (0.35 + turbulence);

	// Let the fine, nearer folds drift across a broader, slower glow.
	vec3 front = texture(gas_art, front_uv).rgb;
	vec3 local_glow = textureLod(gas_art, front_uv, 4.0).rgb;
	vec3 far_glow = textureLod(gas_art, rear_uv, 4.0).rgb;
	vec3 gas = max(front - 0.80 * local_glow, vec3(0.0)) + 0.80 * far_glow;
	// A broad halo is visible through low-density gas around the narrow rims.
	gas += 0.18 * textureLod(gas_art, rear_uv, 6.0).rgb;
	float peak = max(gas.r, max(gas.g, gas.b));
	// Illumination is concentrated where embedded stars meet the gas wall.
	vec2 to_knot = (uv - violet_knot) * vec2(1.0, 1.78);
	float illumination = 0.57 + 0.28 * south + 0.81 * exp(-260.0 * dot(to_knot, to_knot));
	vec2 to_teal = (uv - teal_knot) * vec2(1.0, 1.78);
	vec2 north_teal = (uv - vec2(0.892, 0.174)) * vec2(1.0, 1.78);
	float teal_light = 1.45 + 1.35 * south + 0.66 * exp(-195.0 * dot(to_teal, to_teal))
			+ 1.1 * exp(-160.0 * dot(north_teal, north_teal));
	float energy = mix(illumination * 1.34 * pow(peak, 1.40), teal_light * peak, east);
	energy += 0.38 * max(0.0, front.b - local_glow.b);
	float hot = smoothstep(0.25, 0.85, energy);
	vec3 violet = mix(vec3(0.45, 0.075, 1.0), vec3(0.89, 0.35, 1.0), hot);
	vec3 teal = mix(vec3(0.018, 0.50, 1.0), vec3(0.05, 0.92, 1.0), hot);
	vec3 hue = mix(mix(violet, teal, east), gas / max(peak, 0.001), 0.12);
	float shoulder = max(energy - 0.70, 0.0);
	float exposed = min(energy, 0.70) + shoulder / (1.0 + 2.9 * shoulder);
	// A second, more distant veil has its own scale, color and parallax.
	vec2 veil_uv = mix(vec2(1.12 * uv.x, 0.88 * uv.y + 0.045),
			vec2(0.24 + 0.76 * uv.x, 0.78 * uv.y + 0.012), east);
	float veil = textureLod(gas_art, veil_uv - flow * 0.6, 2.5).b;
	vec3 scattered = mix(vec3(0.059, 0.019, 0.21), vec3(0.008, 0.19, 0.33), east) * veil;
	return vec4(hue * exposed + scattered, exp(-1.3 * max(far_glow.b, far_glow.g)));
}

float star_hash(vec2 cell) {
	vec3 h = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

vec3 stellar_profile(float d2, float width, float pixel_width, float flux, vec3 tint) {
	// Integrate unresolved cores approximately over the pixel footprint.
	float footprint = width * width + 0.25 * pixel_width * pixel_width;
	float core = pow(1.0 + d2 / footprint, -2.25) * width * width / footprint;
	float wings = pow(1.0 + d2 / (footprint * 11.0), -1.65);
	float scatter = exp(-sqrt(d2) / (2.75 * width)) * 0.14 * smoothstep(0.69, 0.97, flux);
	return core * mix(tint, vec3(0.98, 0.95, 1.0), 0.56 * flux) + (0.19 * flux * wings + scatter) * tint;
}

vec3 star_field(vec2 p, float cells, float pixel_width, float size_scale, float seed) {
	vec2 cell = floor(p * cells) + seed;
	float rank = star_hash(cell + 2.6);
	vec2 jitter = vec2(star_hash(cell + 16.5), star_hash(cell + 31.2));
	vec2 offset = mix(vec2(0.14), vec2(0.86), jitter);
	vec2 position = (cell - seed + offset) / cells;
	bool east = position.x > 0.5;
	float inland = east ? 1.0 - position.x : position.x;
	// Sample each star's birthplace along an irregular side bank. The entire
	// point-spread profile follows the star; there is no screen-space cutout.
	float reach = 0.195 + 0.040 * sin(position.y * 5.3 + (east ? 1.2 : 0.0));
	reach += 0.17 * exp(-5.0 * position.y) + 0.075 * smoothstep(1.20, 1.72, position.y);
	float birth_chance = 1.0 - smoothstep(reach * 0.53, reach + 0.06, inland);
	if (star_hash(cell + 59.4) >= birth_chance) {
		return vec3(0.0);
	}
	vec2 d = (fract(p * cells) - offset) / cells;
	float d2 = dot(d, d);
	float flux = pow(rank, 7.8);
	float width = size_scale * mix(0.00052, 0.0016, flux) * (0.76 + 0.50 * star_hash(cell + 71.8));
	float hue = star_hash(cell + 11.1);
	vec3 tint = east ? mix(vec3(0.10, 0.65, 0.97), vec3(0.28, 0.97, 0.84), hue)
			: mix(vec3(0.47, 0.20, 1.0), vec3(0.80, 0.35, 1.0), hue);
	float phase = TAU * star_hash(cell + 47.3);
	float twinkle = 0.5 + 0.5 * sin(TAU * sky_time / star_period + phase);
	float intensity = (0.08 + 2.70 * flux) * mix(1.0, 0.42 + 0.58 * twinkle, 0.30 + flux * 0.70);
	// Fade negligible outer wings before reaching a neighboring cell.
	float profile_edge = 1.0 - smoothstep(0.10, 0.14, sqrt(d2) * cells);
	return profile_edge * intensity * stellar_profile(d2, width, pixel_width, flux, tint);
}

vec3 title_sky(vec2 uv, vec3 art) {
	vec2 p = uv * vec2(1.0, 16.0 / 9.0);
	float pixel_width = fwidth(p.x);
	float cloud_fade = smoothstep(0.5, 0.5 + nebula_reveal, sky_time);
	float breath = 0.5 - 0.5 * cos(TAU * (sky_time - 0.5 - nebula_reveal) / nebula_period);
	float cloud_level = cloud_fade * nebula_brightness * (1.0 - nebula_depth * breath);
	vec4 volume = vec4(0.0, 0.0, 0.0, 1.0);
	if (cloud_level > 0.0) {
		volume = nebula_light(uv);
	}
	vec3 sky = volume.rgb * cloud_level;
	float star_level = star_brightness * smoothstep(star_delay, star_delay + star_reveal, sky_time);
	if (star_level > 0.0) {
		float transmission = mix(1.0, volume.a, clamp(cloud_level, 0.0, 1.0));
		vec3 distant = star_field(p, 33.1, pixel_width, 0.67, 13.0);
		vec3 near = star_field(p, 13.1, pixel_width, 1.13, 7.0);
		vec2 to_violet = p - violet_knot * vec2(1.0, 16.0 / 9.0);
		vec2 to_teal = p - teal_knot * vec2(1.0, 16.0 / 9.0);
		float phase = TAU * sky_time / star_period;
		vec3 embedded = (1.24 + 0.34 * cos(phase)) * stellar_profile(
				dot(to_violet, to_violet), 0.0016, pixel_width, 0.95, vec3(0.72, 0.31, 1.0));
		embedded += (1.15 + 0.29 * sin(phase)) * stellar_profile(
				dot(to_teal, to_teal), 0.0014, pixel_width, 0.95, vec3(0.22, 0.85, 0.95));
		sky += star_level * (0.62 * distant * transmission + near + embedded * sqrt(transmission));
	}
	// Roll the dark sky toward deep blue as the gas appears. Bright artwork
	// keeps the original exposure regardless of its position on the screen.
	float shadows = 1.0 - smoothstep(0.067, 0.18, max(art.r, max(art.g, art.b)));
	vec3 night = art * mix(vec3(1.0), vec3(0.45, 0.70, 1.06), shadows * clamp(cloud_level, 0.0, 1.0));
	return night + (1.0 - night) * min(sky, vec3(1.0));
}
