shader_type canvas_item;
// Holographic title text: vertical tint gradient, fine rolling scanlines, a
// travelling highlight sweep and script-driven flicker. MSDF-safe: it only
// recolours the already-resolved COLOR, it never re-samples the font atlas.

uniform vec4 color_top : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 color_bottom : source_color = vec4(0.42, 0.84, 1.0, 1.0);
/// Height of the gradient in the label's local pixels (set from script).
uniform float text_height = 90.0;
/// Scanline period in window pixels.
uniform float scan_period = 3.0;
uniform float scan_strength : hint_range(0.0, 1.0) = 0.09;
uniform float scan_speed = 9.0;
/// Local x of the highlight sweep centre (far away = no sweep).
uniform float sweep_pos = -10000.0;
uniform float sweep_width = 55.0;
uniform float sweep_strength : hint_range(0.0, 2.0) = 0.85;
uniform float flicker : hint_range(0.0, 1.0) = 0.0;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	float h = clamp(local_pos.y / max(text_height, 1.0), 0.0, 1.0);
	vec3 base = mix(color_top.rgb, color_bottom.rgb, smoothstep(0.18, 0.92, h));
	float scan = 1.0 - scan_strength * (0.5 + 0.5 * sin((FRAGCOORD.y + TIME * scan_speed) * 6.2831853 / scan_period));
	float sx = local_pos.x - sweep_pos + (local_pos.y - text_height * 0.5) * 0.4;
	float sweep = exp(-(sx * sx) / (sweep_width * sweep_width)) * sweep_strength;
	COLOR.rgb = base * scan + vec3(0.75, 0.95, 1.0) * sweep;
	COLOR.a *= 1.0 - flicker;
}
