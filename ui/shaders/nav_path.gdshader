shader_type spatial;
// Navigation ribbon on the floor: chevrons scrolling toward the target, bright
// edges and a travelling pulse; fades in near the player and out at the end.
// UV.x: 0..1 across the ribbon, UV2.x: metres from the start, UV2.y: metres to
// the end. Unshaded + additive: visible in any lighting (blackout included).
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.22, 0.84, 1.0, 1.0);
uniform vec4 pulse_color : source_color = vec4(0.8, 0.97, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 8.0) = 1.5;
uniform float spacing = 1.1;
uniform float speed = 1.5;
uniform float chevron_slant = 0.5;
uniform float appear : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float u = UV.x * 2.0 - 1.0;
	float au = abs(u);
	float from_start = UV2.x;
	float to_end = UV2.y;
	float total = from_start + to_end;
	float ph = fract((from_start + au * chevron_slant) / spacing - TIME * speed / spacing);
	float chev = smoothstep(0.0, 0.07, ph) * (1.0 - smoothstep(0.2, 0.32, ph));
	chev *= 1.0 - smoothstep(0.72, 0.95, au);
	float edge = smoothstep(0.76, 0.94, au) * (1.0 - smoothstep(0.95, 1.0, au));
	float pulse_pos = mod(TIME * 7.0, total + 8.0) - 4.0;
	float pulse = exp(-(from_start - pulse_pos) * (from_start - pulse_pos) * 0.5);
	float fade = smoothstep(0.45, 2.0, from_start) * smoothstep(0.0, 1.1, to_end);
	float a = (0.1 + chev * 0.85 + edge * 0.5 + pulse * 0.45) * fade * appear;
	ALBEDO = mix(color.rgb, pulse_color.rgb, clamp(pulse * 0.7 + chev * 0.25, 0.0, 1.0)) * intensity;
	ALPHA = clamp(a, 0.0, 1.0);
}
