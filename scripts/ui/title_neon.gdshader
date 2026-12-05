shader_type canvas_item;
render_mode unshaded;

uniform float glow_scale = 1.0;
uniform float frame_scale = 1.0;
uniform float marker_scale = 1.0;
uniform float tile_outline_scale = 1.0;

uniform sampler2D nebula_texture : source_color, filter_linear, repeat_disable;
uniform sampler2D star_texture : source_color, filter_linear, repeat_disable;
uniform float sky_time = 0.0;
uniform float nebula_brightness = 1.0;
uniform float nebula_reveal = 6.2;
uniform float nebula_depth = 0.4;
uniform float nebula_period = 9.2;
uniform float star_brightness = 1.0;
uniform float star_delay = 4.9;
uniform float star_reveal = 3.8;
uniform float star_period = 6.4;

// Logo geometry in the original 1080 x 1920 illustration.
const vec2 art_size = vec2(1080.0, 1920.0);
const vec2 center = vec2(540.0, 750.0);
const mat2 diagonal = mat2(vec2(0.707107, 0.707107), vec2(-0.707107, 0.707107));

float rounded_box(vec2 p, float half_width, float radius) {
	vec2 q = abs(p) - (half_width - radius);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

float halo(float distance_px, float radius) {
	return exp(-max(distance_px, 0.0) / max(radius, 0.01));
}

void fragment() {
	vec3 art = COLOR.rgb;
	vec2 p = UV * art_size - center;
	float aa = max(fwidth(p.y), 1.0);
	float lod = max(log2(aa), 0.0);
	float change = abs(glow_scale - 1.0);
	float frame_change = max(change, abs(frame_scale - 1.0));
	float marker_change = max(change, abs(marker_scale - 1.0));

	// Stretch the baked stroke across its normal, keeping each tile's center fixed.
	if (tile_outline_scale != 1.0 && max(abs(p.x), abs(p.y)) < 90.0) {
		vec2 local = p - sign(p) * 43.5;
		float d = rounded_box(local, 39.0, 14.0);
		if (abs(d) < 7.0) {
			vec2 normal = normalize(max(abs(local) - 25.0, vec2(0.0))) * sign(local);
			float core = 1.4 * tile_outline_scale;
			float source_d = min(abs(d) / tile_outline_scale, 1.4) + max(abs(d) - core, 0.0);
			float shift = (sign(d) * source_d - d) * (1.0 - smoothstep(core, 7.0, abs(d)));
			art = textureLod(TEXTURE, UV + normal * shift / art_size, lod).rgb;
		}
	}

	// Adjust the light falling off the resized edges.
	if (change > 0.0 && abs(p.x) < 130.0 && abs(p.y) < 130.0) {
		for (int i = 0; i < 4; i++) {
			vec2 side = vec2(float(i % 2) * 2.0 - 1.0, float(i / 2) * 2.0 - 1.0);
			float d = abs(rounded_box(p - side * 43.5, 39.0, 14.0)) - 1.4 * tile_outline_scale;
			vec3 light = side.y < 0.0 ? vec3(0.34, 0.12, 0.45) : vec3(0.02, 0.34, 0.43);
			art += light * (halo(d, 4.0 * glow_scale) - halo(d, 4.0)) * smoothstep(0.0, aa, d);
		}
	}

	float frame_d = abs(rounded_box(diagonal * p, 142.0, 27.0));
	if (frame_change > 0.0 && frame_d < 44.0) {
		// Sample the original purple and cyan light profiles at the unobstructed tips.
		float core = 3.0 * frame_scale;
		float sample_d = 3.0 * min(frame_d / core, 1.0)
			+ min(max(frame_d - core, 0.0) / max(glow_scale, 0.01), 49.0);
		vec3 top = textureLod(TEXTURE, vec2(540.0, 560.5 - sample_d) / art_size, lod).rgb;
		vec3 bottom = textureLod(TEXTURE, vec2(540.0, 939.5 + sample_d) / art_size, lod).rgb;
		vec3 frame = mix(top, bottom, smoothstep(-65.0, 65.0, p.y));
		float tile_d = rounded_box(abs(p) - vec2(43.5), 39.0, 14.0);
		float mask = (1.0 - smoothstep(20.0, 44.0, frame_d)) * smoothstep(0.0, 14.0, tile_d);
		art = mix(art, frame, mask * smoothstep(0.0, 0.2, frame_change));
	}

	vec2 marker = vec2(p.x, abs(p.y) - 294.0);
	if (marker_change > 0.0 && length(marker) < 48.0) {
		// Recover the underlying orbit at the same radius just beside the marker.
		vec2 radial = normalize(vec2(0.15, sign(p.y)));
		vec3 orbit = textureLod(TEXTURE, (center + radial * length(p)) / art_size, lod).rgb;
		vec3 ink = textureLod(TEXTURE, (center + vec2(0, sign(p.y) * 294.0)) / art_size, 0.0).rgb;
		float d = (abs(marker.x) + abs(marker.y) - 8.0 * marker_scale) * 0.707107;
		float glow = 0.18 * halo(d, 4.0 * glow_scale);
		vec3 mark = mix(orbit + ink * glow, ink, 1.0 - smoothstep(-0.5 * aa, 0.5 * aa, d));
		float mask = 1.0 - smoothstep(32.0, 48.0, length(marker));
		art = mix(art, mark, mask * smoothstep(0.0, 0.2, marker_change));
	}
	// The sky textures have no light over the original title lettering and logo.
	float cloud_fade = smoothstep(0.5, 0.5 + nebula_reveal, sky_time);
	float breath = 0.5 - 0.5 * cos(TAU * (sky_time - 0.5 - nebula_reveal) / nebula_period);
	vec3 sky = texture(nebula_texture, UV).rgb * nebula_brightness * cloud_fade * (1.0 - nebula_depth * breath);
	float star_fade = smoothstep(star_delay, star_delay + star_reveal, sky_time);
	float phase = 3.0 * sin(dot(UV, vec2(28.0, 19.0))) + 2.0 * cos(dot(UV, vec2(-17.0, 31.0)));
	float twinkle = 0.5 + 0.5 * sin(TAU * sky_time / star_period + phase);
	sky += texture(star_texture, UV).rgb * star_brightness * star_fade * (0.09 + 0.91 * twinkle * twinkle);
	COLOR.rgb = art + (1.0 - art) * min(sky, vec3(1.0));
}
