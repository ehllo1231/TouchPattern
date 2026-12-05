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

// Centre lines of four finite walls in the plane of the sky. Warping is
// bounded; displacement along the line of sight supplies the large folds.
vec4 walls(vec2 p) {
	float x = p.x;
	return vec4(p.y - 0.419 + 0.75 * x - 0.055 * exp(-pow(abs(x - 0.060) / 0.054, 2.0)) + 0.044 * exp(-pow(abs(x - 0.168) / 0.074, 2.0)),
			0.98 + 0.86 * x + 0.041 * sin(x * 14.0) - p.y,
			1.035 - 0.82 * x + 0.020 * sin(x * 15.0) - p.y,
			1.90 - 0.89 * x + 0.037 * sin(x * 21.0) - p.y);
}

vec4 reach_at(float x) {
	vec4 t = (x - vec4(0.22, 0.035, 0.925, 0.86)) / vec4(0.285, 0.132, 0.143, 0.146);
	return vec4(1.0, 0.46, 1.0, 0.77) * exp(-t * t);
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
		float slope = mix(-0.78, 0.90, (1.0 - smoothstep(0.25, 0.5, sky.x)) * smoothstep(0.75, 0.94, sky.y));
		vec2 tangent = normalize(vec2(1.0, slope));
		vec2 normal = vec2(-tangent.y, tangent.x);
		vec2 surface = vec2(dot(sky + warp, tangent), dot(sky + warp, normal));
		// Large-scale wall corrugation remains coherent along a grazing ray.
		// Independent 3D clouds below supply the absorbing body.
		vec2 cliff = fractals(vec3((sky + warp) * 8.6, 15.4));
		vec2 fissure = fractals(vec3(surface * vec2(15.0, 34.0), 24.7));
		// Dust on the near face has a much shorter transverse correlation
		// length than its depth. It resolves down to grains in irradiated pockets.
		vec2 granules = fractals(vec3(surface * vec2(145.0, 212.0), 17.4));
		float grains = noise3(vec3(sky * 695.0, 8.7));
		vec4 silhouette = raw + 0.097 * cliff.x + 0.019 * fissure.x;
		vec4 remote = vec4(sky.y + 0.72 * sky.x - 0.77, sky.y + 0.83 * sky.x - 1.34,
				sky.y + 0.65 * sky.x - 1.56, sky.y - 0.69 * sky.x - 1.30);
		vec4 distance_x = (sky.x - vec4(0.94, 0.96, 0.88, 0.07)) / vec4(0.10, 0.11, 0.15, 0.17);
		vec4 pockets = exp(-distance_x * distance_x) * vec4(0.60, 0.39, 0.22, 0.15);
		float molecular_head = min(core_distance(sky, vec2(0.124, 0.328), vec2(0.052, 0.069)),
				core_distance(sky, vec2(0.247, 0.232), vec2(0.064, 0.034)));
		molecular_head = min(molecular_head, core_distance(sky, vec2(0.846, 0.349), vec2(0.063, 0.042)));
		molecular_head = min(molecular_head, core_distance(sky, vec2(0.804, 1.205), vec2(0.072, 0.051)));
		float radiation = 0.14 + 3.25 * lamp(sky - vec2(0.188, 0.236), 0.041)
				+ 1.55 * lamp(sky - vec2(0.32, 0.165), 0.037) + 3.45 * lamp(sky - vec2(0.902, 0.286), 0.039)
				+ 1.70 * lamp(sky - vec2(0.844, 1.14), 0.047) + 0.90 * lamp(sky - vec2(0.087, 1.062), 0.041);
		// Embedded ionizing sources illuminate tiny patches of the wall; their
		// inverse-square falloff is independent of the density and the sky stars.
		float knot_light = 6.6 * lamp(sky - VIOLET_CORE, 0.015)
				+ 4.1 * lamp(sky - VIOLET_COMPANION, 0.012) + 5.8 * lamp(sky - CYAN_CORE, 0.014)
				+ 2.9 * lamp(sky - CYAN_COMPANION, 0.015);
		vec3 to_light = normalize(vec3(sky.x < 0.5 ? 0.46 : -0.53, -0.60, -0.52));
		for (int i = 0; i < 32; i++) {
			float z = -0.21 + (float(depth_slice * 32 + i) + 0.5) * step_size;
			vec3 pos = vec3(sky + warp, z);
			vec2 bulk = fractals(pos * 6.2 + vec3(11.8, 4.1, 9.9));
			vec2 folds = fractals(vec3(surface * vec2(11.0, 17.0), z * 5.3) + vec3(30.8, 9.2, 24.5));
			vec2 shreds = fractals(vec3(surface * vec2(22.0, 65.0), z * 4.9) + vec3(6.8, 51.2, 7.3));
			// A line of sight grazes the bright skin, then crosses its dense
			// interior. The second sheet folds back at a different depth.
			float bend = 0.071 * bulk.x + 0.038 * folds.x + 0.012 * shreds.x;
			vec4 face = silhouette + bend + (z - 0.024) * (z - 0.024) * vec4(1.85, -1.28, 1.62, -1.60);
			vec4 thickness = mix(vec4(0.060), vec4(0.017), smoothstep(vec4(-0.012), vec4(0.012), face));
			float wall = dot(reach, exp(-abs(face) / thickness));
			float parcel = exp(2.8 * bulk.x + 1.4 * folds.x);
			float density = wall * parcel;
			float skirt = dot(reach, exp(-abs(face + 0.057 + 0.13 * bulk.x) * 12.5)) * exp(2.4 * bulk.x);
			float rear = smoothstep(-0.02, 0.16, z);
			float cold = noise3(pos * 12.9 + vec3(0.2, 9.7, 22.7)) + 0.43 * folds.x;
			float dust = dot(reach, exp(-abs(silhouette + 0.11 * bulk.x - 0.062 * cold + 0.28 * z) * 23.0))
					* smoothstep(-0.09, 0.35, cold + 0.25 * shreds.x) * (1.0 - rear);
			// Close, cool debris is patchy even in front of an illuminated rim.
			float debris = fractals(vec3(surface * vec2(24.0, 32.0), z * 6.0) + vec3(31.0, 1.9, 2.1)).x;
			float dark_lane = exp(-abs(z + 0.105) * 14.0) * wall * smoothstep(0.11, 0.46, cold + 0.70 * debris);
			float head_z = (z + 0.105) / 0.078;
			float head = molecular_head + head_z * head_z + 1.15 * bulk.x + 0.78 * debris + 0.28 * shreds.x;
			float opaque_gas = 1.0 - smoothstep(0.68, 1.19, head);
			float extinction = 33.0 * opaque_gas + 2.6 * density + 30.0 * dust + 18.0 * dark_lane + 0.38 * skirt;
			float optical = extinction * step_size;
			float transmission = exp(-optical);
			float shadow = exp(-0.80 * shadow_density(pos + to_light * 0.027, reach)
					- 0.57 * shadow_density(pos + to_light * 0.085, reach));
			vec4 skin = silhouette + 0.040 * folds.x + 0.011 * shreds.x + 0.83 * (z + 0.07) * (z + 0.07);
			float seam = dot(reach, exp(-abs(skin) * 510.0));
			float remote_gas = dot(pockets, exp(-abs(remote + 0.13 * bulk.x + 0.050 * folds.x + z * z) * 34.0)) * rear;
			float mantle = dot(reach, exp(-abs(silhouette + 0.045 + 0.16 * bulk.x) * 14.5));
			float porous = exp(3.2 * bulk.x + 1.65 * folds.x);
			vec2 threads = fractals(vec3(surface * vec2(42.0, 108.0), z * 3.8) + vec3(7.0, 22.0, 31.0));
			float micro = threads.y;
			float peel = dot(reach, exp(-abs(skin + 0.010 + 0.037 * fissure.x + 0.010 * threads.x) * 670.0));
			float breakup = smoothstep(-0.23, 0.37, folds.x + 0.80 * debris + 0.45 * threads.x);
			vec4 split = face + 0.018 + 0.059 * folds.x + 0.013 * shreds.x - 0.50 * z * z;
			float ribbon = dot(reach, exp(-abs(split) * 590.0));
			float nests = smoothstep(-0.30, 0.42, bulk.x + 0.7 * folds.x);
			float fibers = smoothstep(0.13, 0.74, shreds.y);
			float filament = (seam * (0.36 + 1.7 * fibers) + ribbon * (0.18 + 1.35 * folds.y)) * exp(2.6 * folds.x);
			float ion = 26.0 * (radiation + 0.62 * knot_light) * filament * (0.10 + 2.3 * nests) * (0.24 + 1.5 * breakup) * shadow;
			ion += 7.2 * (radiation + 0.6 * knot_light) * (seam + 1.04 * peel * micro) * (0.22 + 3.4 * micro) * (0.18 + 1.94 * breakup) * exp(2.4 * cliff.x + 2.0 * fissure.x);
			// Radiation escapes from the thin ionized shell around the cold head.
			float exposed_cap = exp(-abs(head - 1.18) * 8.5) * wall * shadow;
			ion += (radiation + knot_light) * 11.5 * exposed_cap * (0.30 + 1.5 * micro);
			ion += 2.0 * remote_gas * porous * (0.3 + 1.8 * fibers);
			// Dense irradiated pockets carry fine grains; the diffuse skirt stays smooth.
			float surface_z = z + 0.115 + 0.043 * cliff.x;
			float crust = exp(-surface_z * surface_z / 0.0011) * mantle;
			float grains_scatter = crust * exp(3.1 * granules.x + 0.78 * grains)*
					(0.2 + granules.y) * smoothstep(-0.30, 0.25, cliff.x + 0.8 * folds.x);
			float grains_light = wall * nests * exp(3.2 * threads.x + 0.72 * grains) * micro;
			ion += (radiation + 0.4 * knot_light) * 2.5 * grains_light * shadow + (radiation + knot_light) * 2.8 * grains_scatter;
			float scatter = (0.65 + 0.70 * radiation + 0.42 * knot_light) * (1.55 * density + 0.72 * skirt + 1.30 * mantle * porous + 1.9 * remote_gas * porous) * (0.12 + 0.88 * shadow);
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
