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

void fragment() {
	float slice = floor(UV.x * 3.0);
	vec2 p = vec2(fract(UV.x * 3.0), UV.y * 16.0 / 9.0);
	// Signed offsets and illumination lengths of the four broken shell walls.
	vec4 fronts = vec4(0.407 - 0.76 * p.x - p.y, p.y - 0.95 - 0.92 * p.x,
			p.y + 0.85 * p.x - 1.03, p.y + 0.78 * p.x - 1.81);
	fronts += vec4(0.038 * sin(p.x * 13.0 + 1.2), 0.033 * sin(p.x * 15.0), 0.046 * sin(p.x * 12.0), 0.042 * sin(p.x * 11.0 + 2.0));
	fronts.x -= 0.048 * exp(-65.0 * (p.x - 0.18) * (p.x - 0.18));
	vec4 along = (p.x - vec4(0.22, 0.035, 0.95, 0.89)) / vec4(0.27, 0.18, 0.20, 0.28);
	vec4 bank = exp(-1.10 * along * along) * vec4(1.0, 0.61, 0.87, 0.81);
	// A single low-frequency displacement is shared by all octaves and depths.
	vec2 bend = vec2(lattice(vec3(p * 3.5, 2.8)), lattice(vec3(p * 3.5, 7.1))) * 0.018;
	// Individual irradiated patches break up the rim rather than lighting the
	// full perimeter. Positions and distances use units of one portrait width.
	vec2 lamp0 = p - vec2(0.164, 0.263);
	vec2 lamp1 = p - vec2(0.345, 0.127);
	vec2 lamp2 = p - vec2(0.902, 0.286);
	vec2 lamp3 = p - vec2(0.855, 1.185);
	float irradiance = 0.61 + 1.75 / (1.0 + 840.0 * dot(lamp0, lamp0))
			+ 1.18 / (1.0 + 1100.0 * dot(lamp1, lamp1)) + 1.7 / (1.0 + 740.0 * dot(lamp2, lamp2))
			+ 1.4 / (1.0 + 680.0 * dot(lamp3, lamp3));
	float embedded_light = 3.2 * exp(-2100.0 * dot(lamp0, lamp0)) + 1.6 * exp(-1600.0 * dot(lamp1, lamp1))
			+ 4.1 * exp(-1600.0 * dot(lamp2, lamp2)) + 3.5 * exp(-1500.0 * dot(lamp3, lamp3));
	irradiance += embedded_light;
	// Detached background sheets curl away from the main cloud wall.
	vec3 satellites = vec3(p.y + 0.89 * p.x - 1.39, p.y + 0.75 * p.x - 0.39,
			p.y + 0.49 * p.x - 1.53);
	vec3 reach = (p.x - vec3(0.96, 0.37, 0.15)) / vec3(0.15, 0.24, 0.27);
	vec3 backlight = vec3(0.25, 0.14, 0.031) * exp(-reach * reach);
	vec3 column = vec3(0.0);
	// Stretch the fine ridge field along the local tangent. Large shapes
	// remain irregular while the finer branches have a preferred direction.
	float slope = mix(-0.77, 0.86, (1.0 - smoothstep(0.32, 0.55, p.x)) * smoothstep(0.74, 0.94, p.y));
	vec2 local = vec2(p.x, p.y - slope * p.x);
	const int steps = 24;
	for (int i = 0; i < steps; i++) {
		float z = (slice + (float(i) + 0.5) / float(steps)) / 3.0 - 0.5;
		vec3 pos = vec3(p + bend, z * 0.20);
		vec2 broad = turbulence(pos * 7.0 + vec3(2.7, 1.8, 6.2));
		vec2 fine = turbulence(vec3(local * vec2(20.0, 43.0), z * 3.6) + vec3(32.0, 4.9, 13.8));
		vec2 corrugation = turbulence(vec3((p + bend) * 8.8, 3.7 + z * 0.35));
		float grain = lattice(vec3(p * 460.0, z * 4.0 + 18.0));
		// A sightline tangent to the corrugated skin accumulates more emission.
		vec4 face = fronts + 0.115 * corrugation.x + 0.052 * broad.x + 0.017 * fine.x
				+ z * z * vec4(0.29, -0.19, 0.26, -0.24) + z * vec4(0.025, 0.07, -0.06, 0.04);
		vec4 veil = exp(-abs(face) * mix(vec4(36.0), vec4(19.0), smoothstep(vec4(-0.015), vec4(0.012), face)));
		// Tenuous outer material persists beyond the ionization front.
		vec4 outskirts = exp(-abs(face - 0.045 * broad.x) * 12.0);
		float gas = dot(bank, 0.78 * veil + 0.26 * outskirts) * exp(2.6 * broad.x + 1.4 * fine.x);
		// A thin partially ionized interface is more coherent in depth than
		// the diffuse gas. Small folds become separately resolved strands.
		vec2 crust = turbulence(vec3((p + bend) * 20.2, 2.75 + z * 0.25));
		vec4 interface_d = fronts + 0.13 * corrugation.x + 0.032 * crust.x
				+ z * z * vec4(0.09, -0.07, 0.05, -0.08);
		vec4 rim = exp(-abs(interface_d) * 450.0);
		vec4 strands = exp(-abs(interface_d + 0.020 + 0.07 * crust.x) * 335.0);
		vec4 surface = exp(-abs(face) * 172.0);
		vec4 fibers = exp(-abs(face - (0.023 + 0.043 * fine.x)) * 215.0);
		vec4 broken_sheet = exp(-abs(face + 0.079 + 0.10 * broad.x) * 105.0);
		float skin = dot(bank, surface + fibers * (0.18 + fine.y) + 0.42 * broken_sheet * broad.y);
		float skeleton = dot(bank, rim + strands * crust.y) * smoothstep(-0.50, 0.19, broad.x + crust.x);
		float emission = skin * (0.16 + 1.7 * broad.y + fine.y) * exp(2.1 * broad.x + 1.4 * fine.x) * (0.83 + 0.82 * fine.y + 0.14 * grain);
		emission = irradiance * (emission * 0.63 + 2.65 * skeleton);
		float dust = dot(bank, veil * smoothstep(vec4(-0.002), vec4(0.034), face))
				* smoothstep(-0.10, 0.32, broad.x - 0.45 * fine.x);
		// Cool dust is concentrated toward the observer. Its own irregular
		// silhouette absorbs the rear emission at a different depth.
		float dust_screen = dot(bank, veil * (1.0 - smoothstep(vec4(-0.012), vec4(0.026), interface_d)));
		dust += dust_screen * (0.5 - z) * smoothstep(-0.07, 0.23, crust.x + 0.48 * fine.x);
		vec3 distant_face = satellites + 0.21 * broad.x + 0.040 * fine.x + 0.13 * z * z;
		float rear = smoothstep(-0.24, 0.19, z);
		float detached = dot(backlight, exp(-abs(distant_face) * 29.0)) * rear;
		emission += detached * (0.32 + 2.2 * fine.y) * exp(2.8 * broad.x);
		gas += detached * (1.2 + 1.9 * crust.y);
		gas *= 0.90 + 0.38 * embedded_light;
		gas += 0.20 * dot(bank, exp(-abs(face) * 7.5)) * exp(2.8 * broad.x);
		column += vec3(emission, gas * (1.0 + 0.14 * grain), dust) / float(steps);
	}
	// Fine suspended material is visible within exposed gas. Keep the grain
	// locked to the slice, even when the viewport is rescaled or time advances.
	float motes = pow(hash3(vec3(floor(FRAGCOORD.xy), 81.0 + slice)), 10.0);
	column.x *= 0.93 + 0.62 * motes;
	column.y *= 0.92 + 0.32 * motes;
	// Square-root encoding preserves shadow detail in an 8-bit material map.
	COLOR = vec4(sqrt(clamp(column / vec3(4.0, 4.0, 1.4), vec3(0), vec3(1))), 1.0);
}
