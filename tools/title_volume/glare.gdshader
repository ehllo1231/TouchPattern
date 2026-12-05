shader_type canvas_item;
render_mode unshaded, blend_disabled;
#include "res://scripts/ui/title_radiance.gdshaderinc"

uniform sampler2D source : repeat_disable, filter_linear;
uniform int stage;
uniform vec2 texel;

void fragment() {
	vec3 bands = vec3(0.0);
	if (stage == 0) {
		float through = 1.0;
		vec3 light = vec3(0.0);
		for (int i = 0; i < 3; i++) {
			vec3 m = decode_column(texture(source, vec2((UV.x + float(i)) / 3.0, UV.y)).rgb);
			light += through * emitted_light(m, spectral_side(UV));
			through *= exp(-m.z);
		}
		float peak = peak_flux(light);
		bands = vec3(max(peak - 0.54, 0.0) * smoothstep(0.54, 1.45, peak));
	} else {
		// Separable Gaussian convolution at three angular radii. Pass one
		// holds linear HDR energy; only the final cache uses an 8-bit encoding.
		vec2 dir = stage == 1 ? vec2(texel.x, 0.0) : vec2(0.0, texel.y);
		// Sample every texel even for the wide kernel. Sparse wide taps
		// would reproduce a bright filament as parallel bands in the halo.
		vec3 sum = vec3(0.0);
		const vec3 sigma = vec3(1.8, 6.6, 16.5);
		for (int j=-50; j <= 50; j++) {
			float k = float(j);
			vec3 w = exp(vec3(-0.5 * k * k) / (sigma * sigma));
			bands += w * texture(source, UV + dir * k).rgb;
			sum += w;
		}
		bands /= sum;
		if (stage == 2) { bands = sqrt(sqrt(clamp(bands / 12.0, vec3(0.0), vec3(1.0)))); }
	}
	COLOR = vec4(bands, 1.0);
}
