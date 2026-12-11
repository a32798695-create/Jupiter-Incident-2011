// Additive rocket plume on an open cylinder whose top is the nozzle exit.
// `height` must equal the mesh height (object space) so t = 0 at the nozzle,
// 1 at the tail. Throttle/flicker via the instance uniform `intensity`.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 core_color : source_color = vec3(1.0, 0.95, 0.82);
uniform vec3 mid_color : source_color = vec3(1.0, 0.56, 0.16);
uniform vec3 tail_color : source_color = vec3(0.85, 0.22, 0.05);
uniform float height = 1.0;
uniform float scroll_speed = 2.6;
uniform float diamonds = 0.0;      // shock-diamond banding (sea level)
uniform float falloff = 1.6;
uniform float brightness = 2.2;
instance uniform float intensity = 1.0;

varying float t;

void vertex() {
	t = clamp(0.5 - VERTEX.y / height, 0.0, 1.0);
}

void fragment() {
	float facing = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float edge = smoothstep(0.0, 0.85, facing);
	vec2 uv = vec2(UV.x * 3.0, t * 1.4 - TIME * scroll_speed);
	float n = texture(noise_tex, uv).r;
	float n2 = texture(noise_tex, uv * vec2(2.0, 1.7) + vec2(0.31, -TIME * scroll_speed * 0.6)).r;
	float turb = n * 0.6 + n2 * 0.4;
	float along = pow(1.0 - t, falloff);
	float nozzle = smoothstep(0.0, 0.04, t);
	float band = 1.0 + diamonds * 0.45 * sin(t * 42.0) * (1.0 - t);
	float shape = along * edge * nozzle * (0.45 + 1.1 * turb) * band;
	vec3 col = mix(tail_color, mid_color, smoothstep(0.05, 0.55, along));
	col = mix(col, core_color, smoothstep(0.55, 1.0, along * edge));
	ALBEDO = col * shape * intensity * brightness;
}
