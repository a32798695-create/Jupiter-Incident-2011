shader_type spatial;
// Blaster energy parts. mode 0: energy coils / cell core / charge display (glow, flowing bands);
// mode 1: barrel heat sinks (metal that glows red-orange with heat).
// Per-instance `glow` / `heat` let several blasters share one material (pickup + viewmodel).
render_mode blend_mix, cull_back, diffuse_burley, specular_schlick_ggx;

uniform int mode = 0;
uniform vec3 base_color : source_color = vec3(0.06, 0.12, 0.14);
uniform vec3 glow_color : source_color = vec3(0.3, 0.85, 1.0);
uniform float glow_energy = 7.0;
uniform float idle_glow = 0.04;
uniform vec3 heat_color : source_color = vec3(1.0, 0.32, 0.06);
uniform float heat_energy = 5.0;
uniform float metal_roughness = 0.32;

instance uniform float glow = 0.0;
instance uniform float heat = 0.0;

void fragment() {
	if (mode == 0) {
		ALBEDO = base_color;
		METALLIC = 0.0;
		ROUGHNESS = 0.18;
		SPECULAR = 0.6;
		// bands flowing along the part (UV in metres) + a slow breathing pulse
		float flow = 0.72 + 0.28 * sin(TIME * 10.0 - (UV.x + UV.y) * 260.0);
		float breathe = 0.92 + 0.08 * sin(TIME * 2.3);
		float g = max(glow, idle_glow);
		EMISSION = glow_color * COLOR.rgb * glow_energy * g * flow * breathe;
	} else {
		ALBEDO = base_color * COLOR.rgb;
		METALLIC = 0.9;
		ROUGHNESS = metal_roughness;
		float h = clamp(heat, 0.0, 1.0);
		h = h * h;
		// hotter = whiter core
		vec3 c = mix(heat_color, vec3(1.0, 0.78, 0.45), h * 0.6);
		EMISSION = c * heat_energy * h;
	}
}
