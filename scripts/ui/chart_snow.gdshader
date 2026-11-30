shader_type canvas_item;
render_mode unshaded;

#include "snow_appearance.gdshaderinc"

uniform vec2 wind;
uniform vec2 radii;
uniform vec2 brightness;
uniform float max_age;
uniform int seed_value;
uniform float rate;
uniform float duration;
uniform int last_slot;
uniform float slot_age;
varying float flake_brightness;
varying float attenuation;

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
	float margin = max(5.0, radii.y * 1.4);
	float along_edge = random_unit(key + 3u);
	float side_flux = abs(wind.x) * 960.0;
	float total_flux = side_flux + abs(wind.y) * 540.0;
	vec2 origin = vec2(mix(12.0, 528.0, along_edge), wind.y < 0.0 ? 960.0 + margin : -margin);
	if (total_flux == 0.0) {
		origin.y = random_unit(key + 6u) * 960.0;
	} else if (random_unit(key + 6u) * total_flux < side_flux) {
		origin = vec2(wind.x < 0.0 ? 540.0 + margin : -margin, along_edge * 960.0);
	}
	float x = origin.x + (wind.x + mix(-3.0, 4.0, random_unit(key + 4u))) * age
		+ mix(6.0, 17.0, random_unit(key + 5u)) * sin(age * 0.85 + phase);
	float y = origin.y + age * wind.y * (mix(124.0, 160.0, depth) / 142.0);
	flake_brightness = mix(brightness.x, brightness.y, depth);
	attenuation = mix(0.35, 1.0, smoothstep(65.0, 185.0, abs(x - 270.0)));
	attenuation *= 1.0 - smoothstep(max_age - 1.0, max_age, age);
	if (slot < 0 || age < 0.0 || age >= max_age || float(slot) + jitter >= duration * rate) {
		VERTEX = vec2(-16.0);
	} else {
		VERTEX = vec2(x, y) + VERTEX * mix(radii.x, radii.y, depth) * 2.8;
	}
}

void fragment() {
	COLOR = snow_color(length(UV - 0.5) * 2.8, flake_brightness);
	COLOR.a *= attenuation;
}
