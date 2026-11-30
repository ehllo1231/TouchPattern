shader_type canvas_item;
render_mode unshaded;
#include "snow_appearance.gdshaderinc"

uniform float brightness;

void fragment() {
	vec4 flake = snow_color(length(UV - 0.5) * 5.5, brightness);
	COLOR = vec4(mix(vec3(0.060, 0.059, 0.087), flake.rgb, flake.a), 1.0);
}
