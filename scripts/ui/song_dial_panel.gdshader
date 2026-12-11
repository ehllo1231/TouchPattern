shader_type canvas_item;
render_mode unshaded;

uniform vec2 bar_size;
uniform float margin = 8.0;
uniform vec4 accent_color : source_color;
uniform sampler2D backdrop : hint_screen_texture, repeat_disable, filter_linear_mipmap;

void fragment() {
	vec2 p = (UV - 0.5) * (bar_size + 2.0 * margin);
	vec2 half_size = bar_size * 0.5 - vec2(3.0, 0.0);
	float radius = 11.0;
	vec2 q = abs(p) - half_size + radius;
	float edge = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
	float pixel = max(fwidth(edge), 0.001);
	float inside = 1.0 - smoothstep(-0.5 * pixel, 0.5 * pixel, edge);
	float rim = smoothstep(-1.5 * pixel, -0.5 * pixel, edge);
	float top = clamp(0.5 - p.y / bar_size.y, 0.0, 1.0);
	vec3 image = textureLod(backdrop, SCREEN_UV, 1.7).rgb;
	vec3 glass = mix(image, vec3(0.055, 0.068, 0.095), 0.48);
	glass = mix(glass, accent_color.rgb, 0.08 + 0.055 * top);
	vec3 glint = mix(accent_color.rgb, vec3(1.0), 0.50);
	glass = mix(glass, glint, rim * (0.18 + 0.15 * top));
	COLOR = vec4(glass, COLOR.a * inside);
}
