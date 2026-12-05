// The noise tile carries scalar turbulence only. Gas, extinction and stars are
// evaluated in portrait sky coordinates independent of the title artwork.
uniform sampler2D cloud_noise : repeat_enable, filter_linear_mipmap, hint_default_black;

float turbulence(vec2 p) {
	return texture(cloud_noise, p).r;
}

const vec2 violet_source = vec2(0.201, 0.193);
const vec2 blue_source = vec2(0.946, 0.262);

// Broad illuminated regions in the cloud, in screen-width units.
// The axes set their inclination; overlap allows light to pass between them.
vec2 light_region(vec2 p, vec2 origin, vec2 axis, vec2 scale, float ripple) {
	vec2 d = p - origin;
	vec2 q = vec2(dot(d, axis), dot(d, vec2(-axis.y, axis.x))) / scale;
	float envelope = exp(-0.5 * dot(q, q));
	// Light peaks at the broken inner face of the cloud and leaks into the
	// thin gas behind it. The other side is a broad, dim column of dust.
	float face = q.y + ripple + 0.38 * q.x * q.x;
	float front = exp(-abs(face) * 6.1);
	float interior = smoothstep(-0.02, 0.44, face) * exp(-max(face, 0.0) * 1.08);
	float lamps = 0.36 + 0.79 * exp(-4.6 * (q.x + 0.10) * (q.x + 0.10))
			+ 0.42 * exp(-26.0 * (q.x - 0.89) * (q.x - 0.89));
	return envelope * vec2(0.084 + lamps * (0.91 * interior + 1.16 * front + 0.17 * exp(-abs(face))), smoothstep(-0.46, 0.78, face));
}

// RGB is emitted light. Alpha is the fraction of background starlight transmitted.
vec4 nebula_volume(vec2 p) {
	vec2 drift = 0.009 * vec2(sin(sky_time * 0.048), sin(sky_time * 0.031));
	vec2 q = p + drift;
	vec2 warp = vec2(turbulence(q * 0.64), turbulence(q * 0.71 + 0.39)) - 0.5;
	vec2 cloud = p + 0.105 * warp;
	float ripple = (turbulence(q * 1.48 + 0.19 + 0.09 * warp) - 0.49) * 0.65 + 0.23 * (turbulence(q * 5.1 + 0.043 * warp) - 0.5);
	vec2 violet = light_region(cloud, vec2(0.205, 0.22), vec2(-0.80, 0.60), vec2(0.315, 0.115), ripple)
			+ 0.65 * light_region(cloud, vec2(0.045, 1.045), vec2(0.70, 0.71), vec2(0.23, 0.084), ripple);
	vec2 blue = light_region(cloud, vec2(0.947, 0.262), vec2(0.66, -0.75), vec2(0.201, 0.078), ripple)
			+ 0.84 * light_region(cloud, vec2(0.849, 1.17), vec2(0.81, -0.59), vec2(0.27, 0.10), ripple);
	// A tenuous blue-violet veil sits farther away than the bright cloud face.
	vec3 veil = vec3(0.085, 0.027, 0.21) * light_region(cloud, vec2(0.29, 0.053), vec2(0.93, -0.37), vec2(0.43, 0.093), ripple).x
			+ vec3(0.008, 0.072, 0.12) * light_region(cloud, vec2(0.96, 0.53), vec2(0.72, -0.70), vec2(0.23, 0.082), ripple).x;
	vec2 to_violet = p - violet_source;
	vec2 to_blue = p - blue_source;
	// Nearby illuminators pick out small areas along the cloud wall.
	violet.x *= 0.89 + 0.46 / (1.0 + 1500.0 * dot(to_violet, to_violet));
	blue.x *= 0.89 + 0.43 / (1.0 + 1200.0 * dot(to_blue, to_blue));
	vec3 emission = violet.x * vec3(0.68, 0.19, 1.0) + blue.x * vec3(0.045, 0.70, 0.94);
	float gas = min(violet.y + blue.y, 1.0);
	vec3 light = vec3(0.0);
	float transmission = 1.0;
	// Composite nearby dust and emitting gas first, then light behind it.
	for (int i = 0; i < 5; i++) {
		float z = float(i) * 0.25;
		vec2 sample_pos = q + warp * 0.048 + z * vec2(0.080, -0.043);
		float field = turbulence(sample_pos * 1.16 + vec2(0.28, 0.63));
		float detail = turbulence(sample_pos * 3.7 + vec2(field * 0.018, -field * 0.025));
		float density = 0.76 * field + 0.24 * detail;
		float dust = smoothstep(0.52, 0.76, density);
		float tau = gas * (0.035 + dust * 1.6);
		float absorbed = 1.0 - exp(-tau);
		float lit = smoothstep(0.29, 0.72, density);
		float knots = smoothstep(0.32, 0.73, detail);
		float grit = turbulence(q * 12.0 + z * 0.032);
		float source = (0.017 + lit * (0.057 + 0.19 * knots) + 0.15 * knots * knots)
				* (0.77 + 0.46 * grit);
		light += transmission * emission * source * (1.0 - absorbed * 0.5);
		transmission *= 1.0 - absorbed;
	}
	// Dense, illuminated pockets approach a pale blue-white at the crest.
	light += transmission * veil * (0.12 + 0.88 * turbulence(q * 2.8 + 0.27));
	float peak = max(light.r, max(light.g, light.b));
	float shoulder = max(0.0, peak - 0.55);
	light *= (peak - shoulder + shoulder / (1.0 + 1.8 * shoulder)) / max(peak, 0.0001);
	light += vec3(0.17, 0.16, 0.12) * smoothstep(0.46, 1.18, peak);
	return vec4(light, transmission);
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
	float scatter = exp(-sqrt(d2) / (2.75 * width)) * 0.19 * smoothstep(0.69, 0.97, flux);
	return core * mix(tint, vec3(0.98, 0.95, 1.0), 0.77 * flux) + (0.19 * flux * wings + scatter) * tint;
}

