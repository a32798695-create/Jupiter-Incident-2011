shader_type spatial;
// Decorative wall/console screens baked into the room meshes.
// UV  = atlas coords into screens_atlas (R primary, G dim grid, B accent).
// UV2 = local 0..1 screen coords (scanlines, overlays).
// COLOR.rgb = phosphor tint, COLOR.a = random phase.
// power (0..1) and alarm (0..1) are driven per room by ShipInterior.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D screen_tex : hint_default_black, filter_linear_mipmap;
uniform float energy = 2.4;
uniform float power : hint_range(0.0, 1.0) = 1.0;
uniform float alarm : hint_range(0.0, 1.0) = 0.0;
uniform vec4 alarm_word_rect = vec4(0.0);
uniform vec3 alarm_color : source_color = vec3(1.0, 0.1, 0.06);
uniform vec3 accent_color : source_color = vec3(1.0, 0.72, 0.25);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 l = UV2;
	float t = TIME + COLOR.a * 37.0;
	vec3 m = texture(screen_tex, UV).rgb;
	vec3 tint = COLOR.rgb;
	vec3 col = m.r * tint + m.g * tint * 0.32 + m.b * accent_color;
	// background phosphor glow, vignette, scanlines, rolling bar, flicker
	col += tint * 0.045;
	float vig = smoothstep(0.0, 0.08, l.x) * smoothstep(1.0, 0.92, l.x) * smoothstep(0.0, 0.08, l.y) * smoothstep(1.0, 0.92, l.y);
	col *= 0.55 + 0.45 * vig;
	col *= 0.86 + 0.14 * sin(l.y * 420.0);
	float roll = fract(l.y + t * 0.11);
	col *= 1.0 + 0.18 * smoothstep(0.06, 0.0, abs(roll - 0.5));
	col *= 0.96 + 0.04 * hash(vec2(floor(t * 24.0), COLOR.a));
	// alarm overlay: red wash + flashing «АВАРИЯ»
	if (alarm > 0.001) {
		float flash = step(0.5, fract(t * 1.4));
		vec2 wl = (l - vec2(0.5)) * vec2(1.25, 3.2) + vec2(0.5);
		float word = 0.0;
		if (wl.x > 0.0 && wl.x < 1.0 && wl.y > 0.0 && wl.y < 1.0) {
			word = texture(screen_tex, alarm_word_rect.xy + wl * (alarm_word_rect.zw - alarm_word_rect.xy)).r;
		}
		vec3 acol = alarm_color * (0.12 + 0.1 * flash) + alarm_color * word * (0.35 + 0.65 * flash) * 1.6;
		acol *= 0.86 + 0.14 * sin(l.y * 420.0);
		col = mix(col, acol, alarm);
	}
	ALBEDO = vec3(0.015, 0.018, 0.02);
	ROUGHNESS = 0.12;
	SPECULAR = 0.55;
	EMISSION = col * energy * power;
}
