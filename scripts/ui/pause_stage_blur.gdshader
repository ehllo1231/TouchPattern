shader_type canvas_item;
render_mode unshaded;

uniform sampler2D game_screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float stage_width_uv = 1.0;
uniform float blur_fraction : hint_range(0.001, 0.015) = 0.004;
uniform float highlight_compression : hint_range(0.0, 2.0) = 0.85;

void fragment() {
	float radius = max(1.0, stage_width_uv * blur_fraction / SCREEN_PIXEL_SIZE.x);
	vec3 stage = textureLod(game_screen, SCREEN_UV, log2(radius)).rgb;
	float luma = dot(stage, vec3(0.26, 0.62, 0.12));
	COLOR = vec4(stage / (1.0 + highlight_compression * luma), 1.0);
}
