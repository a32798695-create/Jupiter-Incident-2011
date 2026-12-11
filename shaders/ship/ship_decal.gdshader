shader_type spatial;
// Signs / labels / stencils / hazard trims from the signs atlas (alpha scissor).
// UV = atlas coords (trims repeat in U), UV2.x = baked AO.
// emission_energy > 0 makes lightbox signs glow; `power` driven per room.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D atlas_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float roughness : hint_range(0.0, 1.0) = 0.55;
uniform float emission_energy = 0.0;
uniform float power : hint_range(0.0, 1.0) = 1.0;
uniform float ao_strength : hint_range(0.0, 1.0) = 0.8;

void fragment() {
	vec4 a = texture(atlas_tex, UV);
	float ao = mix(1.0, UV2.x, ao_strength);
	ALBEDO = a.rgb * COLOR.rgb * mix(1.0, ao, 0.4);
	ALPHA = a.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = roughness;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
	EMISSION = a.rgb * COLOR.rgb * emission_energy * power;
}
