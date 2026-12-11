// Interactive console screen (nav / scanner / airlock devices).
// UV = local 0..1 (v down). Upper 80 %: slot image from screens_atlas
// (R primary, G dim grid, B accent); lower 20 %: status bar with the state
// word, a progress bar and percent digits. Driven by ShipConsole.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D screen_tex : hint_default_black, filter_linear_mipmap;
uniform vec4 slot_rect = vec4(0.0, 0.0, 0.25, 0.3125);
uniform vec4 word_rect = vec4(0.0);
uniform vec4 digits_rect = vec4(0.0, 0.9375, 0.25, 1.0);
uniform int state = 1;                 // 0 off, 1 idle, 2 active, 3 progress, 4 success, 5 alarm
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float power : hint_range(0.0, 1.0) = 1.0;
uniform float energy = 2.6;
uniform float screen_aspect = 1.28;    // width / height of the quad
uniform float sweep = 0.0;             // 1 = radar sweep (scanner)
uniform vec2 radar_center = vec2(0.332, 0.556);
uniform float radar_radius = 0.4;
uniform float state_age = 10.0;        // seconds since the last state change (boot flash)
uniform vec3 tint : source_color = vec3(0.4, 1.0, 0.65);
uniform vec3 accent_color : source_color = vec3(1.0, 0.72, 0.25);
uniform vec3 success_color : source_color = vec3(0.35, 1.0, 0.45);
uniform vec3 alarm_color : source_color = vec3(1.0, 0.12, 0.06);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

vec3 state_tint() {
	if (state == 4) return success_color;
	if (state == 5) return mix(tint, alarm_color, 0.85);
	return tint;
}

void fragment() {
	vec2 l = UV;
	vec3 tc = state_tint();
	vec3 col = vec3(0.0);
	float t = TIME;
	if (l.y < 0.8) {
		vec2 suv = vec2(l.x, l.y / 0.8);
		vec3 m = texture(screen_tex, mix(slot_rect.xy, slot_rect.zw, suv)).rgb;
		float dim = state == 1 ? 0.55 : 1.0;
		col = (m.r * tc + m.g * tc * 0.3 + m.b * accent_color) * dim;
		if (sweep > 0.5 && state >= 2) {
			vec2 d = suv - radar_center;
			d.x *= 1.6;
			float r = length(d) / radar_radius;
			float a = fract(atan(d.y, d.x) / 6.2831853 - t * 0.33);
			col += tc * pow(a, 6.0) * 0.75 * step(r, 1.0);
			// blips that light up when the beam passes
			float blip = step(0.985, hash(floor(suv * 22.0))) * step(r, 0.95);
			col += tc * blip * pow(a, 2.0) * 1.2;
		}
		if (state == 3) {
			// scanning band while a task is in progress
			float band = smoothstep(0.03, 0.0, abs(suv.y - fract(t * 0.45)));
			col += tc * band * 0.35;
		}
	} else {
		float by = (l.y - 0.8) / 0.2;
		// status word, aspect kept (word images are 8:1)
		float wh = 0.47 * screen_aspect / 8.0 / 0.2;
		float wy0 = 0.5 - wh * 0.5;
		if (l.x > 0.03 && l.x < 0.5 && by > wy0 && by < wy0 + wh) {
			vec2 wuv = vec2((l.x - 0.03) / 0.47, (by - wy0) / wh);
			vec3 w = texture(screen_tex, mix(word_rect.xy, word_rect.zw, wuv)).rgb;
			float blink = state == 5 ? step(0.35, fract(t * 1.5)) : 1.0;
			col += w.r * tc * 1.2 * blink;
		}
		if (state == 3 || state == 4) {
			float p = state == 4 ? 1.0 : progress;
			if (l.x > 0.53 && l.x < 0.8 && by > 0.32 && by < 0.68) {
				float fx = (l.x - 0.53) / 0.27;
				float frame = max(max(step(fx, 0.015), step(0.985, fx)), max(step(by, 0.36), step(0.64, by)));
				float fill = step(fx, p) * step(0.4, by) * step(by, 0.6);
				float stripes = 0.75 + 0.25 * step(0.5, fract(fx * 18.0 - t * 2.0));
				col += tc * (fill * stripes + frame * 0.55);
			}
			// "NNN%" in 4 digit cells (cells are 1:2)
			float cw = 0.15 / 4.0;
			float chh = cw * 2.0 * screen_aspect / 0.2;
			float cy0 = 0.5 - chh * 0.5;
			if (l.x > 0.82 && l.x < 0.97 && by > cy0 && by < cy0 + chh) {
				float cell = (l.x - 0.82) / cw;
				int ci = int(floor(cell));
				int pct = int(round(p * 100.0));
				int ch = 14;
				if (ci == 0) { ch = pct >= 100 ? 1 : 14; }
				else if (ci == 1) { ch = pct >= 10 ? (pct / 10) % 10 : 14; }
				else if (ci == 2) { ch = pct % 10; }
				else { ch = 13; }
				vec2 duv = vec2((float(ch) + fract(cell)) / 16.0, (by - cy0) / chh);
				col += texture(screen_tex, mix(digits_rect.xy, digits_rect.zw, duv)).r * tc;
			}
		}
		col += tc * 0.025;
	}
	// separator line
	col += tc * 0.35 * smoothstep(0.004, 0.0, abs(l.y - 0.805)) * step(0.03, l.x) * step(l.x, 0.97);
	// CRT feel: phosphor floor, vignette, scanlines, rolling bar, flicker
	col += tc * 0.04;
	float vig = smoothstep(0.0, 0.07, l.x) * smoothstep(1.0, 0.93, l.x) * smoothstep(0.0, 0.07, l.y) * smoothstep(1.0, 0.93, l.y);
	col *= 0.5 + 0.5 * vig;
	col *= 0.86 + 0.14 * sin(l.y * 460.0);
	col *= 1.0 + 0.16 * smoothstep(0.05, 0.0, abs(fract(l.y + t * 0.09) - 0.5));
	col *= 0.95 + 0.05 * hash(vec2(floor(t * 24.0), 3.1));
	if (state == 5) {
		col = mix(col, alarm_color * 0.7, 0.22 * (0.5 + 0.5 * sin(t * 7.0)));
	}
	// state change flash (boot)
	col += tc * 0.6 * exp(-state_age * 9.0);
	float on = state == 0 ? 0.0 : 1.0;
	col *= on * power;
	ALBEDO = vec3(0.015, 0.018, 0.02);
	ROUGHNESS = 0.16;
	SPECULAR = 0.6;
	EMISSION = col * energy;
}
