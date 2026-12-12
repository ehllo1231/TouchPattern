shader_type canvas_item;
render_mode unshaded;

uniform vec2 view_size = vec2(540.0, 960.0);
uniform bool default_cover = false;
uniform vec4 grade_frame = vec4(0.0);

void fragment() {
	vec2 tex_size = 1.0 / TEXTURE_PIXEL_SIZE;
	float scale_to_fill = max(view_size.x / tex_size.x, view_size.y / tex_size.y);
	vec2 visible = view_size / (tex_size * scale_to_fill);
	vec2 uv = (UV - 0.5) * visible + 0.5;
	// Nine reads from prefiltered levels keep the camera defocus proportional
	// to the frame, even for user artwork with a different pixel density.
	float radius = min(view_size.x, view_size.y) * 0.008 / scale_to_fill;
	float level = max(log2(max(radius, 1.0)), 0.0);
	vec2 d = TEXTURE_PIXEL_SIZE * max(radius, 1.0);
	vec4 art = textureLod(TEXTURE, uv, level) * 0.24;
	art += (textureLod(TEXTURE, uv + vec2(d.x, 0.0), level)
	      + textureLod(TEXTURE, uv - vec2(d.x, 0.0), level)
	      + textureLod(TEXTURE, uv + vec2(0.0, d.y), level)
	      + textureLod(TEXTURE, uv - vec2(0.0, d.y), level)) * 0.12;
	art += (textureLod(TEXTURE, uv + d, level) + textureLod(TEXTURE, uv - d, level)
	      + textureLod(TEXTURE, uv + vec2(d.x, -d.y), level)
	      + textureLod(TEXTURE, uv + vec2(-d.x, d.y), level)) * 0.07;

	vec3 night = vec3(0.034, 0.038, 0.084);
	vec3 photo = mix(night, art.rgb, art.a);
	float edge = smoothstep(0.22, 0.74, length((UV - vec2(0.50, 0.39)) * vec2(1.0, 0.71)));
	float floor_shade = smoothstep(0.38, 0.95, UV.y);
	vec3 local_average = textureLod(TEXTURE, uv, level + 3.6).rgb;
	float broad_light = dot(local_average, vec3(0.21, 0.72, 0.07));
	float bright_cover = smoothstep(0.24, 0.66, broad_light);
	float light = smoothstep(0.35, 0.82, max(photo.r, max(photo.g, photo.b)));
	vec3 exposed = mix(photo * vec3(1.03, 1.0, 1.08), vec3(1.0, 0.96, 0.93), 0.62 * light);
	vec3 stage = mix(exposed, night, 0.10 + 0.16 * edge) + vec3(0.010, 0.008, 0.020);
	stage = mix(stage, night, 0.72 * floor_shade + 0.40 * bright_cover * (1.0 - floor_shade));
	if (default_cover) {
		// Only the orbit and tiles from the default sleeve are used as a
		// watermark. Its separate wordmark would repeat the result masthead.
		vec2 emblem_pos = (UV - vec2(0.71, 0.25)) * view_size / min(view_size.x, view_size.y);
		vec2 emblem_uv = vec2(0.5, 239.0 / 960.0) + emblem_pos * vec2(0.56, 0.315);
		float crop = 1.0 - smoothstep(0.329, 0.341, emblem_uv.y);
		float mark = max(textureLod(TEXTURE, emblem_uv, 1.8).r - 0.098, 0.0) * crop;
		float aura = exp(-dot(emblem_pos, emblem_pos) * 3.8);
		stage = night * (1.05 + 0.19 * (1.0 - edge))
			+ vec3(0.021, 0.027, 0.058) * aura + vec3(0.16, 0.19, 0.29) * mark;
	} else if (grade_frame.z > 0.0) {
		// Reduce only luminous cover detail near the lettering. Dark sleeves
		// retain their native contrast and the surrounding art stays full width.
		vec2 p = (UV * view_size - grade_frame.xy) / grade_frame.zw - vec2(0.5, 0.42);
		float light_field = smoothstep(0.12, 0.30, broad_light) * exp(-5.0 * dot(p, p));
		float intensity = max(photo.r, max(photo.g, photo.b));
		float detail = smoothstep(0.20, 0.57, intensity);
		stage = mix(stage, mix(local_average, night, 0.57), light_field * detail * 0.86);
	}
	COLOR = vec4(stage, 1.0);
}
