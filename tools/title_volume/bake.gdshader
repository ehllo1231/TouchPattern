shader_type canvas_item;
render_mode unshaded, blend_disabled;
#include "res://scripts/ui/title_radiance.gdshaderinc"

uniform sampler3D lattice_texture : repeat_enable, filter_linear;
uniform vec2 tile_origin;
uniform vec2 tile_extent;
uniform int depth_slice;

// A periodic, seeded 64³ lattice. One hardware trilinear read evaluates
// eight corner values. Octaves rotate in 3D to suppress grid-aligned ridges.
float noise3(vec3 p) {
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return textureLod(lattice_texture, (floor(p) + f + 0.5) / 64.0, 0.0).r * 2.0 - 1.0;
}

vec2 fractals(vec3 p) {
	const mat3 turn = mat3(vec3(0.0, 0.8, 0.6), vec3(-0.8, 0.36, -0.48), vec3(-0.6, -0.48, 0.64));
	float mass = 0.0;
	float ridge = 0.0;
	float weight = 0.52;
	float parent = 1.0;
	for (int i = 0; i < 6; i++) {
		float n = noise3(p);
		float crest = pow(1.0 - abs(n), 5.0);
		mass += weight * n;
		ridge += weight * parent * crest;
		parent = 0.22 + 0.78 * crest;
		p = turn * p * 2.12 + vec3(6.7, 19.3, 8.5);
		weight *= 0.52;
	}
	return vec2(mass, ridge);
}

// The lower-left wall has the opposite pitch. Blend field values where
// the walls overlap so that neither bank is sheared or stretched.
vec2 bank_fractals(vec2 primary, vec2 lower, float blend, vec2 scale, float z, vec3 shift) {
	if (blend >= 1.0) { return fractals(vec3(lower * scale, z) + shift); }
	vec2 field = fractals(vec3(primary * scale, z) + shift);
	if (blend > 0.0) { field = mix(field, fractals(vec3(lower * scale, z) + shift), blend); }
	return field;
}

// Centre lines of four finite walls in the plane of the sky. Warping is
// bounded; displacement along the line of sight supplies the large folds.
vec4 walls(vec2 p) {
	float x = p.x;
	return vec4(p.y - 0.419 + 0.75 * x - 0.055 * exp(-pow(abs(x - 0.060) / 0.054, 2.0)) + 0.044 * exp(-pow(abs(x - 0.168) / 0.074, 2.0)),
			0.966 + 0.82 * x + 0.029 * sin(x * 17.0) - p.y,
			1.035 - 0.82 * x + 0.020 * sin(x * 15.0) - p.y,
			1.90 - 0.89 * x + 0.037 * sin(x * 21.0) - p.y);
}

vec4 reach_at(float x) {
	vec4 t = (x - vec4(0.22, 0.077, 0.925, 0.86)) / vec4(0.307, 0.181, 0.166, 0.185);
	return vec4(1.0, 0.50, 1.0, 0.77) * exp(-t * t);
}

// Projected cross-section of a molecular condensation; z is evaluated at
// every ray step. Nearby condensations merge into an irregular dark head.
float core_distance(vec2 p, vec2 center, vec2 size) {
	vec2 q = (p - center) / size;
	return dot(q, q);
}

float lamp(vec2 delta, float radius) {
	return 1.0 / (1.0 + dot(delta, delta) / (radius * radius));
}

// A lower-frequency density evaluation along the incident light ray gives
// each sample a directional optical depth separate from the viewing ray.
float shadow_density(vec3 p, vec4 reach) {
	float corr = noise3(p * 9.0 + 7.8) + 0.46 * noise3(p * 18.5 - 12.0);
	vec4 face = walls(p.xy) + 0.050 * corr + 1.25 * p.z * p.z;
	return dot(reach, exp(-abs(face + 0.026) * 23.0)) * (0.28 + 1.42 * smoothstep(-0.2, 0.52, corr));
}

