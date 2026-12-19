shader_type canvas_item;
render_mode unshaded;

void fragment() {
	vec2 p = (UV - 0.5) / max(fwidth(UV), vec2(0.00001));
	p /= min(1.0 / (540.0 * fwidth(UV.x)), 1.0 / (960.0 * fwidth(UV.y)));
	vec2 d = p + vec2(0., 230.);
	float halo = exp(-dot(d,d) / 9200.);
	vec3 tint = mix(vec3(.56,.36,1.), vec3(.12,.88,.90), smoothstep(-55.,55.,p.x));
	vec3 shade = vec3(.023,.030,.069) + tint * halo * .17;
	float edge = smoothstep(225.,530.,length(p * vec2(0.9,1.)));
	COLOR = vec4(shade, (.975 - .34 * edge) * COLOR.a);
}
