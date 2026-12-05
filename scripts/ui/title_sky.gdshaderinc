// Coordinates in the sky use the portrait artwork width as one unit.
const float sky_aspect = 16.0 / 9.0;

float sky_hash(vec2 cell) {
	vec3 h = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
	h += dot(h, h.yzx + 33.33);
	return fract((h.x + h.y) * h.z);
}

float sky_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(sky_hash(cell), sky_hash(cell + vec2(1, 0)), u.x),
			mix(sky_hash(cell + vec2(0, 1)), sky_hash(cell + vec2(1, 1)), u.x), u.y);
}

float cloud_noise(vec2 p) {
	const mat2 turn = mat2(vec2(1.72, 1.10), vec2(-1.10, 1.72));
	float sum = 0.0;
	float amplitude = 0.53;
	for (int i = 0; i < 4; i++) {
		sum += amplitude * sky_noise(p);
		p = turn * p + vec2(7.1, 13.8);
		amplitude *= 0.5;
	}
	return sum;
}

vec3 nebula_light(vec2 uv) {
	vec2 p = uv * vec2(1.0, sky_aspect);
	vec2 drift = vec2(sin(sky_time * 0.039), sin(sky_time * 0.052)) * 0.045;
	vec2 warp = vec2(cloud_noise(p * 4.5 + drift + 3.1), cloud_noise(p * 5.1 - drift + 17.0)) - 0.5;
	vec2 q = p + warp * 0.22;
	// Each bank tapers before it meets the other side of the composition.
	float west = 1.0 - smoothstep(0.06, 0.43, p.x);
	float east = smoothstep(0.44, 0.88, p.x);
	float north_west = abs(q.y + q.x * 0.77 - 0.43);
	float south_west = abs(q.y - q.x * 0.95 - 0.91);
	float coast = q.y + q.x * 1.03 - 1.22;
	float north_east = min(abs(coast), abs(coast - 0.22) + 0.034);
	float south_east = abs(q.y + q.x * 0.81 - 1.86);
	float violet = min(north_west, south_west);
	float teal = min(north_east, south_east);
	float violet_weight = mix(west, 1.0, smoothstep(-0.07, 0.07, south_west - north_west));
	float teal_weight = east * mix(1.0, smoothstep(0.53, 0.84, p.x), smoothstep(-0.07, 0.07, south_east - north_east));
	float grain = cloud_noise(q * 16.0 + warp * 2.7 + drift);
	float curls = cloud_noise(q * 42.0 + vec2(grain * 3.1, warp.x * 3.5) - drift);
	float dust = 0.6 * grain + 0.4 * curls;
	// Fold a narrow luminous seam through a wider, partly transparent cloud.
	vec2 bank = vec2(violet, teal);
	vec2 weight = vec2(violet_weight, teal_weight);
	vec2 mist = exp(-bank * 13.5) * weight;
	vec2 rim = exp(-abs(bank + (grain - 0.60) * 0.15) * 41.0) * weight;
	float thread = 1.0 - smoothstep(0.01, 0.18, abs(curls - 0.54));
	float knot = smoothstep(0.26, 0.72, dust);
	vec2 gas = (0.045 + 0.46 * knot) * mist + rim * knot * (0.22 + 0.77 * thread);
	// Broad scattered light and a few bright knots break up the long banks.
	float grain_light = smoothstep(0.45, 0.70, grain) * smoothstep(0.34, 0.61, curls);
	gas += mist * (0.11 + 0.34 * grain_light);
	vec3 light = gas.x * vec3(0.60, 0.15, 0.86) + gas.y * vec3(0.03, 0.65, 0.77);
	float hot = smoothstep(0.35, 0.90, max(gas.x, gas.y));
	return light + vec3(0.18, 0.18, 0.14) * hot * thread;
}

float star_light(vec2 p, float pixel_width) {
	vec2 grid = p * 17.0;
	vec2 cell = floor(grid);
	float seed = sky_hash(cell);
	vec2 offset = vec2(sky_hash(cell + 16.5), sky_hash(cell + 31.2));
	vec2 local = fract(grid) - mix(vec2(0.10), vec2(0.90), offset);
	float radius = mix(0.009, 0.039, seed * seed);
	float aa = max(pixel_width * 17.0, 0.001);
	float d = length(local);
	float core = (1.0 - smoothstep(0.0, radius + aa, d)) * min(1.0, radius / aa);
	float phase = TAU * sky_hash(cell + 47.3);
	float pulse = 0.5 + 0.5 * sin(TAU * sky_time / star_period + phase);
	return core * smoothstep(0.35, 0.92, seed) * (0.12 + 0.88 * pulse * pulse);
}

vec3 title_sky(vec2 uv) {
	vec2 p = uv * vec2(1.0, sky_aspect);
	float pixel_width = fwidth(p.x);
	// Feather the clearing around the orbit and each line of lettering.
	float clearing = smoothstep(0.28, 0.41, length(p - vec2(0.5, 0.695)));
	float text_gap = min(length((p - vec2(0.5, 0.24)) * vec2(1.0, 3.0)) - 0.18,
			length((p - vec2(0.5, 1.12)) * vec2(1.0, 2.5)) - 0.24);
	text_gap = min(text_gap, length((p - vec2(0.5, 1.45)) * vec2(1.0, 3.0)) - 0.16);
	text_gap = min(text_gap, length((p - vec2(0.5, 1.67)) * vec2(1.0, 1.5)) - 0.14);
	clearing *= smoothstep(0.0, 0.07, text_gap);
	float cloud_fade = smoothstep(0.5, 0.5 + nebula_reveal, sky_time);
	float breath = 0.5 - 0.5 * cos(TAU * (sky_time - 0.5 - nebula_reveal) / nebula_period);
	vec3 sky = vec3(0.0);
	if (clearing * nebula_brightness * cloud_fade > 0.0) {
		sky = nebula_light(uv) * nebula_brightness * cloud_fade * (1.0 - nebula_depth * breath);
	}
	float star_fade = smoothstep(star_delay, star_delay + star_reveal, sky_time);
	if (clearing * star_fade * star_brightness > 0.0) {
		sky += vec3(0.74, 0.83, 1.0) * star_light(p, pixel_width) * star_brightness * star_fade;
	}
	return sky * clearing;
}
