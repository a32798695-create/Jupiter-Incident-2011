// ============================================================================
//  Shared body of the ship architecture shaders (Interior domain).
//  Mesh conventions (tools/asset_builder/lib/mesh_builder.gd):
//    COLOR.rgb = linear paint tint, COLOR.a = edge-wear potential (bevels = 1)
//    UV        = metres (tiling)        UV2 = (baked AO, dirt amount)
//  Albedo alpha = chip/wear noise (opaque) or cut-out mask (CUTOUT).
// ============================================================================

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float uv_scale = 1.0;
uniform float normal_strength : hint_range(0.0, 3.0) = 1.0;
uniform float roughness_mul : hint_range(0.0, 2.0) = 1.0;
uniform float roughness_add : hint_range(-1.0, 1.0) = 0.0;
uniform float metallic_mul : hint_range(0.0, 1.0) = 1.0;
uniform float metallic_add : hint_range(0.0, 1.0) = 0.0;
uniform vec3 wear_color : source_color = vec3(0.62, 0.62, 0.64);
uniform float wear_amount : hint_range(0.0, 1.0) = 0.5;
uniform float ao_strength : hint_range(0.0, 1.0) = 1.0;
uniform float ao_albedo : hint_range(0.0, 1.0) = 0.35;
uniform float ao_light_affect : hint_range(0.0, 1.0) = 0.45;
uniform vec3 dirt_color : source_color = vec3(0.13, 0.11, 0.09);
uniform float dirt_strength : hint_range(0.0, 1.0) = 0.5;
uniform float specular_amount : hint_range(0.0, 1.0) = 0.5;
#ifdef CUTOUT
uniform float alpha_cut : hint_range(0.0, 1.0) = 0.5;
#endif

void fragment() {
	vec2 uv = UV * uv_scale;
	vec4 alb = texture(albedo_tex, uv);
	vec3 orm = texture(orm_tex, uv).rgb;
	vec3 base = alb.rgb * COLOR.rgb;
	float rough = clamp(orm.g * roughness_mul + roughness_add, 0.04, 1.0);
	float metal = clamp(orm.b * metallic_mul + metallic_add, 0.0, 1.0);
#ifndef CUTOUT
	// Edge wear: bevels (vertex alpha) + chip noise expose bare metal.
	float wear = smoothstep(0.56, 0.64, alb.a * 0.62 + COLOR.a * wear_amount * 0.55);
	base = mix(base, wear_color, wear);
	metal = mix(metal, 1.0, wear);
	rough = mix(rough, 0.3, wear);
#endif
	float ao = mix(1.0, UV2.x, ao_strength);
	float dirt = clamp(UV2.y * dirt_strength * (0.55 + 0.9 * (1.0 - orm.r)), 0.0, 1.0);
	base = mix(base, dirt_color, dirt * 0.85);
	rough = mix(rough, 0.9, dirt * 0.7);
	metal *= 1.0 - dirt * 0.6;
	base *= mix(1.0, ao, ao_albedo);
	ALBEDO = base;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = specular_amount;
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	AO = ao * mix(1.0, orm.r, 0.7);
	AO_LIGHT_AFFECT = ao_light_affect;
#ifdef CUTOUT
	ALPHA = alb.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
#endif
}
