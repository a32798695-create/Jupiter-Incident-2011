// Billboard smoke puff for GPUParticles3D (ParticleProcessMaterial: CUSTOM.x =
// rotation, CUSTOM.y = life fraction, CUSTOM.z = anim offset used as a seed).
// Unshaded with fake top lighting + an optional flame glow near the ground.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 lit_color : source_color = vec3(0.86, 0.84, 0.82);
uniform vec3 shade_color : source_color = vec3(0.30, 0.31, 0.37);
uniform vec3 glow_color : source_color = vec3(1.0, 0.45, 0.12);
uniform float glow_strength = 0.0;
uniform float glow_height = 14.0;
uniform float glow_base = 0.0;
uniform float opacity = 1.0;
uniform float softness = 0.5;

varying vec3 world_pos;
varying float seed;
varying float life;

void vertex() {
	mat4 mat_world = mat4(
			normalize(INV_VIEW_MATRIX[0]),
			normalize(INV_VIEW_MATRIX[1]),
			normalize(INV_VIEW_MATRIX[2]),
			MODEL_MATRIX[3]);
	mat_world = mat_world * mat4(
			vec4(cos(INSTANCE_CUSTOM.x), -sin(INSTANCE_CUSTOM.x), 0.0, 0.0),
			vec4(sin(INSTANCE_CUSTOM.x), cos(INSTANCE_CUSTOM.x), 0.0, 0.0),
			vec4(0.0, 0.0, 1.0, 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * mat_world;
	MODELVIEW_MATRIX = MODELVIEW_MATRIX * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
	world_pos = MODEL_MATRIX[3].xyz;
	seed = INSTANCE_CUSTOM.z;
	life = INSTANCE_CUSTOM.y;
}

void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c) * 2.0;
	vec2 nuv = UV * 0.65 + vec2(seed * 3.71, seed * 1.93) + vec2(0.0, life * 0.12);
	float n = texture(noise_tex, nuv).r;
	float n2 = texture(noise_tex, nuv * 2.13 + vec2(0.37, 0.11)).r;
	float body = n * 0.62 + n2 * 0.38 + (1.0 - r) * 0.55 - 0.32;
	float puff = smoothstep(0.0, softness, body) * smoothstep(1.0, 0.35, r);
	float light = clamp(0.58 - c.y * 1.1 + (n2 - 0.5) * 0.7, 0.0, 1.0);
	vec3 col = mix(shade_color, lit_color, light);
	float g = glow_strength * clamp(1.0 - (world_pos.y - glow_base) / glow_height, 0.0, 1.0);
	col += glow_color * g * (0.55 + 0.45 * (1.0 - light));
	ALBEDO = col * COLOR.rgb;
	ALPHA = clamp(puff * COLOR.a * opacity, 0.0, 1.0);
}
