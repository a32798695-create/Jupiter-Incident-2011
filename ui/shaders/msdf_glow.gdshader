shader_type canvas_item;
// Soft glow halo for MSDF text. Godot stores MTSDF atlases whose alpha channel
// is the true signed distance (0.5 = glyph edge), so the halo is smooth and
// free of MSDF corner artefacts. Put a copy of the label with this shader
// behind the real label.

uniform vec4 glow_color : source_color = vec4(0.22, 0.84, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 4.0) = 0.85;
/// Portion of the distance range (0..0.5) the halo spreads over.
uniform float spread : hint_range(0.05, 0.5) = 0.5;
uniform float falloff : hint_range(0.3, 6.0) = 2.2;

varying float v_alpha;

void vertex() {
	v_alpha = COLOR.a;
}

void fragment() {
	float d = texture(TEXTURE, UV).a;
	float g = clamp((d - (0.5 - spread)) / spread, 0.0, 1.0);
	g = pow(g, falloff);
	COLOR = vec4(glow_color.rgb, clamp(glow_color.a * g * intensity * v_alpha, 0.0, 1.0));
}
