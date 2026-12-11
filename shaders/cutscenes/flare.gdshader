// Additive camera-facing glow: soft core + halo + anamorphic streak.
// Per-instance `intensity`/`tint` so many lamps share one material.
shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float streak = 0.35;
uniform float halo = 0.35;
instance uniform float intensity = 1.0;
instance uniform vec3 tint : source_color = vec3(1.0, 0.9, 0.75);

void vertex() {
	mat4 mat_world = mat4(
			normalize(INV_VIEW_MATRIX[0]) * length(MODEL_MATRIX[0].xyz),
			normalize(INV_VIEW_MATRIX[1]) * length(MODEL_MATRIX[1].xyz),
			normalize(INV_VIEW_MATRIX[2]) * length(MODEL_MATRIX[2].xyz),
			MODEL_MATRIX[3]);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat_world;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 c = (UV - 0.5) * 2.0;
	float r = length(c);
	float core = exp(-r * r * 22.0) * 2.2;
	float h = exp(-r * 3.2) * halo;
	float s = exp(-abs(c.y) * 46.0) * exp(-abs(c.x) * 1.8) * streak;
	float edge = smoothstep(1.0, 0.8, max(abs(c.x), abs(c.y)));
	ALBEDO = tint * (core + h + s) * intensity * edge;
}
