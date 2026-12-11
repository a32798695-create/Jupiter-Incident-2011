shader_type canvas_item;
render_mode blend_premul_alpha;
// ============================================================================
//  HUD full-screen feedback in ONE cheap pass (no screen reads):
//  damage edge flash, low-oxygen dark breathing vignette, blackout alarm pulse,
//  low-health heartbeat. Hidden by the HUD when every amount is 0.
// ============================================================================

uniform float aspect = 1.7778;
uniform float damage : hint_range(0.0, 1.0) = 0.0;
uniform vec3 damage_color : source_color = vec3(1.0, 0.08, 0.06);
uniform float oxygen : hint_range(0.0, 1.0) = 0.0;
uniform float alarm : hint_range(0.0, 1.0) = 0.0;
uniform float heartbeat : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = UV - 0.5;
	uv.x *= aspect / 1.7778;
	float r = length(uv * vec2(1.0, 1.15)) * 1.6;   // ~0 centre .. ~1 corners
	vec3 col = vec3(0.0);
	float a = 0.0;
	// Low oxygen: darkness closing in, breathing rhythm.
	float breath = 0.8 + 0.2 * sin(TIME * 2.2);
	float o = oxygen * smoothstep(0.25 - 0.15 * oxygen, 1.05, r) * breath;
	a = max(a, o * 0.94);
	col = mix(col, vec3(0.0, 0.015, 0.035), o);
	// Blackout alarm: red edge pulse in siren rhythm.
	float siren = pow(0.5 + 0.5 * sin(TIME * 4.6), 2.5);
	float al = alarm * smoothstep(0.55, 1.15, r) * (0.3 + 0.7 * siren);
	col += vec3(0.95, 0.05, 0.03) * al * 0.75;
	a = max(a, al * 0.6);
	// Low health heartbeat (double beat).
	float t = fract(TIME * 1.1);
	float beat = exp(-t * 14.0) + 0.6 * exp(-abs(t - 0.22) * 18.0);
	float hb = heartbeat * smoothstep(0.6, 1.2, r) * (0.35 + 0.65 * beat);
	col += vec3(0.8, 0.02, 0.02) * hb * 0.6;
	a = max(a, hb * 0.55);
	// Damage flash (edges first, then a faint full-screen tint).
	float d = damage * (smoothstep(0.3, 1.1, r) + 0.12);
	col += damage_color * d * 0.85;
	a = max(a, clamp(d, 0.0, 0.9));
	COLOR = vec4(col, clamp(a, 0.0, 1.0));
}
