shader_type canvas_item;
render_mode blend_premul_alpha;
// ============================================================================
//  Procedural banded gas giant seen at its limb (2D backdrop for menus/loading).
//  Cheap: a handful of value-noise taps per pixel, no textures, no screen reads.
//  Premultiplied alpha: the atmosphere outside the disc adds light.
// ============================================================================

uniform float aspect = 1.7778;
// Planet centre in "aspect UV" space (x in 0..aspect, y in 0..1) and radius.
uniform vec2 center = vec2(1.55, 1.38);
uniform float radius = 0.95;
uniform vec3 band_light : source_color = vec3(0.93, 0.80, 0.62);
uniform vec3 band_dark : source_color = vec3(0.56, 0.33, 0.19);
uniform vec3 storm : source_color = vec3(0.72, 0.28, 0.15);
uniform vec3 rim_color : source_color = vec3(0.35, 0.78, 1.0);
uniform vec3 light_dir = vec3(-0.75, -0.55, 0.55);
uniform float rim_strength : hint_range(0.0, 4.0) = 1.4;
uniform float rotation_speed = 0.004;
uniform float brightness : hint_range(0.0, 2.0) = 1.0;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return v;
}

void fragment() {
	vec2 p = vec2(UV.x * aspect, UV.y);
	vec2 d = (p - center) / radius;
	float r = length(d);
	vec3 L = normalize(light_dir);
	if (r < 1.0) {
		float z = sqrt(1.0 - r * r);
		vec3 n = vec3(d.x, d.y, z);
		float lat = n.y;
		float lon = atan(n.x, n.z) + TIME * rotation_speed;
		float turb = fbm(vec2(lon * 2.2, lat * 14.0)) - 0.5;
		float bands = 0.5 + 0.5 * sin((lat + turb * 0.05) * 38.0);
		bands = mix(bands, 0.5 + 0.5 * sin(lat * 13.0 + turb * 1.4), 0.45);
		vec3 base = mix(band_dark, band_light, bands);
		// A great-red-spot like storm.
		vec2 sp = vec2((lon - 0.35) * 2.6, (lat + 0.32) * 7.5);
		float spot = smoothstep(1.0, 0.0, length(sp + vec2(turb * 0.6, 0.0)));
		base = mix(base, storm, spot * 0.85);
		float ndl = dot(n, L);
		float lit = smoothstep(-0.18, 0.55, ndl);
		vec3 col = base * (0.035 + 1.05 * lit);
		// Limb darkening and atmospheric rim on the lit side.
		col *= 0.55 + 0.45 * pow(z, 0.35);
		float fres = pow(1.0 - z, 3.0);
		col += rim_color * fres * rim_strength * (0.15 + 0.85 * smoothstep(-0.2, 0.6, ndl));
		COLOR = vec4(col * brightness, 1.0);
	} else {
		// Thin glowing atmosphere outside the disc.
		float h = r - 1.0;
		float side = 0.25 + 0.75 * smoothstep(-0.4, 0.7, dot(normalize(vec3(d, 0.0)), L));
		float glow = exp(-h * 42.0) * 0.9 + exp(-h * 9.0) * 0.18;
		glow *= side * rim_strength * brightness;
		COLOR = vec4(rim_color * glow, clamp(glow * 0.35, 0.0, 1.0));
	}
}
