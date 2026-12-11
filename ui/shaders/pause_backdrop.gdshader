shader_type canvas_item;
// Pause / game-over backdrop: blurred (screen mipmaps), desaturated and tinted
// copy of the game view with a soft vignette. `amount` animates 0..1.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float blur_lod : hint_range(0.0, 6.0) = 2.6;
uniform vec4 tint : source_color = vec4(0.008, 0.03, 0.06, 1.0);
uniform float darken : hint_range(0.0, 1.0) = 0.55;
uniform float desaturate : hint_range(0.0, 1.0) = 0.4;
uniform float amount : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, blur_lod * amount).rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(c, vec3(l), desaturate * amount);
	c = mix(c, tint.rgb, darken * amount);
	vec2 d = (UV - 0.5) * vec2(1.0, 0.8);
	float vig = smoothstep(0.75, 0.15, length(d));
	c *= mix(1.0, 0.5 + 0.5 * vig, amount);
	COLOR = vec4(c, 1.0);
}
