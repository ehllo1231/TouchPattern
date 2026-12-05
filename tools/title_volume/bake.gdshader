shader_type canvas_item;
render_mode unshaded;

// Rebuild with tools/title_volume/bake.gd. Each horizontal atlas cell covers
// the same portrait view, but integrates a different interval along the ray.
float hash3(vec3 i) {
	vec3 p = fract(i * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float lattice(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 w = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	vec4 a = vec4(hash3(i), hash3(i + vec3(0, 1, 0)), hash3(i + vec3(0, 0, 1)), hash3(i + vec3(0, 1, 1)));
	i.x += 1.0;
	vec4 b = vec4(hash3(i), hash3(i + vec3(0, 1, 0)), hash3(i + vec3(0, 0, 1)), hash3(i + vec3(0, 1, 1)));
	vec4 edge = mix(a, b, w.x);
	vec2 face = mix(edge.xz, edge.yw, w.y);
	return mix(face.x, face.y, w.z) * 2.0 - 1.0;
}

// Both sums use the same lattice evaluations. The ridge weight couples fine
// branches to the coarse filament they grow from.
vec2 turbulence(vec3 p) {
	const mat3 rotation = mat3(vec3(0.0, 0.8, 0.6), vec3(-0.8, 0.36, -0.48), vec3(-0.6, -0.48, 0.64));
	float amplitude = 0.53;
	float mass = 0.0;
	float ridges = 0.0;
	float parent = 1.0;
	for (int i = 0; i < 7; i++) {
		float n = lattice(p);
		mass += amplitude * n;
		float crest = pow(1.0 - abs(n), 4.0);
		ridges += amplitude * crest * parent;
		parent = mix(0.25, 1.0, crest);
		amplitude *= 0.51;
		p = rotation * p * 2.13 + vec3(4.9, 9.2, 2.4);
	}
	return vec2(mass, ridges);
}

// Integrate the narrow skin and the denser material behind it separately.
// The four distances are measured across the two cloud banks on each side.
float exposed_front(vec4 distance_to_skin, vec4 reach, float thickness) {
	return dot(reach, exp(-abs(distance_to_skin) / thickness));
}

void fragment() {
	float slice = floor(UV.x * 3.0);
	vec2 p = vec2(fract(UV.x * 3.0), UV.y * 16.0 / 9.0);
	vec4 wall = vec4(p.y + 0.73 * p.x - 0.425, 0.96 + 0.98 * p.x - p.y,
			0.99 - p.y - 0.76 * p.x, 1.83 - p.y - 0.82 * p.x);
	wall += vec4(0.020 * sin(11.5 * p.x + 0.4) + 0.032 * smoothstep(0.22, 0.43, p.x), 0.066 * sin(9.0 * p.x),
			0.047 * sin(9.4 * p.x), 0.044 * sin(12.3 * p.x + 0.6));
	vec4 along = (p.x - vec4(0.22, 0.035, 0.95, 0.92)) / vec4(0.35, 0.21, 0.21, 0.215);
	vec4 reach = exp(-1.2 * along * along) * vec4(1.0, 0.66, 0.94, 0.75);
	float slope = mix(-0.74, 0.94, (1.0 - smoothstep(0.3, 0.62, p.x)) * smoothstep(0.72, 0.94, p.y));
	// Project small features along the bank. The only domain displacement is
	// this low-frequency offset, less than one percent of the image width.
	vec2 q = p + 0.009 * vec2(lattice(vec3(p * 4.0, 5.6)), lattice(vec3(p * 4.0, 14.5)));
	vec2 tangent = vec2(q.x + slope * q.y, q.y - slope * q.x) * inversesqrt(1.0 + slope * slope);
	vec2 cloud = turbulence(vec3(q * 5.8, 11.2));
	vec2 folds = turbulence(vec3(tangent * vec2(9.2, 18.0), 7.8));
	vec2 fray = turbulence(vec3(tangent * vec2(33.0, 67.0), 18.6));
	vec2 crust = turbulence(vec3(q * 16.2, 0.75));
	vec4 front = wall + 0.098 * cloud.x + 0.061 * crust.x + 0.037 * folds.x + 0.013 * fray.x;

	// Folds split and rejoin along the surface. Their illuminated portions
	// need not coincide with the highest integrated gas column.
	float cleft = smoothstep(-0.36, 0.42, folds.x + 0.37 * crust.x);
	vec4 fork = front + 0.003 + cleft * (0.012 + 0.064 * folds.y) + 0.011 * fray.x;
	vec4 ledge = front - 0.013 + 0.066 * crust.x - 0.035 * folds.x;
	float exposure = smoothstep(-0.34, 0.44, cloud.x + 0.85 * folds.x + 0.34 * fray.x);
	float knots = exp(2.5 * crust.x + 1.35 * fray.x) * (0.55 + 1.6 * folds.y);
	// Embedded knots light adjacent gas over a short distance. The diffuse
	// scatter follows the local column; clear sightlines stay transparent.
	vec2 violet = p - vec2(0.185, 0.23);
	vec2 cyan = p - vec2(0.92, 0.29);
	vec2 southern = p - vec2(0.89, 1.13);
	float radiation = 0.82 + 1.55 / (1.0 + 98.0 * dot(violet, violet))
			+ 1.50 / (1.0 + 160.0 * dot(cyan, cyan)) + 0.78 / (1.0 + 110.0 * dot(southern, southern));
	float ridge = smoothstep(0.18, 0.72, fray.y);
	float bank = exposed_front(front, reach, 0.062);
	// A corrugated skin also folds back toward the observer. Project its two
	// branches around the silhouette; a broken strand can cross the main rim.
	vec2 cross_fold = turbulence(vec3(q * vec2(21.0, 18.0), 51.3));
	float crest = folds.x + 0.47 * cross_fold.x + 0.20 * fray.x;
	float grazing = exp(-abs(crest - 0.10) * 15.0);
	float inner_slope = exposed_front(front + 0.013, reach, 0.027);
	float lace = inner_slope * grazing * (0.24 + 1.8 * cross_fold.y) * (0.4 + 1.5 * ridge);
	float granules = lattice(vec3(p * 570.0, 19.7 + slice));
	vec3 column = vec3(0.0);

	if (slice < 0.5) {
		// A cold foreground sheet cuts the bright rear wall into islands.
		// Branches extend from a broad, relatively coherent absorption lane.
		vec2 dust = turbulence(vec3(tangent * vec2(7.0, 18.0), 27.4));
		vec2 splinters = turbulence(vec3(tangent * vec2(21.0, 55.0), 34.8));
		vec4 dust_face = wall - 0.015 + 0.13 * cloud.x - 0.065 * dust.x + 0.027 * splinters.x;
		float lane = exposed_front(dust_face, reach, 0.023) * smoothstep(-0.09, 0.26, dust.x + 0.4 * splinters.x);
		float branch_field = dust.x + 0.55 * splinters.x + 0.62 * cross_fold.x;
		float branch = bank * smoothstep(0.08, 0.32, branch_field);
		// Compact globules and their ragged sides cast shorter shadows across
		// the long dust lane. Their exposure varies independently of the rim.
		float globules = bank * smoothstep(0.30, 0.55, cross_fold.x + 0.7 * crust.x);
		column.z = lane * 1.5 + branch * 0.90 + 0.85 * globules;
		float lit_tip = exposed_front(dust_face - 0.015 * dust.x, reach, 0.0018);
		float lit_branch = bank * exp(-abs(branch_field - 0.14) * 26.0);
		float cap = (0.27 + 1.65 * ridge) * knots * (0.16 + exposure);
		column.x = (1.10 * lit_tip + 0.64 * lit_branch) * cap;
		column.y = 0.12 * bank * exp(2.7 * dust.x);
	} else if (slice < 1.5) {
		// A folded shock sheet brightens at a grazing angle. Integrate its
		// thickness in depth instead of blurring the projected boundary.
		const int steps = 14;
		for (int i = 0; i < steps; i++) {
			float z = (float(i) + 0.5) / float(steps) - 0.5;
			vec4 curvature = z * z * vec4(0.051, -0.070, 0.046, -0.058);
			vec4 skin = front + curvature;
			float rim = exposed_front(skin, reach, 0.00185);
			float split = exposed_front(fork - curvature * 0.65, reach, 0.00155);
			float chips = exposed_front(ledge + curvature * 0.7, reach, 0.0026);
			float seams = rim * (0.70 + 1.15 * ridge) + split * (0.12 + folds.y) + chips * ridge;
			column.x += seams * (0.37 + 2.45 * exposure) * knots / float(steps);
		}
		// The open cavity and the molecular bank lie on opposite sides of
		// the front. Warm skin borders a broader, cooler mass on the outside.
		vec4 wall_depth = mix(vec4(0.091), vec4(0.020), smoothstep(vec4(-0.014), vec4(0.010), front));
		float wall_density = dot(reach, exp(-abs(front) / wall_depth));
		// A second, offset sample measures the local relief. Only the side
		// facing the source catches light. Faint material has no bright rim.
		float lit_side = turbulence(vec3(q * 16.2 + vec2(-0.13, -0.26), 0.75)).x;
		float relief = max(0.0, crust.x - lit_side);
		column.y = wall_density * exp(1.85 * cloud.x + 1.1 * folds.x) * (0.85 + 2.3 * relief + 0.65 * ridge);
		column.x += wall_density * (0.032 + 1.03 * relief) * (0.36 + fray.y) * exp(1.9 * crust.x);
		column.x += 0.84 * lace * exposure * exp(1.55 * cross_fold.x);
		column.z = 0.29 * bank * smoothstep(-0.08, 0.36, crust.x);
	} else {
		// A displaced, more tenuous bank shows through holes in the near side.
		vec2 rear = turbulence(vec3(tangent * vec2(10.4, 13.7), 47.0));
		vec4 sheet = wall - 0.049 + 0.18 * cloud.x + 0.12 * rear.x + 0.038 * folds.x;
		float envelope = exposed_front(sheet, reach, 0.087);
		float fibers = exposed_front(sheet + 0.018 * fray.x, reach, 0.0038);
		column.x = (0.8 * fibers + 0.17 * envelope * ridge * ridge) * exp(2.0 * rear.x) * (0.2 + exposure);
		vec4 outer = front + 0.054 + 0.12 * cross_fold.x;
		float veil = exposed_front(outer, reach, 0.121);
		column.y = envelope * exp(2.4 * rear.x + 1.4 * folds.x) * (0.62 + rear.y)
				+ 0.57 * veil * exp(2.1 * cloud.x + 1.6 * cross_fold.x);
	}
	float silt = hash3(vec3(floor(FRAGCOORD.xy), 81.0 + slice));
	column.xy *= radiation * vec2(0.91 + 0.26 * granules + 0.40 * silt * silt, 0.90 + 0.26 * granules + 0.25 * silt);
	// Square-root encoding preserves shadow detail in an 8-bit material map.
	COLOR = vec4(sqrt(clamp(column / vec3(8.0, 5.0, 2.8), vec3(0), vec3(1))), 1.0);
}
