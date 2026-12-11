shader_type spatial;
// Additive engine plume on a QuadMesh: an axial billboard that keeps the node's
// local Y axis (plume direction) and turns around it to face the camera.
// UV.y = 0 is the nozzle end (+Y), UV.y = 1 the fading tail.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color_core : source_color = vec4(1.0, 0.88, 0.66, 1.0);
uniform vec4 color_tail : source_color = vec4(0.28, 0.62, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 8.0) = 2.2;
uniform float flicker_speed = 23.0;

void vertex() {
	vec3 axis = MODEL_MATRIX[1].xyz;
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 to_cam = normalize(CAMERA_POSITION_WORLD - centre);
	vec3 side = normalize(cross(normalize(axis), to_cam));
	float width_scale = length(MODEL_MATRIX[0].xyz);
	vec3 world = centre + side * VERTEX.x * width_scale + axis * VERTEX.y;
	POSITION = PROJECTION_MATRIX * (VIEW_MATRIX * vec4(world, 1.0));
}

void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float core = pow(across, 2.2);
	float along = UV.y;
	float fade = pow(1.0 - along, 1.7) * smoothstep(0.0, 0.04, along + 0.01);
	float flick = 0.85 + 0.15 * sin(TIME * flicker_speed + along * 12.0);
	vec3 col = mix(color_tail.rgb, color_core.rgb, clamp(core * (1.15 - along), 0.0, 1.0));
	ALBEDO = col * intensity * flick;
	ALPHA = clamp(core * fade, 0.0, 1.0);
}
