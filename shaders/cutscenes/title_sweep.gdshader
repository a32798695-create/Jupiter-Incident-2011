// CanvasItem shader for big titles: vertical gold->white gradient, a moving
// diagonal light sweep, and a soft outer glow handled by the label outline.
shader_type canvas_item;

uniform vec4 top_color : source_color = vec4(1.0, 0.97, 0.88, 1.0);
uniform vec4 bottom_color : source_color = vec4(1.0, 0.72, 0.32, 1.0);
uniform float sweep = -0.3;        // -0.3 .. 1.3 across the label
uniform float sweep_width = 0.09;
uniform float sweep_strength = 1.4;
uniform float rect_height = 120.0; // label height in px (set from script)
uniform float rect_width = 900.0;

varying vec2 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec4 tex = COLOR * texture(TEXTURE, UV);
	float v = clamp(local_pos.y / rect_height, 0.0, 1.0);
	float u = clamp(local_pos.x / rect_width, 0.0, 1.0);
	vec3 grad = mix(top_color.rgb, bottom_color.rgb, smoothstep(0.15, 0.95, v));
	float diag = u + (v - 0.5) * 0.25;
	float s = exp(-pow((diag - sweep) / sweep_width, 2.0)) * sweep_strength;
	// Only tint the glyph fill (bright parts); leave the dark outline/shadow alone.
	float fill = smoothstep(0.35, 0.8, max(max(tex.r, tex.g), tex.b));
	vec3 rgb = mix(tex.rgb, grad * (1.0 + s), fill);
	COLOR = vec4(rgb, tex.a);
}
