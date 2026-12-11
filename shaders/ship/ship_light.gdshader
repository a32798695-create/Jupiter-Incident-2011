shader_type spatial;
// Emissive light fixtures, LEDs and beacon domes.
// COLOR.rgb tints both the "off" diffuser and the emission.
// UV2.x = blink phase (0..1), UV2.y = blink rate in Hz (0 = steady).
// `power` (0..1) is driven per room by ShipInterior for flicker / blackout.
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 light_color : source_color = vec3(0.86, 0.93, 1.0);
uniform float energy = 4.0;
uniform float power : hint_range(0.0, 1.0) = 1.0;
uniform vec3 off_color : source_color = vec3(0.5, 0.52, 0.55);
uniform float roughness : hint_range(0.0, 1.0) = 0.3;
// Beacon mode: rotating reflector flash (rotations per second, 0 = off).
uniform float beacon_speed = 0.0;

void fragment() {
	float blink = 1.0;
	if (UV2.y > 0.0) {
		blink = step(0.5, fract(TIME * UV2.y + UV2.x));
	}
	float beacon = 1.0;
	if (beacon_speed > 0.0) {
		// sharp flash twice per rotation (two reflectors)
		float a = fract(TIME * beacon_speed * 2.0 + UV2.x);
		beacon = 0.25 + 1.6 * pow(1.0 - abs(a * 2.0 - 1.0), 6.0);
	}
	ALBEDO = off_color * COLOR.rgb;
	ROUGHNESS = roughness;
	SPECULAR = 0.6;
	EMISSION = light_color * COLOR.rgb * energy * power * blink * beacon;
}
