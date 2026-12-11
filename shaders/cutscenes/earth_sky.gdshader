// Dawn sky over the cosmodrome (launch cutscene). Procedural, no textures:
// Rayleigh-ish gradient, sun disc + glow, horizon band, a drifting cloud deck
// (ray-plane projected, so clouds pass BELOW the camera as `altitude` rises),
// stars that appear while climbing to space, and a dipping horizon.
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.09, 0.16, 0.38);
uniform vec3 horizon_color : source_color = vec3(0.98, 0.56, 0.33);
uniform vec3 horizon_far_color : source_color = vec3(0.47, 0.42, 0.58);
uniform vec3 ground_color : source_color = vec3(0.045, 0.05, 0.065);
uniform vec3 sun_color : source_color = vec3(1.0, 0.72, 0.45);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.66, 0.48);
uniform vec3 cloud_dark : source_color = vec3(0.21, 0.21, 0.33);
uniform float sun_disc_size = 0.018;
uniform float sun_glow = 1.0;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.46;
uniform float cloud_speed = 0.006;
// 0 = on the ground at dawn, 1 = edge of space.
uniform float altitude : hint_range(0.0, 1.0) = 0.0;
uniform float exposure = 1.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 r = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = r * p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

vec3 stars(vec3 d) {
	vec3 p = d * 260.0;
	vec3 cell = floor(p);
	float h = hash13(cell);
	float star = step(0.9965, h);
	vec3 f = fract(p) - 0.5;
	float core = exp(-dot(f, f) * 38.0);
	float tw = 0.75 + 0.25 * sin(TIME * (2.0 + h * 9.0) + h * 40.0);
	vec3 tint = mix(vec3(0.75, 0.85, 1.0), vec3(1.0, 0.85, 0.7), fract(h * 37.0));
	return tint * star * core * tw * (0.6 + 2.4 * fract(h * 91.0));
}

void sky() {
	vec3 d = EYEDIR;
	vec3 sun = normalize(LIGHT0_DIRECTION);
	float alt = clamp(altitude, 0.0, 1.0);
	// The horizon dips as we climb.
	float dip = alt * alt * 0.16;
	float h = d.y + dip;
	vec2 dxz = normalize(d.xz + vec2(1e-5));
	vec2 sxz = normalize(sun.xz + vec2(1e-5));
	float toward_sun = dot(dxz, sxz) * 0.5 + 0.5;
	float mu = dot(d, sun);

	// Sky gradient.
	float hp = clamp(h, 0.0, 1.0);
	vec3 horizon = mix(horizon_far_color, horizon_color, pow(toward_sun, 2.2));
	vec3 col = mix(horizon, zenith_color, pow(hp, 0.42));
	col += horizon_color * exp(-max(h, 0.0) * 14.0) * pow(toward_sun, 6.0) * 0.55;
	// Sun glow (Mie-ish forward lobe).
	col += sun_color * pow(max(mu, 0.0), 9.0) * 0.55 * sun_glow;
	col += sun_color * pow(max(mu, 0.0), 120.0) * 1.4 * sun_glow;

	// Below the horizon: dark land / haze (hidden by terrain on the ground).
	float below = smoothstep(0.0, -0.035, h);
	vec3 land = mix(horizon * 0.35, ground_color, smoothstep(0.0, -0.25, h));

	// Cloud deck: plane 1.0 above the start height; the camera rises past it.
	float cam_h = alt * 2.6;
	float plane = 1.0;
	float dy = d.y;
	float t = (plane - cam_h) / (abs(dy) < 1e-3 ? sign(dy + 1e-6) * 1e-3 : dy);
	float clouds = 0.0;
	vec3 ccol = vec3(0.0);
	if (t > 0.0 && t < 40.0) {
		vec2 uv = d.xz * t * 0.55 + vec2(TIME * cloud_speed, TIME * cloud_speed * 0.4);
		float n = fbm(uv * 1.2);
		float n2 = fbm(uv * 1.2 + sxz * 0.06);
		float cov = 1.0 - cloud_coverage;
		clouds = smoothstep(cov, cov + 0.28, n);
		float lit = clamp(0.55 + (n - n2) * 5.0, 0.0, 1.0);
		ccol = mix(cloud_dark, cloud_lit, lit);
		ccol += sun_color * pow(max(mu, 0.0), 6.0) * 0.6 * lit;
		// Fade toward the horizon of the plane.
		clouds *= exp(-t * 0.08) * smoothstep(40.0, 18.0, t);
	}

	vec3 base = mix(col, land, below);
	base = mix(base, ccol, clouds * 0.92);

	// Space: darken, keep a thin blue/orange limb at the (dipped) horizon.
	float space = smoothstep(0.25, 1.0, alt);
	vec3 limb = mix(vec3(0.25, 0.5, 1.0), horizon_color, pow(toward_sun, 3.0)) * exp(-abs(h) * 38.0) * 1.2;
	vec3 space_col = limb + stars(d) * step(-0.02, h);
	space_col += sun_color * pow(max(mu, 0.0), 400.0) * 3.0;
	space_col = mix(space_col, land * 0.6 + limb * 0.5, below);
	vec3 outc = mix(base, space_col, space);
	// Faint stars near the zenith at dawn.
	outc += stars(d) * smoothstep(0.35, 0.9, d.y) * (1.0 - space) * 0.25 * (1.0 - clouds);
	// Sun disc.
	float disc = smoothstep(cos(sun_disc_size), cos(sun_disc_size * 0.7), mu);
	outc += sun_color * disc * 6.0 * (1.0 - below);

	COLOR = outc * exposure;
}
