// Cosmodrome ground: concrete slabs around the pad fading into steppe.
shader_type spatial;
render_mode diffuse_lambert;

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 concrete : source_color = vec3(0.40, 0.39, 0.38);
uniform vec3 dirt : source_color = vec3(0.22, 0.19, 0.15);
uniform vec3 grass : source_color = vec3(0.15, 0.17, 0.10);
uniform float pad_radius = 72.0;
uniform float slab = 6.0;
uniform vec3 scorch_center = vec3(0.0);
uniform float scorch = 0.0;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float n = texture(noise_tex, wp.xz * 0.0035).r;
	float n2 = texture(noise_tex, wp.xz * 0.045).r;
	float n3 = texture(noise_tex, wp.xz * 0.31).r;
	float d = length(wp.xz);
	vec3 steppe = mix(dirt, grass, smoothstep(0.38, 0.62, n)) * (0.78 + 0.45 * n2);
	vec2 g = abs(fract(wp.xz / slab) - 0.5);
	float seam = smoothstep(0.475, 0.5, max(g.x, g.y));
	vec3 slabs = concrete * (0.82 + 0.22 * n2 + 0.12 * n3) * (1.0 - seam * 0.4);
	float k = smoothstep(pad_radius, pad_radius + 30.0, d + (n2 - 0.5) * 30.0);
	vec3 col = mix(slabs, steppe, k);
	float sc = scorch * smoothstep(40.0, 8.0, distance(wp.xz, scorch_center.xz) + n3 * 10.0);
	col *= 1.0 - sc * 0.55;
	ALBEDO = col;
	ROUGHNESS = 0.93;
	SPECULAR = 0.25;
}
