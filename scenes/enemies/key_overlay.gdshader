shader_type spatial;
// ============================================================================
//  Key enemy overlay (OWNER: AI). Assigned as material_overlay ONLY while a key
//  winds up / gets hit / dies, so idle keys cost nothing extra. Per-instance
//  uniforms -> one shared material for all keys.
//    glow  : red rim + body glint (wind-up / lunge)
//    flash : white hit flash
// ============================================================================
render_mode blend_add, unshaded, depth_draw_never, cull_back, fog_disabled;

instance uniform float glow : hint_range(0.0, 1.0) = 0.0;
instance uniform float flash : hint_range(0.0, 1.0) = 0.0;

uniform vec3 glow_color : source_color = vec3(1.0, 0.07, 0.02);

void fragment() {
	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = fres * fres;
	// slow pulsing glint travelling along the key
	float glint = 0.5 + 0.5 * sin(TIME * 14.0 + VERTEX.y * 9.0);
	vec3 red = glow_color * glow * (0.25 + 0.35 * glint + 2.6 * rim);
	vec3 white = vec3(1.0, 0.97, 0.9) * flash * (0.55 + 0.6 * rim);
	ALBEDO = red + white;
}