void fragment() {
	vec2 sky = (tile_origin + UV * tile_extent) * vec2(1.0, 16.0 / 9.0);
	vec4 raw = walls(sky);
	vec4 reach = reach_at(sky.x);
	const float step_size = 0.42 / 96.0;
	float through = 1.0;
	vec2 radiance = vec2(0.0);
	// This bound includes the maximum sheet displacement and its faint skirt.
	if (dot(reach, exp(-abs(raw) * 10.0)) > 0.002) {
		vec2 warp = 0.007 * vec2(noise3(vec3(sky * 3.9, 1.2)), noise3(vec3(sky * 3.9, 9.3)));
		vec2 bank = sky + warp;
		vec2 tangent = normalize(vec2(1.0, -0.78));
		vec2 lower_tangent = normalize(vec2(1.0, 0.82));
		vec2 surface = vec2(dot(bank, tangent), dot(bank, vec2(-tangent.y, tangent.x)));
		vec2 lower = vec2(dot(bank, lower_tangent), dot(bank, vec2(-lower_tangent.y, lower_tangent.x)));
		float left_bank = (1.0 - smoothstep(0.29, 0.51, sky.x)) * smoothstep(0.72, 0.92, sky.y);
		// Large-scale wall corrugation remains coherent along a grazing ray.
		// Independent 3D clouds below supply the absorbing body.
		vec2 cliff = fractals(vec3((sky + warp) * 8.6, 15.4));
		vec2 fissure = bank_fractals(surface, lower, left_bank, vec2(15.0, 34.0), 24.7, vec3(0.0));
		// Dust on the near face has a much shorter transverse correlation
		// length than its depth. It resolves down to grains in irradiated pockets.
		vec2 granules = bank_fractals(surface, lower, left_bank, vec2(145.0, 212.0), 17.4, vec3(0.0));
		float grains = noise3(vec3(sky * 695.0, 8.7));
		// A corrugated near face casts elongated, broken silhouettes over the
		// more diffuse gas behind it. Keep structure coherent through its depth.
		vec2 ripples = bank_fractals(surface, lower, left_bank, vec2(57.0, 119.0), 5.7, vec3(0.0));
		float pores = fissure.x + 0.72 * ripples.x + 0.29 * granules.x;
		vec4 silhouette = raw + 0.097 * cliff.x + 0.019 * fissure.x;
		vec4 remote = vec4(sky.y + 0.72 * sky.x - 0.77, sky.y + 0.83 * sky.x - 1.34,
				sky.y + 0.65 * sky.x - 1.56, sky.y - 0.69 * sky.x - 1.30);
		vec4 distance_x = (sky.x - vec4(0.94, 0.96, 0.88, 0.07)) / vec4(0.10, 0.11, 0.15, 0.17);
		vec4 pockets = exp(-distance_x * distance_x) * vec4(0.60, 0.39, 0.22, 0.15);
		float molecular_head = min(core_distance(sky, vec2(0.124, 0.328), vec2(0.052, 0.069)),
				core_distance(sky, vec2(0.247, 0.232), vec2(0.064, 0.034)));
		molecular_head = min(molecular_head, core_distance(sky, vec2(0.846, 0.349), vec2(0.063, 0.042)));
		molecular_head = min(molecular_head, core_distance(sky, vec2(0.804, 1.205), vec2(0.072, 0.051)));
		// Sloping columns of cool foreground gas break up the projected hot
		// faces. The irregular 3D density below determines their outlines.
		vec2 finger = sky - vec2(0.174, 0.276);
		finger.x -= 0.63 * finger.y;
		molecular_head = min(molecular_head, core_distance(finger, vec2(0.0), vec2(0.013, 0.043)));
		finger = sky - vec2(0.890, 0.327);
		finger.x += 0.44 * finger.y;
		molecular_head = min(molecular_head, core_distance(finger, vec2(0.0), vec2(0.011, 0.032)));
		vec2 pillar = sky - vec2(0.102, 1.077);
		pillar = vec2(dot(pillar, lower_tangent), dot(pillar, vec2(-lower_tangent.y, lower_tangent.x)));
		molecular_head = min(molecular_head, core_distance(pillar, vec2(0.0), vec2(0.070, 0.035)));
		float radiation = 0.14 + 3.25 * lamp(sky - vec2(0.188, 0.236), 0.041)
				+ 1.55 * lamp(sky - vec2(0.32, 0.165), 0.037) + 3.45 * lamp(sky - vec2(0.902, 0.286), 0.039)
				+ 1.70 * lamp(sky - vec2(0.844, 1.14), 0.047) + 2.1 * lamp(sky - vec2(0.125, 1.075), 0.046);
		// Embedded ionizing sources illuminate tiny patches of the wall; their
		// inverse-square falloff is independent of the density and the sky stars.
		float knot_light = 6.6 * lamp(sky - VIOLET_CORE, 0.015)
				+ 4.1 * lamp(sky - VIOLET_COMPANION, 0.012) + 5.8 * lamp(sky - CYAN_CORE, 0.014)
				+ 4.6 * lamp(sky - CYAN_COMPANION, 0.020)
				+ 2.5 * lamp(sky - vec2(0.138, 1.064), 0.024)
				+ 2.6 * lamp(sky - vec2(0.224, 1.175), 0.019)
				+ 2.2 * lamp(sky - vec2(0.296, 0.154), 0.027);
		float outer_pockets = 0.8 + 3.8 * lamp(sky - vec2(0.886, 0.167), 0.034)
					+ 3.4 * lamp(sky - vec2(0.893, 0.577), 0.049);
		vec3 to_light = normalize(vec3(sky.x < 0.5 ? 0.46 : -0.53, -0.60, -0.52));
		for (int i = 0; i < 32; i++) {
			float z = -0.21 + (float(depth_slice * 32 + i) + 0.5) * step_size;
			vec3 pos = vec3(sky + warp, z);
			vec2 bulk = fractals(pos * 6.2 + vec3(11.8, 4.1, 9.9));
			vec2 folds = bank_fractals(surface, lower, left_bank, vec2(11.0, 17.0), z * 5.3, vec3(30.8, 9.2, 24.5));
			vec2 shreds = bank_fractals(surface, lower, left_bank, vec2(22.0, 65.0), z * 4.9, vec3(6.8, 51.2, 7.3));
			float rear = smoothstep(-0.06, 0.15, z);
			float bend = 0.071 * bulk.x + 0.038 * folds.x + 0.012 * shreds.x * (1.0 - rear);
			vec4 face = silhouette + bend + (z - 0.024) * (z - 0.024) * vec4(1.85, -1.28, 1.62, -1.60);
			vec4 thickness = mix(vec4(0.064), vec4(0.021), smoothstep(vec4(-0.016), vec4(0.016), face));
			float wall = dot(reach, exp(-abs(face) / thickness));
			float parcel = exp(2.8 * bulk.x + 1.4 * folds.x);
			float density = wall * parcel;
			float skirt = dot(reach, exp(-abs(face + 0.057 + 0.13 * bulk.x) * 12.5)) * exp(2.4 * bulk.x);
			float cold = noise3(pos * 12.9 + vec3(0.2, 9.7, 22.7)) + 0.43 * folds.x;
			float dust = dot(reach, exp(-abs(silhouette + 0.11 * bulk.x - 0.062 * cold + 0.28 * z) * 23.0))
					* smoothstep(-0.09, 0.35, cold + 0.25 * shreds.x) * (1.0 - rear);
			// Close, cool debris is patchy even in front of an illuminated rim.
			float debris = bank_fractals(surface, lower, left_bank, vec2(24.0, 32.0), z * 6.0, vec3(31.0, 1.9, 2.1)).x;
			float dark_lane = exp(-abs(z + 0.105) * 14.0) * wall * smoothstep(0.11, 0.46, cold + 0.70 * debris);
			float head_z = (z + 0.105) / 0.078;
			float head = molecular_head + head_z * head_z + 1.15 * bulk.x + 0.78 * debris + 0.28 * shreds.x;
			float opaque_gas = 1.0 - smoothstep(0.68, 1.19, head);
			float screen_dust = smoothstep(-0.02, 0.36, pores + 0.43 * debris)
					* exp(-abs(z + 0.133 + 0.027 * folds.x) * 28.0)
					* dot(reach, exp(-abs(silhouette + 0.042 * fissure.x + 0.025) * 15.0));
			float extinction = 30.0 * screen_dust + 38.0 * opaque_gas + 2.6 * density + 32.0 * dust + 24.0 * dark_lane + 0.38 * skirt;
			float optical = extinction * step_size;
			float transmission = exp(-optical);
			float shadow = exp(-0.80 * shadow_density(pos + to_light * 0.027, reach)
					- 0.57 * shadow_density(pos + to_light * 0.085, reach));
			float remote_gas = dot(pockets, exp(-abs(remote + 0.13 * bulk.x + 0.050 * folds.x + z * z) * 28.0)) * rear;
			float mantle = dot(reach, exp(-abs(silhouette + 0.045 + 0.16 * bulk.x) * 14.5));
			float porous = exp(3.2 * bulk.x + 1.65 * folds.x);
			vec2 threads = bank_fractals(surface, lower, left_bank, vec2(42.0, 108.0), z * 3.8, vec3(7.0, 22.0, 31.0));
			float micro = threads.y;
			float nests = smoothstep(-0.30, 0.42, bulk.x + 0.7 * folds.x);
			// The emitting volume is thickest inside a knot. Sampling along
			// the bank joins adjacent lobes while leaving breaks across it.
			vec3 bank_pos = vec3(surface * vec2(15.0, 36.0), z * 6.8);
			float lumps = noise3(bank_pos + vec3(13.2, 9.5, 23.6));
			if (left_bank > 0.0) {
				lumps = mix(lumps, noise3(vec3(lower * vec2(15.0, 36.0), z * 6.8) + vec3(13.2, 9.5, 23.6)), left_bank);
			}
			float clumps = 0.65 * lumps + 0.65 * folds.x + 0.44 * shreds.x;
			float structure = smoothstep(-0.26, 0.53, clumps);
			float breadth = mix(0.012, 0.051, structure);
			vec4 interior = face + 0.010 + 0.040 * lumps + 0.021 * shreds.x;
			float body = dot(reach, exp(-interior * interior / (2.0 * breadth * breadth)));
			float irradiance = radiation + 0.85 * knot_light;
			float hot_mass = body * exp(3.15 * clumps) * (0.23 + 1.10 * nests);
			float strand = pow(max(0.0, 1.0 - abs(shreds.x + 0.48 * threads.x) * 2.9), 3.0);
			float front_detail = (1.0 - rear) * smoothstep(-0.21, 0.44, lumps + debris);
			float ion = irradiance * 1.25 * hot_mass * (0.31 + 0.69 * shadow)
					* (0.84 + front_detail * (1.8 * micro + 0.75 * strand));
			// Small filaments grow out of illuminated gas and disappear in
			// the intervening voids. Only fragments of the cold caps light up.
			float ribs = dot(reach, exp(-abs(interior + 0.017 * threads.x) * 147.0));
			ion += irradiance * 4.0 * ribs * strand * structure * front_detail;
			// A front of finite penetration depth lights the exposed faces.
			// Small cavities erode its footprint, so bright gas resolves as
			// clusters and short strands rather than tracing an entire contour.
			float exposure = smoothstep(-0.30, 0.34, fissure.x + 0.64 * ripples.x - 0.38 * lumps);
			float width = 0.0046 + 0.019 * exposure * (0.25 + 0.75 * structure);
			vec4 front = silhouette + 0.032 * folds.x + 0.014 * shreds.x
					+ 0.011 * ripples.x + 0.004 * granules.x + 0.70 * (z + 0.08) * (z + 0.08);
			float lit_face = dot(reach, exp(-0.5 * front * front / (width * width)));
			float veins = 0.13 + 1.22 * ripples.y + 0.79 * granules.y + 0.37 * micro;
			float granulated_mass = exp(2.2 * fissure.x + 2.5 * ripples.x + 1.05 * granules.x);
			ion += irradiance * 13.5 * lit_face * (0.12 + exposure * granulated_mass)
					* veins * (0.22 + 1.45 * nests) * (0.32 + 0.68 * shadow);

			float exposed_cap = exp(-abs(head - 1.24) * 5.1) * wall * shadow;
			ion += irradiance * 4.5 * exposed_cap * structure * (0.4 + 1.5 * micro);
			ion += 1.6 * remote_gas * porous * outer_pockets;
			// A pair of distant folds catches light beyond the main cyan wall.
			// They resolve at a coarser scale through the intervening dust.
			vec2 back_face = remote.xy + 0.103 * cliff.x + 0.041 * fissure.x + 0.021 * folds.x
					+ 0.65 * (z - 0.06) * (z - 0.06);
			float back_width = 0.006 + 0.012 * smoothstep(-0.32, 0.42, folds.x);
			float back_gas = dot(pockets.xy, exp(-0.5 * back_face * back_face / (back_width * back_width)));
			ion += 8.5 * back_gas * rear * max(outer_pockets - 0.8, 0.0)
					* exp(2.1 * fissure.x + 1.6 * folds.x) * (0.36 + shreds.y);
			// Dense irradiated pockets carry fine grains; the diffuse skirt stays smooth.
			float surface_z = z + 0.115 + 0.043 * cliff.x;
			float crust = exp(-surface_z * surface_z / 0.0011) * mantle;
			float grains_scatter = crust * exp(3.1 * granules.x + 0.78 * grains)*
					(0.2 + granules.y) * smoothstep(-0.30, 0.25, cliff.x + 0.8 * folds.x);
			float grains_light = wall * front_detail * nests * exp(3.2 * threads.x + 0.72 * grains) * micro;
			ion += (radiation + 0.4 * knot_light) * 2.5 * grains_light * shadow + (radiation + knot_light) * 2.8 * grains_scatter;
			float scatter = (0.54 + 0.70 * radiation + 0.42 * knot_light) * (1.55 * density + 0.60 * skirt + 1.22 * mantle * porous + 1.9 * remote_gas * porous) * (0.12 + 0.88 * shadow);
			scatter += (0.8 + 0.7 * radiation) * 5.2 * grains_scatter;
			// Exact homogeneous-segment solution for emission and absorption.
			float path = optical > 0.001 ? (1.0 - transmission) / extinction : step_size * (1.0 - 0.5 * optical);
			radiance += through * path * vec2(ion, scatter);
			through *= transmission;
			if (through < 0.001) { break; }
		}
	}
	// RGB stores linear integrated line/continuum radiance and optical depth
	// with a transfer curve, not display colors. Keep precision in deep shadows.
	vec3 material = vec3(radiance, -log(max(through, 0.00001))) / vec3(24.0, 6.0, 9.0);
	COLOR = vec4(sqrt(sqrt(clamp(material, vec3(0.0), vec3(1.0)))), 1.0);
}
