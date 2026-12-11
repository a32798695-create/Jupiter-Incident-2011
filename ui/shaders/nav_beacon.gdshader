shader_type spatial;
// Navigation target beacon. mode 0: vertical light pillar on a QuadMesh
// (Y-fixed billboard, stripes rising); mode 1: pulsing floor ring on a
// PlaneMesh. Unshaded + additive, no shadows.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform int mode = 0;
uniform vec4 color : source_color = vec4(0.22, 0.84, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 8.0) = 1.7;
uniform float appear : hint_range(0.0, 1.0) = 1.0;

void vertex() {
	if (mode == 0) {
		MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
				vec4(normalize(cross(vec3(0.0, 1.0, 0.0), INV_VIEW_MATRIX[2].xyz)), 0.0),
				vec4(0.0, 1.0, 0.0, 0.0),
				vec4(normalize(cross(INV_VIEW_MATRIX[0].xyz, vec3(0.0, 1.0, 0.0))), 0.0),
				MODEL_MATRIX[3]);
	}
}

void fragment() {
	float a;
	if (mode == 0) {
		float across = 1.0 - abs(UV.x * 2.0 - 1.0);
		float h = 1.0 - UV.y;
		float core = pow(across, 3.0);
		float halo = pow(across, 1.3) * 0.3;
		float stripes = 0.7 + 0.3 * sin((h * 9.0 - TIME * 2.6) * 6.2831853);
		float fade = (1.0 - smoothstep(0.2, 1.0, h)) * smoothstep(0.0, 0.04, h);
		a = (core * stripes + halo) * fade;
	} else {
		vec2 p = UV * 2.0 - 1.0;
		float r = length(p);
		float t = fract(TIME * 0.55);
		float ring = exp(-pow((r - 0.5) / 0.045, 2.0));
		float wave = exp(-pow((r - t) / 0.06, 2.0)) * (1.0 - t);
		float disc = (1.0 - smoothstep(0.0, 0.5, r)) * 0.14;
		a = (ring * 0.9 + wave * 0.8 + disc) * step(r, 1.0);
	}
	ALBEDO = color.rgb * intensity;
	ALPHA = clamp(a * appear, 0.0, 1.0);
}
