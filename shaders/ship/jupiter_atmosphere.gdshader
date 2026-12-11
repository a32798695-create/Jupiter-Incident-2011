// Jupiter atmosphere rim: additive fresnel shell, brighter on the day side.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, fog_disabled, shadows_disabled;

uniform vec4 rim_color : source_color = vec4(0.95, 0.78, 0.58, 1.0);
uniform vec4 haze_color : source_color = vec4(0.55, 0.62, 0.85, 1.0);
uniform float rim_power = 3.2;
uniform float intensity = 1.35;
uniform vec3 sun_dir_world = vec3(0.6, 0.3, 0.4);

void fragment() {
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float fres = pow(1.0 - ndv, rim_power);
	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float day = smoothstep(-0.25, 0.55, dot(n_world, normalize(sun_dir_world)));
	vec3 col = mix(haze_color.rgb, rim_color.rgb, day);
	// fade the very edge so the shell silhouette stays soft
	float edge = smoothstep(0.0, 0.08, ndv);
	ALBEDO = col * fres * edge * intensity * (0.08 + 0.92 * day);
}
