shader_type spatial;
// Additive glow sprite for pooled VFX meshes (tracers, arcs). Per-instance tint/fade
// so every pooled instance can have its own colour without duplicating materials.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float energy = 3.0;
// soft fade towards both ends of the strip
uniform float end_soft = 0.08;
uniform bool length_along_u = false;

instance uniform vec4 tint : source_color = vec4(0.35, 0.9, 1.0, 1.0);
instance uniform float fade = 1.0;

void fragment() {
	vec4 t = texture(tex, UV);
	float a = length_along_u ? UV.x : UV.y;
	float ends = smoothstep(0.0, end_soft, a) * smoothstep(0.0, end_soft, 1.0 - a);
	// white-hot core where the texture is brightest
	vec3 c = mix(tint.rgb, vec3(1.0), clamp(t.r * t.a - 0.55, 0.0, 1.0));
	ALBEDO = c * t.rgb * energy * fade;
	ALPHA = clamp(t.a * tint.a * fade * ends, 0.0, 1.0);
}
