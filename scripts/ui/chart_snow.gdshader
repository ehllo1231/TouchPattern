shader_type canvas_item;
render_mode unshaded;

uniform int seed_value;
uniform float rate;
uniform float duration;
uniform int last_slot;
uniform float slot_age;
varying float opacity;

float random_unit(uint n) {
	n ^= n >> 16u;
	n *= 0x7feb352du;
	n ^= n >> 15u;
	n *= 0x846ca68bu;
	n ^= n >> 16u;
	return float(n >> 8u) / 16777216.0;
}

void vertex() {
	int slot = last_slot - INSTANCE_ID;
	uint key = uint(slot) * 7u + uint(seed_value);
	float jitter = 0.12 + 0.76 * random_unit(key);
	float age = slot_age + (float(INSTANCE_ID) - jitter) / rate;
	float depth = random_unit(key + 1u);
	float phase = random_unit(key + 2u) * 6.283185;
	float x = mix(12.0, 528.0, random_unit(key + 3u))
		+ mix(-3.0, 4.0, random_unit(key + 4u)) * age
		+ mix(6.0, 17.0, random_unit(key + 5u)) * sin(age * 0.85 + phase);
	float y = age * mix(124.0, 160.0, depth) - 5.0;
	opacity = mix(0.38, 0.83, depth) * mix(0.35, 1.0, smoothstep(65.0, 185.0, abs(x - 270.0)));
	if (slot < 0 || age < 0.0 || float(slot) + jitter >= duration * rate || y > 967.0) {
		VERTEX = vec2(-16.0);
	} else {
		VERTEX = vec2(x, y) + VERTEX * mix(1.2, 3.0, depth) * 2.8;
	}
}

void fragment() {
	float radius = length(UV - 0.5) * 2.8;
	float aa = max(fwidth(radius), 0.02);
	float core = 1.0 - smoothstep(0.85 - aa * 0.5, 0.85 + aa * 0.5, radius);
	float halo = 1.0 - smoothstep(0.85, 1.25, radius);
	COLOR = vec4(0.255, 0.24, 0.35, opacity * max(core, halo * 0.16));
}
