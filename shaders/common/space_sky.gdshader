shader_type sky;
// ============================================================================
//  Shared deep-space sky (OWNER: Lead Architect).
//  Crisp resolution-independent procedural stars + a smooth nebula / milky-way
//  panorama texture + an optional sun disc driven by the first DirectionalLight3D.
//  No TIME usage on purpose: the radiance map stays static (cheap on mobile).
//  Rotate the whole sky with Environment.sky_rotation (e.g. for orbiting).
//  Default material: res://resources/sky/space_sky_material.tres
// ============================================================================

uniform sampler2D nebula_panorama : source_color, hint_default_black, filter_linear, repeat_enable;
uniform float nebula_intensity : hint_range(0.0, 4.0) = 0.45;
uniform vec3 nebula_tint : source_color = vec3(1.0);
uniform vec3 background_color : source_color = vec3(0.0015, 0.002, 0.006);
uniform float star_intensity : hint_range(0.0, 10.0) = 2.2;
uniform float star_density : hint_range(0.0, 1.0) = 0.55;
// Bigger = smaller, sharper stars. Raise it for high resolutions.
uniform float star_sharpness : hint_range(0.25, 4.0) = 1.0;
uniform bool show_sun = true;
uniform float sun_disc_scale : hint_range(0.0, 20.0) = 1.0;
uniform float sun_glow_intensity : hint_range(0.0, 4.0) = 0.5;
uniform float exposure : hint_range(0.0, 8.0) = 1.0;

vec3 hash33(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.xxy + p.yxx) * p.zyx);
}

vec3 star_layer(vec3 dir, float scale, float density, float radius) {
	vec3 p = dir * scale;
	vec3 cell = floor(p);
	vec3 local = fract(p);
	vec3 h = hash33(cell);
	vec3 h2 = hash33(cell + vec3(17.31, 5.17, 91.7));
	vec3 star_pos = 0.25 + 0.5 * h;
	vec3 dv = local - star_pos;
	float d2 = dot(dv, dv);
	float present = step(1.0 - density, h2.x);
	float brightness = pow(h2.y, 4.0) * present;
	float r = radius * (0.55 + 0.9 * h2.z);
	float core = exp(-d2 / (r * r));
	vec3 warm = vec3(1.0, 0.78, 0.55);
	vec3 cold = vec3(0.62, 0.76, 1.0);
	vec3 col = mix(cold, warm, h.x);
	col = mix(col, vec3(1.0), 0.45);
	return col * core * brightness;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 col = background_color;
	col += textureLod(nebula_panorama, SKY_COORDS, 0.0).rgb * nebula_tint * nebula_intensity;
	if (!AT_CUBEMAP_PASS) {
		float sharp = 1.0 / star_sharpness;
		vec3 stars = star_layer(dir, 520.0, star_density, 0.11 * sharp) * 0.9;
		stars += star_layer(dir, 260.0, star_density * 0.55, 0.10 * sharp) * 1.6;
		stars += star_layer(dir, 110.0, star_density * 0.22, 0.075 * sharp) * 3.2;
		col += stars * star_intensity;
	}
	if (show_sun && LIGHT0_ENABLED) {
		float cosang = clamp(dot(dir, LIGHT0_DIRECTION), -1.0, 1.0);
		float ang = acos(cosang);
		float size = max(LIGHT0_SIZE * 0.5, 0.004) * sun_disc_scale;
		float disc = 1.0 - smoothstep(size * 0.85, size, ang);
		float c = max(cosang, 0.0);
		float glow = pow(c, 380.0) * sun_glow_intensity + pow(c, 30.0) * sun_glow_intensity * 0.04;
		col += LIGHT0_COLOR * LIGHT0_ENERGY * (disc * 24.0 + glow);
	}
	COLOR = col * exposure;
}