vec3 star_field(vec2 p, float cells, float pixel_width, float size_scale) {
	vec2 cell = floor(p * cells);
	float rank = star_hash(cell + 2.6);
	vec2 jitter = vec2(star_hash(cell + 16.5), star_hash(cell + 31.2));
	vec2 d = (fract(p * cells) - mix(vec2(0.14), vec2(0.86), jitter)) / cells;
	float d2 = dot(d, d);
	float flux = pow(rank, 7.8);
	float width = size_scale * mix(0.00052, 0.0016, flux) * (0.76 + 0.50 * star_hash(cell + 71.8));
	vec3 tint = mix(vec3(0.68, 0.25, 1.0), vec3(0.17, 0.69, 1.0), smoothstep(0.34, 0.66, star_hash(cell + 11.1)));
	float phase = TAU * star_hash(cell + 47.3);
	float twinkle = 0.5 + 0.5 * sin(TAU * sky_time / star_period + phase);
	float intensity = (0.08 + 2.70 * flux) * mix(1.0, 0.42 + 0.58 * twinkle, 0.30 + flux * 0.70);
	// Fade negligible outer wings before reaching a neighboring cell.
	float profile_edge = 1.0 - smoothstep(0.10, 0.14, sqrt(d2) * cells);
	return profile_edge * intensity * stellar_profile(d2, width, pixel_width, flux, tint);
}

vec3 title_sky(vec2 uv) {
	vec2 p = uv * vec2(1.0, 16.0 / 9.0);
	float pixel_width = fwidth(p.x);
	float cloud_fade = smoothstep(0.5, 0.5 + nebula_reveal, sky_time);
	float breath = 0.5 - 0.5 * cos(TAU * (sky_time - 0.5 - nebula_reveal) / nebula_period);
	float cloud_level = cloud_fade * nebula_brightness * (1.0 - nebula_depth * breath);
	vec4 volume = vec4(0.0, 0.0, 0.0, 1.0);
	if (cloud_level > 0.0) {
		volume = nebula_volume(p);
	}
	vec3 sky = volume.rgb * cloud_level;
	float star_level = star_brightness * smoothstep(star_delay, star_delay + star_reveal, sky_time);
	if (star_level > 0.0) {
		float transmission = mix(1.0, volume.a, clamp(cloud_level, 0.0, 1.0));
		vec3 distant = star_field(p + 0.371, 28.4, pixel_width, 0.58);
		vec3 near = star_field(p, 9.6, pixel_width, 1.42);
		vec2 dv = p - violet_source;
		vec2 db = p - blue_source;
		float phase = TAU * sky_time / star_period;
		vec3 embedded = (1.85 + 0.45 * sin(phase)) * stellar_profile(dot(dv, dv), 0.0019, pixel_width, 1.0, vec3(0.74, 0.29, 1.0));
		embedded += (1.70 + 0.38 * cos(phase + 0.8)) * stellar_profile(dot(db, db), 0.0015, pixel_width, 1.0, vec3(0.24, 0.74, 1.0));
		sky += star_level * (0.62 * distant * transmission + near + embedded * sqrt(transmission));
	}
	return sky;
}
