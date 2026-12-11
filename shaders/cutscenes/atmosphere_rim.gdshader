// Additive atmosphere shell: fresnel rim, brighter on the sun-lit side,
// with a thin warm terminator band. Put on a sphere slightly larger than the planet.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec3 rim_color : source_color = vec3(0.35, 0.6, 1.0);
uniform vec3 terminator_color : source_color = vec3(1.0, 0.55, 0.3);
uniform float rim_power = 3.0;
uniform float strength = 1.5;
uniform vec3 sun_dir = vec3(0.0, 0.3, -1.0);   // world direction TO the sun
uniform float night_floor = 0.08;

varying vec3 wnormal;

void vertex() {
	wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float f = 1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float rim = pow(f, rim_power);
	float lit = dot(normalize(wnormal), normalize(sun_dir));
	float day = smoothstep(-0.25, 0.35, lit);
	float term = exp(-pow(lit * 5.0, 2.0)) * 0.6;
	vec3 col = rim_color * (night_floor + day) + terminator_color * term;
	ALBEDO = col * rim * strength;
}
