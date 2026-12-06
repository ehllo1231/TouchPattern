shader_type canvas_item;
render_mode unshaded, blend_disabled;
#include "res://scripts/ui/title_radiance.gdshaderinc"

uniform sampler2D source : repeat_disable, filter_linear;
uniform vec2 direction;
uniform float sigma;
uniform int stage;

void fragment() {
	vec3 light = vec3(0.0);
	if (stage == 0) {
		float through = 1.0;
		for (int i = 0; i < 3; i++) {
			vec4 column = decode_column(texture(source, vec2((UV.x + float(i)) / 3.0, UV.y)));
			light += through * emitted_light(column, spectral_side(UV));
			through *= exp(-column.z);
		}
		float peak = peak_flux(light);
		light *= max(peak - 0.58, 0.0) / max(peak, 0.00001) * smoothstep(0.58, 1.48, peak);
	} else {
		int radius = int(ceil(3.0 * sigma));
		float sum = 0.0;
		for (int i = -radius; i <= radius; i++) {
			float offset = float(i);
			float weight = exp(-0.5 * offset * offset / (sigma * sigma));
			light += weight * texture(source, UV + offset * direction).rgb;
			sum += weight;
		}
		light /= sum;
		if (stage == 2) { light = sqrt(sqrt(clamp(light / 12.0, vec3(0.0), vec3(1.0)))); }
	}
	COLOR = vec4(light, 1.0);
}
